extends SessionHarness

## Only this suite turns advertising on, and on lan_port, never the real ServerAdvertiser.DEFAULT_PORT.

var lan_port := TestPorts.at(33190)
var test_port := TestPorts.at(33191)


func _lan_session() -> Node:
	var session := _new_session()
	session.advertise_lan = true
	session.lan_port = lan_port
	return session


func _advertisers(root: Node) -> Array[ServerAdvertiser]:
	var found: Array[ServerAdvertiser] = []
	for child: Node in root.get_children():
		if child is ServerAdvertiser:
			found.append(child)
		found.append_array(_advertisers(child))
	return found


func _info(session: Node) -> ServerInfo:
	var advertisers := _advertisers(session)
	assert_int(advertisers.size()).is_equal(1)
	if advertisers.is_empty():
		return null
	assert_int(advertisers[0].broadcastPort).is_equal(lan_port)
	return ServerInfo.parse(advertisers[0].serverInfo, "127.0.0.1")


func test_dedicated_server_advertises_and_counts_players() -> void:
	var server := _lan_session()
	assert_int(server.host(test_port, true)).is_equal(OK)
	var info := _info(server)
	assert_object(info).is_not_null()
	assert_str(info.name).is_equal(server.config.game_name)
	assert_int(info.port).is_equal(test_port)
	assert_int(info.protocol).is_equal(server.config.protocol_version)
	assert_int(info.max_players).is_equal(server.config.max_players)
	assert_int(info.players).is_equal(0)

	var client := _new_session()
	assert_int(client.join("127.0.0.1", test_port, "Ada")).is_equal(OK)
	await _poll(func() -> bool: return _info(server).players == 1)
	assert_int(_info(server).players).is_equal(1)
	assert_array(_advertisers(client)).is_empty()

	client.leave()
	await _poll(func() -> bool: return _info(server).players == 0)
	assert_int(_info(server).players).is_equal(0)

	server.leave()
	await await_idle_frame()
	assert_array(_advertisers(server)).is_empty()


func test_player_host_advertises_its_game_by_the_host_name() -> void:
	var host := _lan_session()
	host.local_player_name = "Hal"
	assert_int(host.host(test_port, false)).is_equal(OK)
	var info := _info(host)
	assert_str(info.name).is_equal("Hal's game")
	assert_int(info.players).is_equal(1)


func test_server_name_is_advertised() -> void:
	var server := _lan_session()
	server.server_name = "Friday [night]\nmatch"
	assert_int(server.host(test_port, true)).is_equal(OK)
	assert_str(_info(server).name).is_equal("Friday night match")


func test_unadvertised_sessions_have_none() -> void:
	var quiet := _new_session()
	assert_bool(quiet.advertise_lan).is_false()
	assert_int(quiet.host(test_port, true)).is_equal(OK)
	assert_array(_advertisers(quiet)).is_empty()


func test_a_client_never_advertises() -> void:
	var server := _new_session()
	assert_int(server.host(test_port, true)).is_equal(OK)
	var client := _lan_session()
	assert_int(client.join("127.0.0.1", test_port, "Ada")).is_equal(OK)
	await _poll(func() -> bool: return client.is_active() and client.get_player(_id(client)) != null)
	assert_array(_advertisers(client)).is_empty()


func test_a_switch_to_host_advertises_on_its_port() -> void:
	var session := _lan_session()
	session.local_player_name = "Hal"
	assert_int(session.switch_to_host(test_port)).is_equal(OK)
	await _poll(func() -> bool: return session.is_active())
	assert_int(session.host_port).is_equal(test_port)
	assert_int(_info(session).port).is_equal(test_port)
	session.leave()
	await await_idle_frame()
	assert_array(_advertisers(session)).is_empty()


func test_a_game_too_large_to_list_is_not_announced() -> void:
	var server := _lan_session()
	var config := server.config.duplicate() as GameConfig
	config.max_players = ServerInfo.MAX_ADVERTISED_PLAYERS + 1
	server.config = config
	var log := TestErrorLog.start()
	assert_int(server.host(test_port, true)).is_equal(OK)
	log.stop()
	assert_array(_advertisers(server)).is_empty()
	assert_int(log.warnings().size()).is_equal(1)
	assert_str(log.warnings()[0]).contains("max_players")
	assert_array(Array(log.errors())).is_empty()


func test_a_game_of_the_largest_listed_size_is_announced() -> void:
	var server := _lan_session()
	var config := server.config.duplicate() as GameConfig
	config.max_players = ServerInfo.MAX_ADVERTISED_PLAYERS
	server.config = config
	assert_int(server.host(test_port, true)).is_equal(OK)
	assert_int(_info(server).max_players).is_equal(ServerInfo.MAX_ADVERTISED_PLAYERS)
