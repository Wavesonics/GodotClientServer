extends SessionHarness

## Bodies come from the level's player scene, so these cases give the server's level one before the
## clients join.

const BODIES := [[REGISTRY_3D, "res://test/fixtures/body_3d.tscn"],
		[REGISTRY_2D, "res://test/fixtures/body_2d.tscn"]]


## A server whose level spawns `body_path`, and a client per name once each has every body.
func _start_with_bodies(port: int, client_names: Array[String], registry: String,
		body_path: String) -> Array[GameSession]:
	registry_path = registry
	var server := _new_session()
	assert_int(server.host(port, true)).is_equal(OK)
	server.get_level().player_scene = load(body_path)
	var clients: Array[GameSession] = []
	for player_name: String in client_names:
		var client := _new_session()
		assert_int(client.join("127.0.0.1", port, player_name)).is_equal(OK)
		clients.append(client)
	var everyone: Array[GameSession] = [server]
	everyone.append_array(clients)
	var all_bodies := func() -> bool:
		return everyone.all(func(s: GameSession) -> bool:
			return clients.all(func(c: GameSession) -> bool: return s.get_body(_id(c)) != null))
	assert_bool(await _wait_seconds_for(all_bodies, 5.0)).is_true()
	return clients


func test_no_bodies_without_a_player_scene(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(31410), ["a"], &"", registry)
	assert_object(_server().get_body(_id(clients[0]))).is_null()
	assert_object(clients[0].get_body(_id(clients[0]))).is_null()
	assert_int(_server().get_node("Bodies").get_child_count()).is_equal(1)


func test_bodies_stand_at_spawn_points_with_their_peer_as_authority(registry: String, body_path: String,
		test_parameters := BODIES) -> void:
	var clients := await _start_with_bodies(TestPorts.at(31411), ["a", "b"], registry, body_path)
	var level := _server().get_level()
	var order := _server().join_order()
	assert_int(order.size()).is_equal(2)
	for i: int in order.size():
		var id := order[i]
		for session: GameSession in [_server(), clients[0], clients[1]]:
			var body := session.get_body(id)
			assert_str(body.scene_file_path).is_equal(body_path)
			assert_int(body.get_multiplayer_authority()).is_equal(id)
			assert_bool(body.get(&"transform") == level.spawn_transform(i)).is_true()


func test_a_leaver_loses_its_body_and_its_slot_is_reused(registry: String, body_path: String,
		test_parameters := BODIES) -> void:
	var clients := await _start_with_bodies(TestPorts.at(31412), ["a", "b"], registry, body_path)
	var server := _server()
	var first_id := _id(clients[0])
	var second_id := _id(clients[1])
	_leave(clients[0])
	var gone := func() -> bool:
		return server.get_body(first_id) == null and clients[1].get_body(first_id) == null
	assert_bool(await _wait_seconds_for(gone, 3.0)).is_true()
	assert_object(server.get_body(second_id)).is_not_null()
	var late := _new_session()
	assert_int(late.join("127.0.0.1", TestPorts.at(31412), "c")).is_equal(OK)
	var late_body := func() -> bool: return server.get_body(_id(late)) != null
	assert_bool(await _wait_seconds_for(late_body, 3.0)).is_true()
	assert_bool(server.get_body(_id(late)).get(&"transform") == server.get_level().spawn_transform(0)).is_true()
