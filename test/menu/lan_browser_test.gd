extends GdUnitTestSuite

var server_port := TestPorts.at(33170)
## Never ServerAdvertiser.DEFAULT_PORT.
var lan_port := TestPorts.at(33172)


func _browser(port: int = lan_port) -> LanBrowser:
	var browser := LanBrowser.new()
	browser.listen_port = port
	add_child(browser)
	return auto_free(browser)


func _raw(server_name: String = "Hal's game", port: int = server_port) -> Dictionary:
	return {"name": server_name, "port": port, "protocol": GameConfig.load_default().protocol_version,
			"players": 1, "max_players": 8}


func _seconds(duration: float) -> void:
	await get_tree().create_timer(duration).timeout


func _settle(frames: int = 20) -> void:
	for i: int in frames:
		await await_idle_frame()


func _wait_seconds_for(done: Callable, seconds: float) -> bool:
	var deadline := Clock.now() + seconds
	while not done.call() and Clock.now() < deadline:
		await await_idle_frame()
	return done.call()


func test_browser_drops_garbage_quietly() -> void:
	var browser := _browser()
	var log := TestErrorLog.start()
	var hostile := _raw()
	hostile["name"] = 12
	var garbage: Array = ["a string", [1, 2, 3], null, 5, hostile, {"name": "x", "port": -1},
			{"name": "y".repeat(100000), "port": 1e300, "protocol": "1", "players": NAN, "max_players": INF}]
	for raw: Variant in garbage:
		browser.feed(raw, "10.0.0.1")
	browser.feed(_raw(), "not an ip!")
	log.stop()
	assert_array(browser.servers()).is_empty()
	assert_array(Array(log.errors())).is_empty()


func test_fed_server_is_forgotten_after_three_quiet_seconds() -> void:
	var browser := _browser()
	var changes: Array[int] = [0]
	browser.changed.connect(func() -> void: changes[0] += 1)
	browser.feed(_raw(), "10.0.0.1")
	assert_int(browser.servers().size()).is_equal(1)
	assert_str(browser.servers()[0].key()).is_equal("10.0.0.1:%d" % server_port)
	await await_idle_frame()
	assert_int(changes[0]).is_equal(1)
	browser.feed(_raw(), "10.0.0.1")
	await await_idle_frame()
	assert_int(changes[0]).is_equal(1)
	# Changes within a frame are told once.
	var fuller := _raw()
	for players: int in [2, 3, 2]:
		fuller["players"] = players
		browser.feed(fuller, "10.0.0.1")
	await await_idle_frame()
	assert_int(changes[0]).is_equal(2)
	assert_int(browser.servers()[0].players).is_equal(2)
	await _seconds(LanBrowser.FORGET_SECONDS - 1.0)
	assert_int(browser.servers().size()).is_equal(1)
	await _seconds(1.5)
	assert_array(browser.servers()).is_empty()
	assert_int(changes[0]).is_equal(3)


func test_browser_lists_only_valid_announcements_from_the_network() -> void:
	var browser := _browser()
	var sender := PacketPeerUDP.new()
	sender.set_dest_address("127.0.0.1", lan_port)
	var log := TestErrorLog.start()
	var garbage := PackedByteArray()
	garbage.resize(5000)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i: int in garbage.size():
		garbage[i] = rng.randi() % 256
	var hostile := {"name": 12, "port": 1e300, "protocol": "1", "players": NAN, "max_players": INF,
			"ip": "6.6.6.6", "extra": "z".repeat(1000)}
	for packet: PackedByteArray in [var_to_bytes("a string"), var_to_bytes([1, 2, 3]), var_to_bytes(31000), garbage,
			var_to_bytes(hostile), PackedByteArray([1, 2, 3])]:
		sender.put_packet(packet)
	await _seconds(0.5)
	assert_array(browser.servers()).is_empty()
	sender.put_packet(var_to_bytes(_raw("Over the wire")))
	assert_bool(await _wait_seconds_for(func() -> bool: return browser.servers().size() == 1, 2.0)).is_true()
	var fuller := _raw("Over the wire")
	fuller["players"] = 3
	sender.put_packet(var_to_bytes(fuller))
	assert_bool(await _wait_seconds_for(func() -> bool: return browser.servers()[0].players == 3, 2.0)).is_true()
	log.stop()
	sender.close()
	assert_int(browser.servers().size()).is_equal(1)
	assert_str(browser.servers()[0].name).is_equal("Over the wire")
	assert_str(browser.servers()[0].ip).is_equal("127.0.0.1")
	assert_array(Array(log.errors())).is_empty()
	# The listener removes a game some time after the cleanup threshold, checked once a second.
	var gone := func() -> bool: return browser.servers().is_empty()
	assert_bool(await _wait_seconds_for(gone, LanBrowser.FORGET_SECONDS + 2.0)).is_true()


func test_a_second_browser_on_the_port_warns_once_and_stays_empty() -> void:
	_browser()
	var log := TestErrorLog.start()
	var second := _browser()
	await _settle(5)
	log.stop()
	assert_array(second.servers()).is_empty()
	assert_array(Array(log.errors())).is_empty()
	assert_int(log.warnings().size()).is_equal(1)
	assert_array(Array(log.messages()).filter(func(line: String) -> bool: return line.contains("Error listening"))).is_empty()


## It keeps trying, warning only once, and listens once the first is gone.
func test_a_second_browser_listens_once_the_first_is_gone() -> void:
	var first := LanBrowser.new()
	first.listen_port = lan_port
	add_child(first)
	var log := TestErrorLog.start()
	var second := _browser()
	assert_bool(second.is_listening()).is_false()
	await _seconds(LanBrowser.RETRY_SECONDS * 2.0 + 0.5)
	log.stop()
	assert_int(log.warnings().size()).is_equal(1)
	# The listener addon prints a line for every port it fails to take; it is never asked to.
	assert_array(Array(log.messages()).filter(func(line: String) -> bool: return line.contains("Error listening"))).is_empty()
	assert_bool(second.is_listening()).is_false()

	first.free()
	assert_bool(await _wait_seconds_for(second.is_listening, LanBrowser.RETRY_SECONDS + 1.0)).is_true()
