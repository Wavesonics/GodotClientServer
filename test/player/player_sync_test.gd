extends SessionHarness

## A player-hosted server, or where a case says so a dedicated one, and two clients, A and B, in the
## game's own lobby. Distances come from the body's motor, so the cases read the same in either
## dimension.

const GAME_REGISTRIES := [["res://game_3d/level_registry.tres"], ["res://game_2d/level_registry.tres"]]
## The correction id every body starts with.
const FIRST_CORRECTION_ID := 0


## Returns [A, B] once the host and both clients have all three bodies.
func _start_hosted(port: int, registry: String) -> Array[GameSession]:
	registry_path = registry
	var server := _new_session()
	server.local_player_name = "host"
	assert_int(server.host(port, false)).is_equal(OK)
	var clients: Array[GameSession] = []
	for player_name: String in ["a", "b"]:
		var client := _new_session()
		assert_int(client.join("127.0.0.1", port, player_name)).is_equal(OK)
		clients.append(client)
	var all_bodies := func() -> bool:
		var ids := server.join_order()
		return ids.size() == 3 and _sessions.all(func(s: GameSession) -> bool:
			return ids.all(func(id: int) -> bool: return s.get_body(id) != null))
	assert_bool(await _wait_seconds_for(all_bodies, 5.0)).is_true()
	await _seconds(0.3)
	return clients


func _position(body: Node) -> Variant:
	return body.get(&"position")


func _motor(body: Node) -> Variant:
	return body.get(&"motor")


## `start` moved `distance` along the x axis.
func _across(start: Variant, distance: float) -> Variant:
	var axis: Variant = Vector2.RIGHT if start is Vector2 else Vector3.RIGHT
	return start + axis * distance


## Turns off the body's own physics and steps its motor with `move` for `seconds`.
func _walk(body: Node, move: Vector2, seconds: float) -> void:
	body.set_physics_process(false)
	var input := PlayerInput.new()
	input.move = move
	var elapsed := 0.0
	while elapsed < seconds:
		await get_tree().physics_frame
		var delta := get_physics_process_delta_time()
		_motor(body).step(body, input, delta)
		elapsed += delta


## Whether every session's copy of `body` is within `tolerance` of it, once that is so or after 1 s.
func _copies_caught_up(body: Node, peer_id: int, tolerance: float) -> bool:
	var caught_up := func() -> bool:
		return _sessions.all(func(s: GameSession) -> bool:
			return _position(s.get_body(peer_id)).distance_to(_position(body)) <= tolerance)
	return await _wait_seconds_for(caught_up, 1.0)


## A one-element array counting the `corrected` signals of `sync` from now on.
func _corrections(sync: PlayerSync) -> Array[int]:
	var count: Array[int] = [0]
	sync.corrected.connect(func(_to: Variant) -> void: count[0] += 1)
	return count


func test_bodies_spawn_everywhere(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	await _start_hosted(TestPorts.at(33500), registry)
	var ids := _server().join_order()
	assert_int(ids.size()).is_equal(3)
	for session: GameSession in _sessions:
		var bodies := ids.filter(func(id: int) -> bool: return session.get_body(id) != null)
		assert_int(bodies.size()).is_equal(3)
		for id: int in ids:
			var sync := PlayerSync.of(session.get_body(id))
			assert_object(sync).is_not_null()
			assert_int(sync.peer_id).is_equal(id)
			assert_object(sync.session).is_same(session)
			assert_bool(sync.is_local()).is_equal(id == _id(session))
			assert_object(sync.info()).is_same(session.get_player(id))


func test_legal_move_is_relayed(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	var clients := await _start_hosted(TestPorts.at(33501), registry)
	var a_id := _id(clients[0])
	var body := clients[0].get_body(a_id)
	var start: Variant = _position(body)
	await _walk(body, Vector2(0.0, 0.4), 0.5)
	var moved: float = start.distance_to(_position(body))
	var expected: float = _motor(body).walk_speed * 0.2
	assert_float(moved).is_between(expected * 0.9, expected * 1.1)
	assert_bool(await _copies_caught_up(body, a_id, _motor(body).slack * 0.4)).is_true()


## A dedicated server places the body at once, with no shown copy of its own, and relays it.
func test_legal_move_is_relayed_on_a_dedicated_server(registry: String,
		test_parameters := GAME_REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33508), ["a", "b"], &"", registry)
	var a_id := _id(clients[0])
	var body := clients[0].get_body(a_id)
	var start: Variant = _position(body)
	await _walk(body, Vector2(0.0, 0.4), 0.5)
	var moved: float = start.distance_to(_position(body))
	var expected: float = _motor(body).walk_speed * 0.2
	assert_float(moved).is_between(expected * 0.9, expected * 1.1)
	assert_bool(await _copies_caught_up(body, a_id, _motor(body).slack * 0.4)).is_true()
	assert_int(PlayerSync.of(clients[0].get_body(a_id)).get(&"_correction_id")).is_equal(FIRST_CORRECTION_ID)


func test_far_move_is_corrected(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	var clients := await _start_hosted(TestPorts.at(33502), registry)
	var body := clients[0].get_body(_id(clients[0]))
	var sync := PlayerSync.of(body)
	var corrections := _corrections(sync)
	var start: Variant = _position(body)
	body.set(&"position", _across(start, _motor(body).walk_speed * 10.0))
	var corrected := func() -> bool: return corrections[0] >= 1
	assert_bool(await _wait_seconds_for(corrected, 1.0)).is_true()
	await _seconds(0.5)
	assert_int(corrections[0]).is_equal(1)
	assert_float(start.distance_to(_position(body))).is_less_equal(_motor(body).slack)


func test_stale_states_after_correction_are_ignored(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	var clients := await _start_hosted(TestPorts.at(33503), registry)
	var body := clients[0].get_body(_id(clients[0]))
	var sync := PlayerSync.of(body)
	var corrections := _corrections(sync)
	var far: Variant = _across(_position(body), _motor(body).walk_speed * 10.0)
	body.set(&"position", far)
	var corrected := func() -> bool: return corrections[0] >= 1
	assert_bool(await _wait_seconds_for(corrected, 1.0)).is_true()
	# Past the server's spacing between corrections. The server may send the same correction again,
	# which A already has.
	await _seconds(0.3)
	var serial := _server().get_level().serial
	for i: int in 5:
		sync.rpc_id(GameSession.SERVER, &"_report_state", far, _position(body) * 0.0, 0.0,
				FIRST_CORRECTION_ID, serial)
		await _seconds(0.1)
	await _seconds(0.5)
	assert_int(corrections[0]).is_equal(1)


func test_server_teleport_is_not_corrected(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	var clients := await _start_hosted(TestPorts.at(33504), registry)
	var a_id := _id(clients[0])
	var body := clients[0].get_body(a_id)
	var corrections := _corrections(PlayerSync.of(body))
	var to: Variant = _across(_position(body), _motor(body).walk_speed * 3.0)
	var slack: float = _motor(body).slack
	PlayerSync.of(_server().get_body(a_id)).server_teleport(to)
	var arrived := func() -> bool: return _position(body).distance_to(to) <= slack
	assert_bool(await _wait_seconds_for(arrived, 1.0)).is_true()
	await _seconds(1.0)
	assert_int(corrections[0]).is_equal(1)
	assert_float(_position(body).distance_to(to)).is_less_equal(slack)
	assert_float(_position(clients[1].get_body(a_id)).distance_to(to)).is_less_equal(slack)
	assert_float(_position(_server().get_body(a_id)).distance_to(to)).is_less_equal(slack)


func test_states_from_other_peers_are_ignored(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	var clients := await _start_hosted(TestPorts.at(33505), registry)
	var a_id := _id(clients[0])
	var body := clients[0].get_body(a_id)
	var corrections := _corrections(PlayerSync.of(body))
	var start: Variant = _position(body)
	var server_copy := _server().get_body(a_id)
	var b_copy := clients[1].get_body(a_id)
	# Near enough that the server would take it from A.
	var forged: Variant = _across(start, _motor(body).slack * 0.8)
	var forger := PlayerSync.of(b_copy)
	forger.rpc_id(GameSession.SERVER, &"_report_state", forged, start * 0.0, 0.0, FIRST_CORRECTION_ID,
			_server().get_level().serial)
	var largest := 0.0
	var elapsed := 0.0
	while elapsed < 0.5:
		await get_tree().physics_frame
		elapsed += get_physics_process_delta_time()
		largest = maxf(largest, start.distance_to(_position(server_copy)))
		largest = maxf(largest, start.distance_to(_position(b_copy)))
	assert_float(largest).is_less(_motor(body).slack * 0.2)
	assert_int(corrections[0]).is_equal(0)


func test_level_change_is_not_corrected_and_moves_still_relay(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	var clients := await _start_hosted(TestPorts.at(33506), registry)
	var a_id := _id(clients[0])
	var old_body := clients[0].get_body(a_id)
	var old_corrections := _corrections(PlayerSync.of(old_body))
	# Far enough from the spawn point that a state from the old body would fail the new body's check.
	await _walk(old_body, Vector2(0.0, 1.0), 0.6)
	assert_bool(await _copies_caught_up(old_body, a_id, _motor(old_body).slack)).is_true()
	# Counted from the moment the new body spawns on A, before any correction can reach it.
	var new_corrections: Array[int] = [0]
	var spawner := clients[0].get_node("Bodies/BodySpawner") as MultiplayerSpawner
	spawner.spawned.connect(func(node: Node) -> void:
		var spawned_sync := PlayerSync.of(node)
		if spawned_sync != null and spawned_sync.peer_id == a_id:
			spawned_sync.corrected.connect(func(_to: Variant) -> void: new_corrections[0] += 1))
	var old_ids: Array[int] = []
	for session: GameSession in _sessions:
		old_ids.append(session.get_body(a_id).get_instance_id())
	assert_bool(_server().change_level(&"lobby")).is_true()
	# What the old body sends on its next tick if the despawn has not reached A yet.
	PlayerSync.of(old_body).call(&"_send_state")
	var respawned := func() -> bool:
		for i: int in _sessions.size():
			var copy := _sessions[i].get_body(a_id)
			if copy == null or copy.get_instance_id() == old_ids[i]:
				return false
		return true
	assert_bool(await _wait_seconds_for(respawned, 3.0)).is_true()
	var body := clients[0].get_body(a_id)
	await _seconds(0.5)
	assert_int(old_corrections[0]).is_equal(0)
	assert_int(new_corrections[0]).is_equal(0)
	await _walk(body, Vector2(0.0, 0.4), 0.5)
	assert_bool(await _copies_caught_up(body, a_id, _motor(body).slack * 0.4)).is_true()
	assert_int(new_corrections[0]).is_equal(0)


func test_a_correction_id_out_of_step_heals(registry: String, test_parameters := GAME_REGISTRIES) -> void:
	var clients := await _start_hosted(TestPorts.at(33507), registry)
	var a_id := _id(clients[0])
	var body := clients[0].get_body(a_id)
	var corrections := _corrections(PlayerSync.of(body))
	PlayerSync.of(_server().get_body(a_id)).set(&"_correction_id", 3)
	var corrected := func() -> bool: return corrections[0] >= 1
	assert_bool(await _wait_seconds_for(corrected, 1.0)).is_true()
	await _seconds(0.5)
	assert_int(corrections[0]).is_equal(1)
	await _walk(body, Vector2(0.0, 0.4), 0.5)
	assert_bool(await _copies_caught_up(body, a_id, _motor(body).slack * 0.4)).is_true()
	assert_int(corrections[0]).is_equal(1)
