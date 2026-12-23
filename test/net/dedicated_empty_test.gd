extends SessionHarness

## A dedicated server everyone has left stays up and goes back to the registry default level, so the
## next joiner starts in a fresh lobby.


func test_empty_dedicated_server_returns_to_default_level(registry: String,
		test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(31400), ["a"], &"other", registry)
	assert_str(String(_server().current_level_id())).is_equal("other")
	_leave(clients[0])
	await _wait_seconds_for(func() -> bool: return _server().current_level_id() == &"lobby", 3.0)
	assert_str(String(_server().current_level_id())).is_equal("lobby")
	assert_bool(_server().is_active()).is_true()


func test_server_with_a_player_left_keeps_its_level(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(31401), ["a", "b"], &"other", registry)
	var server := _server()
	var serial := server.get_level().serial
	_leave(clients[0])
	var gone := func() -> bool: return server.get_players().size() == 1
	assert_bool(await _wait_seconds_for(gone, 3.0)).is_true()
	await _settle()
	assert_str(String(server.current_level_id())).is_equal("other")
	assert_int(server.get_level().serial).is_equal(serial)


func test_player_hosted_server_never_changes_level_for_leavers(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var host := _new_session()
	host.start_level = &"other"
	assert_int(host.host(TestPorts.at(31402), false)).is_equal(OK)
	var client := _new_session()
	assert_int(client.join("127.0.0.1", TestPorts.at(31402), "a")).is_equal(OK)
	var id := _id(client)
	var joined := func() -> bool: return host.get_player(id) != null
	assert_bool(await _wait_seconds_for(joined, 3.0)).is_true()
	client.leave()
	var gone := func() -> bool: return host.get_player(id) == null
	assert_bool(await _wait_seconds_for(gone, 3.0)).is_true()
	await _settle()
	assert_str(String(host.current_level_id())).is_equal("other")
