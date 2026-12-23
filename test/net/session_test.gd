extends SessionHarness


func test_host_twice_on_same_port_fails(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var first := _new_session()
	var second := _new_session()
	assert_int(first.host(TestPorts.at(32100), true)).is_equal(OK)
	assert_int(second.host(TestPorts.at(32100), true)).is_not_equal(OK)
	assert_bool(second.is_active()).is_false()
	assert_bool(first.is_active()).is_true()


func test_leave_when_inactive_emits_ended_once() -> void:
	var session := _new_session()
	var reasons: Array[String] = []
	session.session_ended.connect(func(reason: String) -> void: reasons.append(reason))
	session.leave("x")
	assert_array(reasons).contains_exactly(["x"])


func test_player_host_has_own_player_info(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	session.local_player_name = "Ada"
	assert_int(session.host(TestPorts.at(32101), false)).is_equal(OK)
	assert_int(session.get_players().size()).is_equal(1)
	assert_str(session.get_player(1).player_name).is_equal("Ada")
	assert_int(session.host_peer_id()).is_equal(1)
	assert_bool(session.is_dedicated()).is_false()


func test_dedicated_has_no_players(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32102), true)).is_equal(OK)
	assert_array(session.get_players()).is_empty()
	assert_int(session.host_peer_id()).is_equal(0)
	assert_bool(session.is_dedicated()).is_true()


func test_huge_hello_name_is_capped_quickly(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _new_session()
	var client := _new_session()
	assert_int(server.host(TestPorts.at(32103), true)).is_equal(OK)
	assert_int(client.join("127.0.0.1", TestPorts.at(32103), "x".repeat(1000000))).is_equal(OK)
	var start := Time.get_ticks_msec()
	while server.get_players().is_empty() and Time.get_ticks_msec() - start < 10000:
		await get_tree().process_frame
	assert_int(Time.get_ticks_msec() - start).is_less(3000)
	assert_int(server.get_players().size()).is_equal(1)
	assert_int(server.get_players()[0].player_name.length()).is_equal(Handshake.MAX_NAME_LENGTH)


func test_host_after_leave_in_same_frame_names_info_by_peer(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32104), false)).is_equal(OK)
	session.leave()
	assert_bool(session.player_hosted).is_false()
	assert_int(session.host(TestPorts.at(32105), false)).is_equal(OK)
	assert_str(String(session.get_player(1).name)).is_equal("1")


func _wait_until(done: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if done.call():
			return true
		await get_tree().process_frame
	return done.call()


func test_version_mismatch_is_refused_before_any_replication(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _new_session()
	var client := _new_session()
	var config := client.config.duplicate() as GameConfig
	config.protocol_version = 2
	client.config = config
	var ended: Array[String] = []
	var joined: Array[PlayerInfo] = []
	var levels: Array[StringName] = []
	client.session_ended.connect(func(reason: String) -> void: ended.append(reason))
	client.player_joined.connect(func(info: PlayerInfo) -> void: joined.append(info))
	client.level_changed.connect(func(id: StringName) -> void: levels.append(id))
	var server_joined: Array[PlayerInfo] = []
	server.player_joined.connect(func(info: PlayerInfo) -> void: server_joined.append(info))
	var errors := TestErrorLog.start()
	assert_int(server.host(TestPorts.at(32106), true)).is_equal(OK)
	assert_int(client.join("127.0.0.1", TestPorts.at(32106), "Ada")).is_equal(OK)
	assert_bool(await _wait_until(func() -> bool: return not client.is_active(), 10.0)).is_true()
	await _wait_until(func() -> bool: return false, 0.5)
	errors.stop()
	assert_array(Array(errors.errors())).is_empty()
	assert_array(ended).contains_exactly(["Version mismatch: this game is v2, the server is v1."])
	assert_array(server.get_players()).is_empty()
	assert_array(server_joined).is_empty()
	assert_array(joined).is_empty()
	assert_array(levels).is_empty()
	assert_object(client.get_level()).is_null()


## A raw ENet client that connects and never says anything.
func test_silent_peer_is_dropped_and_never_sent_anything(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32107), true)).is_equal(OK)
	var raw := ENetMultiplayerPeer.new()
	assert_int(raw.create_client("127.0.0.1", TestPorts.at(32107))).is_equal(OK)
	var seen := {"connected": false, "packets": 0}
	var poll_raw := func() -> bool:
		raw.poll()
		while raw.get_available_packet_count() > 0:
			raw.get_packet()
			seen["packets"] += 1
		if raw.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			seen["connected"] = true
		return seen["connected"] and raw.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED
	var start := Time.get_ticks_msec()
	var dropped: bool = await _wait_until(poll_raw, GameSession.AUTH_TIMEOUT + 10.0)
	raw.close()
	assert_bool(seen["connected"]).is_true()
	assert_bool(dropped).is_true()
	assert_int(Time.get_ticks_msec() - start).is_less(int((GameSession.AUTH_TIMEOUT + 3.0) * 1000.0))
	assert_int(seen["packets"]).is_equal(0)
	assert_array(server.get_players()).is_empty()


## A client that sends `data` as its handshake. Returns what the server answered, or "" if nothing.
func _send_raw_hello(port: int, data: PackedByteArray) -> String:
	var node := Node.new()
	node.name = "RawClient%d" % port
	var mp := SceneMultiplayer.new()
	get_tree().set_multiplayer(mp, NodePath("%s/%s" % [get_path(), node.name]))
	add_child(node)
	var answer := {"reason": "", "failed": false}
	mp.auth_callback = func(_id: int, reply: PackedByteArray) -> void:
		answer["reason"] = Handshake.decode_reason(reply)
	mp.peer_authenticating.connect(func(id: int) -> void:
		mp.send_auth(id, data)
		mp.complete_auth(id))
	mp.peer_authentication_failed.connect(func(_id: int) -> void: answer["failed"] = true)
	var peer := ENetMultiplayerPeer.new()
	assert_int(peer.create_client("127.0.0.1", port)).is_equal(OK)
	mp.multiplayer_peer = peer
	await _wait_until(func() -> bool: return answer["failed"], 10.0)
	mp.multiplayer_peer.close()
	mp.multiplayer_peer = OfflineMultiplayerPeer.new()
	var path := node.get_path()
	node.free()
	get_tree().set_multiplayer(null, path)
	return answer["reason"]


func test_garbage_hello_is_refused_without_errors(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32108), true)).is_equal(OK)
	var own: int = server.config.protocol_version
	var bad_utf8 := Handshake.encode_hello(own, "Ada")
	bad_utf8.append_array(PackedByteArray([0xc0, 0x80, 0xff]))
	var huge := Handshake.encode_hello(own, "")
	huge.resize(200000)
	var errors := TestErrorLog.start()
	var reasons: Array[String] = []
	for data: PackedByteArray in [PackedByteArray([1, 2, 3]), bad_utf8, huge, var_to_bytes(["Ada", 1])]:
		reasons.append(await _send_raw_hello(TestPorts.at(32108), data))
	errors.stop()
	assert_array(Array(errors.errors())).is_empty()
	assert_array(reasons).is_equal([Handshake.REASON_INVALID, Handshake.REASON_INVALID, Handshake.REASON_INVALID,
			Handshake.REASON_VERSION % [28, own]])
	assert_array(server.get_players()).is_empty()


func test_large_hello_from_a_newer_version_is_refused_for_its_version(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32112), true)).is_equal(OK)
	var newer: int = server.config.protocol_version + 1
	var data := Handshake.encode_hello(newer, "")
	data.append_array("a".repeat(2000).to_utf8_buffer())
	assert_str(await _send_raw_hello(TestPorts.at(32112), data)).is_equal(Handshake.REASON_VERSION % [newer, newer - 1])
	assert_array(server.get_players()).is_empty()


func test_of_finds_the_nearest_session_and_level(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32109), true)).is_equal(OK)
	var level: Level = session.get_level()
	var deep := Node.new()
	var mid := Node.new()
	level.add_child(mid)
	mid.add_child(deep)
	assert_object(GameSession.of(deep)).is_same(session)
	assert_object(Level.of(deep)).is_same(level)
	assert_object(Level.of(level)).is_null()
	assert_object(GameSession.of(session)).is_null()
	assert_object(GameSession.of(null)).is_null()
	assert_object(Level.of(null)).is_null()


func test_leave_inside_a_physics_frame_is_deferred(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32110), true)).is_equal(OK)
	var reasons: Array[String] = []
	session.session_ended.connect(func(reason: String) -> void: reasons.append(reason))
	var active_in_frame: Array[bool] = []
	var leave_twice := func() -> void:
		session.leave("first")
		session.leave("second")
		active_in_frame.append(session.is_active())
	get_tree().physics_frame.connect(leave_twice, CONNECT_ONE_SHOT)
	await get_tree().physics_frame
	assert_bool(Engine.is_in_physics_frame()).is_true()
	assert_array(active_in_frame).is_equal([true])
	assert_bool(session.is_active()).is_true()
	assert_array(reasons).is_empty()
	await await_idle_frame()
	assert_bool(session.is_active()).is_false()
	assert_array(reasons).contains_exactly(["first"])


## A player host and a client of it; the client counts its menu requests in `requests`.
func _player_hosted_pair(port: int, returns_to_menu: bool, requests: Array[int]) -> Array[GameSession]:
	var host := _new_session()
	host.local_player_name = "Hal"
	assert_int(host.host(port, false)).is_equal(OK)
	var client := _new_session()
	client.returns_to_menu = returns_to_menu
	client.menu_requested.connect(func() -> void: requests[0] += 1)
	assert_int(client.join("127.0.0.1", port, "Ada")).is_equal(OK)
	var joined := func() -> bool: return client.get_player(_id(client)) != null and client.get_level() != null
	assert_bool(await _wait_seconds_for(joined, 5.0)).is_true()
	return [host, client]


func test_menu_requested_after_host_quits(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var requests: Array[int] = [0]
	var pair := await _player_hosted_pair(TestPorts.at(32113), true, requests)
	var client := pair[1]
	pair[0].leave()
	assert_bool(await _wait_seconds_for(func() -> bool: return requests[0] > 0, 5.0)).is_true()
	await _settle()
	assert_int(requests[0]).is_equal(1)
	assert_str(client.last_end_reason).is_equal(GameSession.REASON_CONNECTION_ENDED)
	assert_bool(client.is_active()).is_false()


## A dedicated server has no host player, so the reason must not name one.
func test_dedicated_server_stopping_gives_the_connection_reason(registry: String,
		test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(32117), ["a"], &"", registry)
	_server().leave()
	assert_bool(await _wait_seconds_for(func() -> bool: return not clients[0].is_active(), 5.0)).is_true()
	assert_str(clients[0].last_end_reason).is_equal("The connection to the server ended.")


func test_no_menu_request_when_returns_to_menu_is_false(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var requests: Array[int] = [0]
	var pair := await _player_hosted_pair(TestPorts.at(32114), false, requests)
	var client := pair[1]
	pair[0].leave()
	assert_bool(await _wait_seconds_for(func() -> bool: return not client.is_active(), 5.0)).is_true()
	await _settle()
	assert_int(requests[0]).is_equal(0)
	assert_str(client.last_end_reason).is_equal(GameSession.REASON_CONNECTION_ENDED)


## Leave pressed in the frame the host quits, and again in a later frame: one request.
func test_menu_requested_once_when_left_again_after_the_host_quits(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var requests: Array[int] = [0]
	var pair := await _player_hosted_pair(TestPorts.at(32115), true, requests)
	var client := pair[1]
	client.session_ended.connect(func(_reason: String) -> void: client.leave.call_deferred(), CONNECT_ONE_SHOT)
	pair[0].leave()
	assert_bool(await _wait_seconds_for(func() -> bool: return requests[0] > 0, 5.0)).is_true()
	await _settle()
	assert_int(requests[0]).is_equal(1)
	client.leave()
	await _settle()
	assert_int(requests[0]).is_equal(1)
	assert_str(client.last_end_reason).is_equal(GameSession.REASON_CONNECTION_ENDED)


## The menu shows why a join failed, also after the menu already came back for an ended session.
func test_refused_join_from_the_menu_requests_it_with_the_reason(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var requests: Array[int] = [0]
	var pair := await _player_hosted_pair(TestPorts.at(32116), true, requests)
	var server := pair[0]
	var client := pair[1]
	server.leave()
	assert_bool(await _wait_seconds_for(func() -> bool: return requests[0] == 1, 5.0)).is_true()
	assert_int(server.host(TestPorts.at(32116), true)).is_equal(OK)
	var config := client.config.duplicate() as GameConfig
	config.protocol_version = 2
	client.config = config
	assert_int(client.switch_to_join("127.0.0.1", TestPorts.at(32116), "Ada")).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return requests[0] > 1, 5.0)).is_true()
	await _settle()
	assert_int(requests[0]).is_equal(2)
	assert_str(client.last_end_reason).is_equal("Version mismatch: this game is v2, the server is v1.")
	assert_bool(client.is_active()).is_false()
