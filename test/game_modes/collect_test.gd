extends SessionHarness

## A dedicated server and two clients, Ada and Bob, in the game's own arena, once with each game
## registry; the player-host cases have a player host and Ada alone. A player takes a coin by being
## moved onto it by the server, as a correction, so their own client touches it and asks.

const GAME_REGISTRIES := [["res://game_3d/level_registry.tres"], ["res://game_2d/level_registry.tres"]]
const COIN_SCENE := preload("res://game_3d/items/coin_3d.tscn")

var _ada: GameSession = null
var _bob: GameSession = null
var _ada_id: int = 0
var _bob_id: int = 0
var _all: Array[GameSession] = []


func _begin(port: int, registry: String) -> void:
	var clients := await _start(port, ["Ada", "Bob"] as Array[String], &"arena", registry)
	_ada = clients[0]
	_bob = clients[1]
	_ada_id = _id(_ada)
	_bob_id = _id(_bob)
	_all = [_server(), _ada, _bob]
	var ready := func() -> bool: return _all.all(func(s: GameSession) -> bool: return _collect(s) != null)
	assert_bool(await _wait_seconds_for(ready, 5.0)).is_true()


## A player host in the arena with Ada as its one client.
func _begin_player_host(port: int, registry: String) -> void:
	registry_path = registry
	var host := _new_session()
	host.start_level = &"arena"
	host.local_player_name = "Host"
	assert_int(host.host(port, false)).is_equal(OK)
	_ada = _new_session()
	assert_int(_ada.join("127.0.0.1", port, "Ada")).is_equal(OK)
	_ada_id = _id(_ada)
	_all = [host, _ada]
	var ready := func() -> bool:
		return _all.all(func(s: GameSession) -> bool:
			return (_collect(s) != null and s.get_body(_ada_id) != null
					and s.get_body(GameSession.SERVER) != null))
	assert_bool(await _wait_seconds_for(ready, 5.0)).is_true()
	await _seconds(0.3)


func _collect(session: GameSession) -> Collect:
	var level := session.get_level()
	return level.game_mode() as Collect if level != null else null


func _coin_position(coin_id: int) -> Variant:
	return _collect(_server()).coin(coin_id).get(&"global_position")


func _taken_everywhere(sessions: Array[GameSession], coin_id: int) -> bool:
	return sessions.all(func(s: GameSession) -> bool:
		return _collect(s) != null and _collect(s).taken_coins.has(coin_id))


## Moves `peer_id`'s body onto the coin until the server gives it the coin, then back where it was.
func _take(peer_id: int, coin_id: int) -> void:
	var sync := PlayerSync.of(_server().get_body(peer_id))
	var back: Variant = sync.authoritative_position()
	sync.server_teleport(_coin_position(coin_id))
	assert_bool(await _wait_seconds_for(_taken_everywhere.bind(_all, coin_id), 3.0)).is_true()
	sync.server_teleport(back)
	await _seconds(0.3)


func _ended_everywhere(sessions: Array[GameSession]) -> bool:
	return sessions.all(func(s: GameSession) -> bool:
		return _collect(s) != null and _collect(s).state == GameMode.State.ENDED)


func _in_lobby(session: GameSession) -> bool:
	return session.current_level_id() == &"lobby" and session.get_level() != null and _collect(session) == null


func test_claim_scores_and_hides_coin_everywhere(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	await _begin(TestPorts.at(33800), registry)
	await _take(_ada_id, 0)
	for session: GameSession in _all:
		var collect := _collect(session)
		assert_array(Array(collect.taken_coins)).contains_exactly([0])
		assert_bool(collect.coin(0).visible).is_false()
		assert_bool(collect.coin(1).visible).is_true()
		assert_int(session.get_player(_ada_id).score).is_equal(1)
		assert_int(session.get_player(_bob_id).score).is_equal(0)


## The server measures from where it last accepted the body, not where its client says it is, and a
## client shows a coin taken only once the server says so.
func test_far_or_unknown_claim_is_refused(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	await _begin(TestPorts.at(33801), registry)
	_ada.get_body(_ada_id).set(&"position", _coin_position(0))
	_collect(_ada).request_claim(0)
	_collect(_ada).request_claim(99)
	assert_bool(_collect(_ada).coin(0).visible).is_true()
	await _seconds(0.5)
	for session: GameSession in _all:
		assert_array(Array(_collect(session).taken_coins)).is_empty()
		assert_bool(_collect(session).coin(0).visible).is_true()
		assert_int(session.get_player(_ada_id).score).is_equal(0)


func test_claim_from_previous_level_is_ignored(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	await _begin(TestPorts.at(33802), registry)
	# Ada's own client must not ask for the coin while she stands on it.
	_collect(_ada).coin(0).set(&"monitoring", false)
	var sync := PlayerSync.of(_server().get_body(_ada_id))
	sync.server_teleport(_coin_position(0))
	var arrived := func() -> bool:
		return sync.authoritative_position().distance_to(_coin_position(0)) <= _collect(_server()).coin_reach
	assert_bool(await _wait_seconds_for(arrived, 3.0)).is_true()
	var serial := _ada.get_level().serial
	_collect(_ada)._claim.rpc_id(GameSession.SERVER, 0, serial - 1)
	await _seconds(0.3)
	assert_array(Array(_collect(_server()).taken_coins)).is_empty()
	assert_int(_server().get_player(_ada_id).score).is_equal(0)
	_collect(_ada)._claim.rpc_id(GameSession.SERVER, 0, serial)
	assert_bool(await _wait_seconds_for(_taken_everywhere.bind(_all, 0), 3.0)).is_true()


func test_target_score_ends_round_and_returns_to_lobby(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	await _begin(TestPorts.at(33803), registry)
	_collect(_server()).target_score = 2
	_collect(_server()).result_seconds = 0.5
	await _take(_ada_id, 0)
	assert_int(_collect(_server()).state).is_equal(GameMode.State.PLAYING)
	await _take(_ada_id, 1)
	assert_bool(await _wait_seconds_for(_ended_everywhere.bind(_all), 3.0)).is_true()
	for session: GameSession in _all:
		assert_int(_collect(session).winner_peer).is_equal(_ada_id)
		assert_str(_collect(session).result_text).is_equal("Ada wins")
	assert_bool(await _wait_seconds_for(func() -> bool: return _all.all(_in_lobby), 3.0)).is_true()
	await _seconds(0.3)
	for session: GameSession in _all:
		assert_int(session.get_player(_ada_id).score).is_equal(0)
		assert_int(session.get_player(_bob_id).score).is_equal(0)


func test_clock_end_picks_the_leader(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	await _begin(TestPorts.at(33804), registry)
	await _take(_bob_id, 0)
	_collect(_server()).seconds_left = 1
	assert_bool(await _wait_seconds_for(_ended_everywhere.bind(_all), 3.0)).is_true()
	for session: GameSession in _all:
		assert_int(_collect(session).winner_peer).is_equal(_bob_id)
		assert_str(_collect(session).result_text).is_equal("Bob wins")


func test_clock_end_with_a_tie_is_a_draw(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	await _begin(TestPorts.at(33805), registry)
	_collect(_server()).seconds_left = 1
	assert_bool(await _wait_seconds_for(_ended_everywhere.bind(_all), 3.0)).is_true()
	for session: GameSession in _all:
		assert_int(_collect(session).winner_peer).is_equal(0)
		assert_str(_collect(session).result_text).is_equal("Draw")


## Cy joins after Ada and Bob have each taken a coin, so all Cy knows of the round is what was synced
## when the level and roster reached it.
func test_late_joiner_sees_round_state(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	await _begin(TestPorts.at(33806), registry)
	var round_seconds := _collect(_server()).round_seconds
	# Long enough that neither coin comes back before the checks.
	_collect(_server())._rules = CollectRules.new(60.0)
	await _take(_ada_id, 0)
	await _take(_bob_id, 1)
	await _seconds(1.1)

	var cy := _new_session()
	assert_int(cy.join("127.0.0.1", TestPorts.at(33806), "Cy")).is_equal(OK)
	var arrived := func() -> bool:
		return (_collect(cy) != null and cy.get_body(_id(cy)) != null and cy.get_player(_ada_id) != null
				and cy.get_player(_bob_id) != null)
	assert_bool(await _wait_seconds_for(arrived, 5.0)).is_true()
	var collect := _collect(cy)
	# The round's own synchronizer is not part of the level's spawn, so its first update follows the
	# level by a frame or so. The clock is always in it, having changed since the round started.
	assert_bool(await _wait_seconds_for(collect.has_clock, 2.0)).is_true()
	assert_array(Array(collect.taken_coins)).contains_exactly_in_any_order([0, 1])
	assert_bool(collect.coin(0).visible).is_false()
	assert_bool(collect.coin(1).visible).is_false()
	assert_bool(collect.coin(2).visible).is_true()
	assert_int(cy.get_player(_ada_id).score).is_equal(1)
	assert_int(cy.get_player(_bob_id).score).is_equal(1)
	assert_int(collect.state).is_equal(GameMode.State.PLAYING)
	assert_int(collect.seconds_left).is_less(round_seconds)
	assert_int(collect.seconds_left).is_greater(0)
	assert_int(absi(collect.seconds_left - _collect(_server()).seconds_left)).is_less_equal(1)


## Ada's coin keeps asking while she stands on it, so it must stop once the round is over.
func test_no_claim_is_sent_after_the_round_ends(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	await _begin(TestPorts.at(33807), registry)
	var counted := CountingLimiter.new(GameSession.REQUEST_RATE, GameSession.REQUEST_BURST)
	_server().requests = counted
	_collect(_server()).result_seconds = 30.0
	_collect(_server()).seconds_left = 1
	assert_bool(await _wait_seconds_for(_ended_everywhere.bind(_all), 3.0)).is_true()
	var sync := PlayerSync.of(_server().get_body(_ada_id))
	sync.server_teleport(_coin_position(0))
	var on_coin := func() -> bool:
		var body := _ada.get_body(_ada_id)
		return body.get(&"position").distance_to(_coin_position(0)) <= _collect(_server()).coin_reach
	assert_bool(await _wait_seconds_for(on_coin, 3.0)).is_true()
	await _seconds(0.5)
	assert_bool(_collect(_ada).coin(0).visible).is_true()
	assert_int(counted.calls.get(_ada_id, 0)).is_equal(0)


func test_client_claims_a_coin_on_a_player_host(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	await _begin_player_host(TestPorts.at(33808), registry)
	await _take(_ada_id, 0)
	for session: GameSession in _all:
		assert_array(Array(_collect(session).taken_coins)).contains_exactly([0])
		assert_bool(_collect(session).coin(0).visible).is_false()
		assert_int(session.get_player(_ada_id).score).is_equal(1)
		assert_int(session.get_player(GameSession.SERVER).score).is_equal(0)


## A player host shows Ada's body SHOW_DELAY behind the state it accepted, and measures from the latter.
func test_player_host_measures_claims_from_the_accepted_position(registry: String,
		test_parameters := GAME_REGISTRIES) -> void:
	await _begin_player_host(TestPorts.at(33809), registry)
	var host := _server()
	var collect := _collect(host)
	# Ada's own client must not ask for the coin while she stands on it.
	_collect(_ada).coin(0).set(&"monitoring", false)
	var shown := host.get_body(_ada_id)
	var sync := PlayerSync.of(shown)
	var serial := host.get_level().serial
	var away: Variant = sync.authoritative_position()
	assert_float(away.distance_to(_coin_position(0))).is_greater(collect.coin_reach)

	shown.set(&"position", _coin_position(0))
	collect._on_claim(_ada_id, 0, serial)
	assert_array(Array(collect.taken_coins)).is_empty()

	sync.server_teleport(_coin_position(0))
	var accepted := func() -> bool:
		return sync.authoritative_position().distance_to(_coin_position(0)) <= collect.coin_reach
	assert_bool(await _wait_seconds_for(accepted, 3.0)).is_true()
	shown.set(&"position", away)
	collect._on_claim(_ada_id, 0, serial)
	assert_array(Array(collect.taken_coins)).contains_exactly([0])


## Coin ids come from the level's author: a repeated or missing one is warned about, never an error.
func test_coin_lookup_warns_on_repeated_or_missing_ids() -> void:
	var level := Level.new()
	var collect := Collect.new()
	level.add_child(collect)
	var coins: Array[Node] = []
	for coin_id: int in [0, 0, 1]:
		var coin := COIN_SCENE.instantiate()
		coin.set(&"coin_id", coin_id)
		level.add_child(coin)
		coins.append(coin)
	var no_id := Node3D.new()
	no_id.add_to_group(Collect.COIN_GROUP)
	level.add_child(no_id)
	add_child(level)
	var log := TestErrorLog.start()
	var found := collect.coin(1)
	log.stop()
	level.queue_free()
	assert_object(found).is_same(coins[2])
	assert_object(collect.coin(0)).is_same(coins[0])
	assert_array(Array(log.errors())).is_empty()
	assert_int(log.warnings().size()).is_equal(2)


## Counts allow() calls per key.
class CountingLimiter:
	extends RateLimiter

	var calls: Dictionary[int, int] = {}

	func _init(per_second: float, burst: int) -> void:
		super(per_second, burst)

	func allow(key: int, now: float) -> bool:
		calls[key] = calls.get(key, 0) + 1
		return super(key, now)
