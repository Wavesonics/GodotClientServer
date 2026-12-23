extends SessionHarness

## The GameMode base, with a mode that only counts its hooks, in a level with no bodies.

var _registry: LevelRegistry = null
var _ada: GameSession = null
var _bob: GameSession = null
var _ada_id: int = 0
var _bob_id: int = 0
var _all: Array[GameSession] = []
var _ended: Dictionary[GameSession, Array] = {}


func _new_session() -> GameSession:
	var session := super()
	session.level_registry = _registry
	return session


func before_test() -> void:
	_registry = LevelRegistry.new()
	for pair: Array in [[&"lobby", "res://test/fixtures/empty_level_3d.tscn"],
			[&"counting", "res://test/game_modes/counting_level.tscn"]]:
		var entry := LevelEntry.new()
		entry.id = pair[0]
		entry.scene_path = pair[1]
		_registry.entries.append(entry)
	_ended.clear()


func _begin(port: int) -> void:
	var clients := await _start(port, ["Ada", "Bob"] as Array[String], &"counting")
	_ada = clients[0]
	_bob = clients[1]
	_ada_id = _id(_ada)
	_bob_id = _id(_bob)
	_all = [_server(), _ada, _bob]
	for session: GameSession in _all:
		_count_ended(session)
	await _wait_seconds_for(func() -> bool: return _all.all(func(s: GameSession) -> bool: return _mode(s) != null), 5.0)


func _join(port: int, player_name: String) -> GameSession:
	var session := _new_session()
	_count_ended(session)
	assert_int(session.join("127.0.0.1", port, player_name)).is_equal(OK)
	await _wait_seconds_for(func() -> bool: return _mode(session) != null and session.get_player(_id(session)) != null, 5.0)
	return session


func _mode(session: GameSession) -> GameMode:
	var level := session.get_level()
	return level.game_mode() if level != null else null


## Counts round_ended on whatever game mode `session` loads, now or later.
func _count_ended(session: GameSession) -> void:
	_ended[session] = []
	var hook := func() -> void:
		var mode := _mode(session)
		if mode != null and not mode.has_meta(&"counted"):
			mode.set_meta(&"counted", true)
			mode.round_ended.connect(_on_ended.bind(session))
	session.level_changed.connect(hook.unbind(1))
	hook.call()


func _on_ended(winner: int, text: String, session: GameSession) -> void:
	_ended[session].append([winner, text])


func _ended_everywhere(sessions: Array[GameSession]) -> bool:
	return sessions.all(func(s: GameSession) -> bool:
		return _mode(s) != null and _mode(s).state == GameMode.State.ENDED)


func _in_lobby(session: GameSession) -> bool:
	return session.current_level_id() == &"lobby" and session.get_level() != null and _mode(session) == null


func _all_in_lobby(sessions: Array[GameSession]) -> bool:
	return sessions.all(_in_lobby)


func test_level_finds_its_game_mode() -> void:
	var level: Level = (load("res://test/game_modes/counting_level.tscn") as PackedScene).instantiate()
	assert_object(level.game_mode()).is_same(level.get_node("CountingMode"))
	level.free()
	var empty: Level = (load("res://test/fixtures/empty_level_3d.tscn") as PackedScene).instantiate()
	assert_object(empty.game_mode()).is_null()
	empty.free()


func test_hooks_run_on_the_server_only() -> void:
	await _begin(TestPorts.at(33900))
	var cy := await _join(TestPorts.at(33900), "Cy")
	_bob.leave()
	await _wait_seconds_for(func() -> bool: return _server().get_player(_bob_id) == null, 5.0)
	await _settle()

	var server_mode := _mode(_server())
	assert_int(server_mode.round_started_calls).is_equal(1)
	# The round started when the server loaded the level, before Ada and Bob joined.
	assert_int(server_mode.player_joined_calls).is_equal(3)
	assert_int(server_mode.player_left_calls).is_equal(1)
	assert_int(server_mode.tick_calls).is_greater(0)
	for client: GameSession in [_ada, cy]:
		var mode := _mode(client)
		assert_int(mode.round_started_calls).is_equal(0)
		assert_int(mode.player_joined_calls).is_equal(0)
		assert_int(mode.player_left_calls).is_equal(0)
		assert_int(mode.tick_calls).is_equal(0)


func test_scores_read_the_roster() -> void:
	await _begin(TestPorts.at(33901))
	_server().get_player(_ada_id).score = 3
	await _seconds(0.3)
	for session: GameSession in _all:
		assert_dict(_mode(session).scores()).is_equal({_ada_id: 3, _bob_id: 0})


func test_end_round_reaches_everyone_and_returns_to_the_lobby() -> void:
	await _begin(TestPorts.at(33902))
	_server().get_player(_ada_id).score = 2
	_mode(_server()).end_round(_ada_id, "Ada wins")
	assert_bool(await _wait_seconds_for(_ended_everywhere.bind(_all), 5.0)).is_true()
	await _settle(5)
	for session: GameSession in _all:
		var mode := _mode(session)
		assert_int(mode.winner_peer).is_equal(_ada_id)
		assert_str(mode.result_text).is_equal("Ada wins")
		assert_array(_ended[session]).is_equal([[_ada_id, "Ada wins"]])
	# result_seconds is 0.5 in this level.
	assert_bool(await _wait_seconds_for(_all_in_lobby.bind(_all), 2.0)).is_true()
	await _seconds(0.3)
	for session: GameSession in _all:
		assert_int(session.get_player(_ada_id).score).is_equal(0)


func test_end_round_twice_and_from_a_client() -> void:
	await _begin(TestPorts.at(33903))
	_mode(_ada).end_round(_ada_id, "Ada wins")
	await _settle()
	for session: GameSession in _all:
		assert_int(_mode(session).state).is_equal(GameMode.State.PLAYING)
		assert_str(_mode(session).result_text).is_equal("")
		assert_array(_ended[session]).is_empty()

	_mode(_server()).end_round(_bob_id, "Bob wins")
	_mode(_server()).end_round(_ada_id, "Ada wins")
	assert_bool(await _wait_seconds_for(_ended_everywhere.bind(_all), 5.0)).is_true()
	await _settle(5)
	for session: GameSession in _all:
		assert_int(_mode(session).winner_peer).is_equal(_bob_id)
		assert_str(_mode(session).result_text).is_equal("Bob wins")
		assert_array(_ended[session]).is_equal([[_bob_id, "Bob wins"]])


func test_unknown_return_level_falls_back_to_the_default() -> void:
	await _begin(TestPorts.at(33904))
	_mode(_server()).return_level = &"nope"
	var log := TestErrorLog.start()
	_mode(_server()).end_round(0, "Draw")
	await _wait_seconds_for(_all_in_lobby.bind(_all), 5.0)
	await _settle()
	log.stop()
	assert_bool(_all_in_lobby(_all)).is_true()
	assert_array(log.errors_but_stale_sync()).is_empty()
	assert_int(log.warnings().size()).is_equal(1)
	assert_str(log.warnings()[0]).contains("nope")


## A peer whose first sight of the round is already ENDED still gets round_ended once.
func test_late_joiner_after_the_end_gets_the_result() -> void:
	await _begin(TestPorts.at(33905))
	_mode(_server()).result_seconds = 3.0
	_mode(_server()).end_round(_ada_id, "Ada wins")
	var dee := await _join(TestPorts.at(33905), "Dee")
	await _wait_seconds_for(func() -> bool: return _mode(dee).state == GameMode.State.ENDED, 5.0)
	await _settle(5)
	assert_str(_mode(dee).result_text).is_equal("Ada wins")
	assert_array(_ended[dee]).is_equal([[_ada_id, "Ada wins"]])

	var everyone: Array[GameSession] = [_server(), _ada, _bob, dee]
	assert_bool(await _wait_seconds_for(_all_in_lobby.bind(everyone), 5.0)).is_true()
	for session: GameSession in everyone:
		assert_array(_ended[session]).is_equal([[_ada_id, "Ada wins"]])


func test_winner_leaving_before_the_return() -> void:
	await _begin(TestPorts.at(33906))
	_mode(_server()).result_seconds = 1.0
	_mode(_server()).end_round(_ada_id, "Ada wins")
	var log := TestErrorLog.start()
	_ada.leave()
	var rest: Array[GameSession] = [_server(), _bob]
	await _wait_seconds_for(_all_in_lobby.bind(rest), 5.0)
	await _settle()
	log.stop()
	assert_bool(_all_in_lobby(rest)).is_true()
	assert_array(log.errors_but_stale_sync()).is_empty()
