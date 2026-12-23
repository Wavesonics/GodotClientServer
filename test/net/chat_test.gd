extends SessionHarness


func _listen(session: GameSession, into: Array) -> void:
	session.get_node("Chat").received.connect(
			func(peer_id: int, player_name: String, text: String) -> void:
				into.append([peer_id, player_name, text]))


func _chat(session: GameSession) -> Chat:
	return session.get_node("Chat") as Chat


func test_message_reaches_everyone_with_roster_name(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33700), ["ann", "bob"], &"", registry)
	var for_ann: Array = []
	var for_bob: Array = []
	_listen(clients[0], for_ann)
	_listen(clients[1], for_bob)
	_chat(clients[0]).send("  hello\u0007 ")
	var arrived := func() -> bool: return for_ann.size() == 1 and for_bob.size() == 1
	assert_bool(await _wait_seconds_for(arrived, 3.0)).is_true()
	assert_array(for_bob[0]).is_equal([_id(clients[0]), "ann", "hello"])
	assert_array(for_ann[0]).is_equal([_id(clients[0]), "ann", "hello"])


func test_blank_is_dropped(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33701), ["ann", "bob"], &"", registry)
	var heard: Array = []
	_listen(clients[1], heard)
	_chat(clients[0]).send("   \n")
	await _seconds(0.4)
	assert_array(heard).is_empty()


func test_burst_past_limit_is_dropped(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33702), ["ann", "bob"], &"", registry)
	var heard: Array = []
	_listen(clients[1], heard)
	for i: int in 5:
		_chat(clients[0]).send("m%d" % i)
	await _seconds(0.5)
	assert_int(heard.size()).is_equal(3)
	assert_str(heard[0][2]).is_equal("m0")


func test_message_from_unadmitted_peer_is_ignored(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33703), ["ann"], &"", registry)
	var heard: Array = []
	_listen(clients[0], heard)
	_chat(_server())._on_submitted(4242, "hi")
	await _seconds(0.4)
	assert_array(heard).is_empty()


func test_leaving_forgets_the_limiter_entry(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33704), ["ann"], &"", registry)
	var id := _id(clients[0])
	var heard: Array = []
	_listen(_server(), heard)
	var chat := _chat(_server())
	for i: int in 4:
		chat._on_submitted(id, "m%d" % i)
	assert_int(heard.size()).is_equal(3)
	_server().player_left.emit(id)
	chat._on_submitted(id, "again")
	assert_int(heard.size()).is_equal(4)


func test_server_cleans_text_from_a_hostile_client(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33705), ["ann"], &"", registry)
	var heard: Array = []
	_listen(_server(), heard)
	_chat(_server())._on_submitted(_id(clients[0]), "hi\u0007 " + "x".repeat(300))
	assert_int(heard.size()).is_equal(1)
	var text: String = heard[0][2]
	assert_int(text.length()).is_less_equal(ChatRules.MAX_LENGTH)
	assert_bool(text == Handshake.without_controls(text)).is_true()
	assert_str(text).starts_with("hi")


func test_server_drops_blank_text_from_a_hostile_client(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33706), ["ann"], &"", registry)
	var heard: Array = []
	_listen(_server(), heard)
	_chat(_server())._on_submitted(_id(clients[0]), " \t\u0007\n ")
	assert_array(heard).is_empty()


func test_server_caps_a_huge_message_from_a_hostile_client_fast(registry: String,
		test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33707), ["ann"], &"", registry)
	var heard: Array = []
	_listen(_server(), heard)
	var started := Time.get_ticks_msec()
	_chat(_server())._on_submitted(_id(clients[0]), "hi " + "x".repeat(500_000))
	assert_int(Time.get_ticks_msec() - started).is_less(100)
	assert_int(heard.size()).is_equal(1)
	var text: String = heard[0][2]
	assert_int(text.length()).is_equal(ChatRules.MAX_LENGTH)
	assert_str(text).starts_with("hi x")
