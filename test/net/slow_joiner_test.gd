extends SessionHarness

## The server keeps a joiner that is blocked loading its first level on the loading timeouts until
## the joiner reports its level or the grace ends. The server's PeerLink is shortened so a test takes
## seconds: a normal timeout of 1 to 2 s, and a grace of GRACE in place of 30 s. A stalled client
## stops polling its MultiplayerAPI while the server goes on (multiplayer_poll off, the server polled
## by hand), as in level_announce_order_test.gd.

const NORMAL_MIN_MS := 1000
const NORMAL_MAX_MS := 2000
const GRACE := 4.0


func _shortened_server(port: int, grace: float) -> GameSession:
	var server := _new_session()
	var link: PeerLink = server._link
	link.peer_timeout_min_ms = NORMAL_MIN_MS
	link.peer_timeout_max_ms = NORMAL_MAX_MS
	link.level_load_grace = grace
	assert_int(server.host(port, true)).is_equal(OK)
	return server


## A client that stops polling right after it sends its hello, so it is blocked from before the
## server admits it, and the server after it admitted the client. `others` go on polling.
func _stalled_joiner(server: GameSession, port: int, others: Array[GameSession] = []) -> GameSession:
	var client := _new_session()
	assert_int(client.join("127.0.0.1", port, "Ada")).is_equal(OK)
	client.multiplayer.peer_authenticating.connect(func(_id: int) -> void: get_tree().multiplayer_poll = false,
			CONNECT_ONE_SHOT)
	await _poll(func() -> bool: return not get_tree().multiplayer_poll)
	assert_bool(get_tree().multiplayer_poll).is_false()
	await _server_alone(server, 2.0, func() -> bool: return server.get_player(_id(client)) != null, others)
	assert_object(server.get_player(_id(client))).is_not_null()
	assert_object(client.get_level()).is_null()
	return client


## Polls only the server and `others`, for `seconds` or until `done`.
func _server_alone(server: GameSession, seconds: float, done: Callable = func() -> bool: return false,
		others: Array[GameSession] = []) -> void:
	var deadline := Clock.now() + seconds
	while Clock.now() < deadline and not done.call():
		server.multiplayer.poll()
		for other: GameSession in others:
			other.multiplayer.poll()
		await await_idle_frame()


## Loading ends LEVEL_ARRIVED_GRACE after a valid report, so the acks a blocked client sends outlast
## the server's next timeout check.
func _report_taken(server: GameSession, client: GameSession) -> bool:
	return _joined(server, client) and not server._link.is_loading(_id(client))


func _joined(server: GameSession, client: GameSession) -> bool:
	var id := _id(client)
	return client.get_level() != null and client.get_player(id) != null and server.get_player(id) != null


func test_a_slow_joiner_keeps_its_place_and_then_loads(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _shortened_server(TestPorts.at(33300), GRACE)
	var client := await _stalled_joiner(server, TestPorts.at(33300))
	var id := _id(client)
	# Past the normal timeout, within the grace.
	await _server_alone(server, GRACE - 1.0)
	assert_object(server.get_player(id)).is_not_null()
	get_tree().multiplayer_poll = true
	var reported := func() -> bool: return _report_taken(server, client)
	assert_bool(await _wait_seconds_for(reported, 2.0 + PeerLink.LEVEL_ARRIVED_GRACE)).is_true()
	await _seconds(GRACE)
	assert_bool(_joined(server, client)).is_true()
	assert_bool(client.is_active()).is_true()


func test_a_joiner_silent_past_the_grace_is_dropped(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _shortened_server(TestPorts.at(33301), GRACE)
	var client := await _stalled_joiner(server, TestPorts.at(33301))
	var id := _id(client)
	var admitted := Clock.now()
	await _server_alone(server, GRACE - 1.0)
	assert_object(server.get_player(id)).is_not_null()
	var gone := func() -> bool: return server.get_player(id) == null
	await _server_alone(server, 1.0 + NORMAL_MAX_MS / 1000.0 + 2.0, gone)
	assert_bool(gone.call()).is_true()
	assert_float(Clock.now() - admitted).is_greater_equal(GRACE)


## With a grace far longer than the test, only the report can end the loading timeouts.
func test_the_level_report_ends_the_loading_timeout(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _shortened_server(TestPorts.at(33302), 60.0)
	var client := _new_session()
	assert_int(client.join("127.0.0.1", TestPorts.at(33302), "Ada")).is_equal(OK)
	var id := _id(client)
	var reported := func() -> bool: return _report_taken(server, client)
	assert_bool(await _wait_seconds_for(reported, 2.0 + PeerLink.LEVEL_ARRIVED_GRACE)).is_true()
	get_tree().multiplayer_poll = false
	var gone := func() -> bool: return server.get_player(id) == null
	await _server_alone(server, NORMAL_MAX_MS / 1000.0 + 3.0, gone)
	assert_bool(gone.call()).is_true()


func test_a_report_for_another_level_is_ignored(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33303), ["Ada"], &"", registry)
	var server := _server()
	var client := clients[0]
	var id := _id(client)
	var link: PeerLink = server._link
	var loader := client.get_node("LevelRoot") as LevelLoader
	var serial := client.get_level().serial
	link.raise_timeout_for(id, 60.0)
	loader._level_loaded.rpc_id(1, serial + 1)
	# Past the grace a report would end the load in.
	await _seconds(PeerLink.LEVEL_ARRIVED_GRACE + 0.5)
	assert_bool(link.is_loading(id)).is_true()
	loader._level_loaded.rpc_id(1, serial)
	await _settle()
	assert_bool(link.is_loading(id)).is_true()
	var lowered := func() -> bool: return not link.is_loading(id)
	assert_bool(await _wait_seconds_for(lowered, PeerLink.LEVEL_ARRIVED_GRACE + 1.0)).is_true()


## Only the first report of a load counts: a client that repeats it cannot restart the grace, so it is
## on the normal timeouts one grace after its first report.
func test_a_repeated_report_cannot_keep_the_loading_timeouts(registry: String,
		test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33305), ["Ada"], &"", registry)
	var server := _server()
	var client := clients[0]
	var id := _id(client)
	var link: PeerLink = server._link
	var loader := client.get_node("LevelRoot") as LevelLoader
	var serial := client.get_level().serial
	link.raise_timeout_for(id, 60.0)
	var first := Clock.now()
	var lowered_at := -1.0
	while Clock.now() < first + PeerLink.LEVEL_ARRIVED_GRACE + 1.5:
		loader._level_loaded.rpc_id(1, serial)
		var next := Clock.now() + 0.5
		while Clock.now() < next:
			if lowered_at < 0.0 and not link.is_loading(id):
				lowered_at = Clock.now()
			await await_idle_frame()
	assert_float(lowered_at).is_greater(0.0)
	assert_float(lowered_at - first).is_less(PeerLink.LEVEL_ARRIVED_GRACE + 0.5)
	assert_bool(link.is_loading(id)).is_false()


## A grace timer from an earlier raise never ends a later one: the admission's grace ends while the
## peer loads again (a level change, say), and the peer keeps the loading timeouts.
func test_an_earlier_grace_never_ends_a_later_load(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _shortened_server(TestPorts.at(33304), GRACE)
	var client := _new_session()
	assert_int(client.join("127.0.0.1", TestPorts.at(33304), "Ada")).is_equal(OK)
	var id := _id(client)
	assert_bool(await _wait_seconds_for(func() -> bool: return server.get_player(id) != null, 3.0)).is_true()
	var admitted := Clock.now()
	var link: PeerLink = server._link
	assert_bool(await _wait_seconds_for(func() -> bool: return _report_taken(server, client), 3.0)).is_true()
	link.raise_timeout_for(id, 60.0)
	await _seconds(admitted + GRACE + 0.5 - Clock.now())
	assert_bool(link.is_loading(id)).is_true()
	# Still on the long timeout: silent past the normal one, the peer stays.
	get_tree().multiplayer_poll = false
	await _server_alone(server, NORMAL_MAX_MS / 1000.0 + 1.5)
	assert_object(server.get_player(id)).is_not_null()
