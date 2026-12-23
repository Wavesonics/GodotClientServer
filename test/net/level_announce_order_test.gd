extends SessionHarness

## A client never logs a missing-node error for a level object's announcement, however late it joins
## or loads: the level spawn and the announcements share the reliable ordered channel, so a client
## always has the level before any announcement for it. Level objects must not announce with
## unreliable RPCs, which could overtake the spawn. The fixture levels' Announcer stands in for such
## an object.

const MISSING_NODE := "Node not found"
## Seconds a join, a level change or an announcement may take to arrive: deadlines, not windows.
const ARRIVAL_SECONDS := 5.0
## Frames the server goes on announcing after the joiner has its level.
const AFTER_LEVEL_FRAMES := 10


func _announcer(session: GameSession) -> TestAnnouncer:
	return session.get_level().get_node("Announcer") as TestAnnouncer


## Counts every announcement on each level `session` spawns from now on, as the level arrives.
func _count_announcements(session: GameSession, count: Array[int]) -> void:
	(session.get_node("LevelRoot") as LevelLoader).spawner().spawned.connect(func(level: Node) -> void:
		(level.get_node("Announcer") as TestAnnouncer).shown.connect(func(_peer: int) -> void: count[0] += 1))


func test_late_joiner_while_the_server_announces_every_frame(registry: String,
		test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(32980), ["Ada"], &"other", registry)
	var server := _server()
	var ada_id := _id(clients[0])
	var announcer := _announcer(server)
	var log := TestErrorLog.start()
	var cy := _new_session()
	var shown: Array[int] = [0]
	_count_announcements(cy, shown)
	assert_int(cy.join("127.0.0.1", TestPorts.at(32980), "Cy")).is_equal(OK)
	var deadline := Clock.now() + ARRIVAL_SECONDS
	while cy.get_level() == null and Clock.now() < deadline:
		announcer.announce.rpc(ada_id)
		await await_idle_frame()
	for i: int in AFTER_LEVEL_FRAMES:
		announcer.announce.rpc(ada_id)
		await await_idle_frame()
	await _wait_seconds_for(func() -> bool: return shown[0] > 0, ARRIVAL_SECONDS)
	log.stop()
	assert_object(cy.get_level()).is_not_null()
	assert_int(shown[0]).is_greater(0)
	assert_array(log.errors()).is_empty()


func test_announcement_in_the_poll_that_connects_the_joiner(registry: String,
		test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(32981), ["Ada"], &"other", registry)
	var server := _server()
	var ada_id := _id(clients[0])
	var announcer := _announcer(server)
	var connected: Array[int] = [0]
	server.multiplayer.peer_connected.connect(func(_peer: int) -> void:
		connected[0] += 1
		announcer.announce.rpc(ada_id))
	var log := TestErrorLog.start()
	var cy := _new_session()
	var shown: Array[int] = [0]
	_count_announcements(cy, shown)
	assert_int(cy.join("127.0.0.1", TestPorts.at(32981), "Cy")).is_equal(OK)
	await _wait_seconds_for(func() -> bool: return cy.get_level() != null and shown[0] >= 1, ARRIVAL_SECONDS)
	await _settle()
	log.stop()
	assert_int(connected[0]).is_equal(1)
	assert_object(cy.get_level()).is_not_null()
	assert_int(shown[0]).is_greater_equal(1)
	assert_array(log.errors()).is_empty()


func test_announcement_right_after_a_level_change_arrives(registry: String,
		test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(32982), ["Ada", "Bob"], &"other", registry)
	var server := _server()
	var bob := clients[1]
	var shown: Array[int] = [0]
	_count_announcements(bob, shown)
	var log := TestErrorLog.start()
	assert_bool(server.change_level(&"lobby")).is_true()
	_announcer(server).announce.rpc(_id(clients[0]))
	await _wait_seconds_for(func() -> bool: return shown[0] == 1, ARRIVAL_SECONDS)
	await _settle()
	log.stop()
	assert_int(shown[0]).is_equal(1)
	# A level change frees the old level's nodes while unreliable syncs for them may still be in flight.
	assert_array(log.errors_but_stale_sync()).is_empty()


## Bob processes nothing for 30 frames after the server changes level, while the server announces on
## the new level every frame; once he catches up he has the level and every announcement.
func test_slow_loader_logs_nothing_and_gets_every_announcement(registry: String,
		test_parameters := REGISTRIES) -> void:
	const FRAMES := 30
	var clients := await _start(TestPorts.at(32983), ["Ada", "Bob"], &"other", registry)
	var server := _server()
	var ada := clients[0]
	var bob := clients[1]
	var ada_id := _id(ada)
	var shown: Array[int] = [0]
	_count_announcements(bob, shown)
	var log := TestErrorLog.start()
	get_tree().multiplayer_poll = false
	assert_bool(server.change_level(&"lobby")).is_true()
	var announcer := _announcer(server)
	for i: int in FRAMES:
		announcer.announce.rpc(ada_id)
		server.multiplayer.poll()
		ada.multiplayer.poll()
		await await_idle_frame()
	assert_int(shown[0]).is_equal(0)
	get_tree().multiplayer_poll = true
	await _wait_seconds_for(func() -> bool: return shown[0] == FRAMES, ARRIVAL_SECONDS)
	await _settle()
	log.stop()
	assert_str(String(bob.current_level_id())).is_equal("lobby")
	assert_int(bob.get_level().serial).is_equal(server.get_level().serial)
	assert_int(shown[0]).is_equal(FRAMES)
	assert_array(log.errors_but_stale_sync()).is_empty()


## The control: the logger does catch the error the other tests rule out.
func test_announcement_from_a_node_the_client_lacks_is_logged(registry: String,
		test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(32984), ["Ada"], &"other", registry)
	var server := _server()
	var server_only := TestAnnouncer.new()
	server_only.name = "ServerOnly"
	server.get_level().add_child(server_only)
	var log := TestErrorLog.start()
	server_only.announce.rpc(_id(clients[0]))
	var missing_errors := func() -> Array:
		return Array(log.errors()).filter(func(entry: String) -> bool: return entry.contains(MISSING_NODE))
	await _wait_seconds_for(func() -> bool: return not missing_errors.call().is_empty(), ARRIVAL_SECONDS)
	log.stop()
	var missing: Array = missing_errors.call()
	assert_array(missing).is_not_empty()
