extends SessionHarness

## What a session leaves behind: its SceneMultiplayers are freed with it, and a join that ends
## before admission leaves the player where they were.

## Nobody listens here.
var dead_port := TestPorts.at(33219)

## Set by test_join_under_the_main_multiplayer for after_test to undo, so a failure part way cannot
## leave the tree's main MultiplayerAPI swapped for later suites.
var _main_swap: Dictionary = {}


func after_test() -> void:
	await super()
	if _main_swap.is_empty():
		return
	var tree := get_tree()
	var client: GameSession = _main_swap.client
	var server_root: Node = _main_swap.server_root
	for session: Node in [client, server_root.get_node_or_null("MainSession")]:
		if is_instance_valid(session):
			(session as GameSession).returns_to_menu = false
			(session as GameSession).leave()
	await _settle(2)
	if is_instance_valid(client):
		client.free()
	if is_instance_valid(server_root):
		server_root.free()
	tree.set_multiplayer(null, _main_swap.server_path)
	tree.set_multiplayer(_main_swap.old_main)
	_main_swap = {}


## Tears `session` down as the harness does, a few frames later.
func _free_session(session: GameSession) -> void:
	session.returns_to_menu = false
	session.leave()
	await _settle(2)
	_sessions.erase(session)
	var path := session.get_path()
	var world := session.get_parent()
	session.free()
	world.free()
	get_tree().set_multiplayer(null, path)
	await _settle(2)


func test_hosted_session_frees_its_multiplayer(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(33200), false)).is_equal(OK)
	await _settle(3)
	var api: WeakRef = weakref(session.multiplayer)
	await _free_session(session)
	assert_object(api.get_ref()).is_null()


func test_joined_session_frees_both_multiplayers(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _new_session()
	assert_int(server.host(TestPorts.at(33201), true)).is_equal(OK)
	var session := _new_session()
	await _settle(3)
	var menu_api: WeakRef = weakref(session.multiplayer)
	assert_int(session.switch_to_join("127.0.0.1", TestPorts.at(33201), "Ada")).is_equal(OK)
	var join_api: WeakRef = weakref(session._switch.join_api())
	var joined := func() -> bool:
		return session.current_level_id() == &"lobby" and session.get_player(_id(session)) != null
	assert_bool(await _wait_seconds_for(joined, 5.0)).is_true()
	# Compared as a bool: an object assertion keeps its value alive until the test ends.
	assert_bool(session.multiplayer == join_api.get_ref()).is_true()
	await _settle(2)
	assert_object(menu_api.get_ref()).is_null()
	await _free_session(session)
	assert_object(join_api.get_ref()).is_null()


func test_cancelled_join_frees_its_multiplayer() -> void:
	var session := _new_session()
	await _settle(3)
	assert_int(session.switch_to_join("127.0.0.1", dead_port, "Ada")).is_equal(OK)
	var join_api: WeakRef = weakref(session._switch.join_api())
	await _settle(3)
	session.leave()
	assert_bool(session.is_connecting()).is_false()
	await _settle(3)
	assert_object(join_api.get_ref()).is_null()


func test_session_freed_during_a_join_frees_it() -> void:
	var session := _new_session()
	await _settle(3)
	assert_int(session.switch_to_join("127.0.0.1", dead_port, "Ada")).is_equal(OK)
	var join_api: WeakRef = weakref(session._switch.join_api())
	var menu_api: WeakRef = weakref(session.multiplayer)
	await _settle(3)
	_sessions.erase(session)
	var path := session.get_path()
	var world := session.get_parent()
	session.free()
	world.free()
	get_tree().set_multiplayer(null, path)
	await _settle(2)
	assert_object(join_api.get_ref()).is_null()
	assert_object(menu_api.get_ref()).is_null()


## A server that accepts the connection and goes away before it admits the player: the player stays
## out of any session, and the menu is asked for once, with the reason.
func test_server_gone_before_admission_requests_the_menu() -> void:
	var raw := ENetMultiplayerPeer.new()
	assert_int(raw.create_server(TestPorts.at(33202))).is_equal(OK)
	var connected: Array[int] = []
	raw.peer_connected.connect(func(id: int) -> void: connected.append(id))
	var session := _new_session()
	session.returns_to_menu = true
	var requests: Array[int] = [0]
	session.menu_requested.connect(func() -> void: requests[0] += 1)
	await _settle(3)
	assert_int(session.switch_to_join("127.0.0.1", TestPorts.at(33202), "Ada")).is_equal(OK)
	var deadline := Clock.now() + 5.0
	while connected.is_empty() and Clock.now() < deadline:
		raw.poll()
		await await_idle_frame()
	assert_array(connected).has_size(1)
	assert_bool(session.is_connecting()).is_true()
	raw.close()
	assert_bool(await _wait_seconds_for(func() -> bool: return not session.is_connecting(), 10.0)).is_true()
	await _settle(3)
	assert_str(session.last_end_reason).is_equal(GameSession.REASON_CONNECT_FAILED)
	assert_bool(session.is_active()).is_false()
	assert_int(requests[0]).is_equal(1)


## The game's own case: the session is under the tree's main MultiplayerAPI, which the join
## replaces. The server is rooted one node above a session of the same name, so both see the same
## paths, as two game processes do.
func test_join_under_the_main_multiplayer(registry: String, test_parameters := REGISTRIES) -> void:
	var tree := get_tree()
	var old_main := tree.get_multiplayer()
	var server_root := SubViewport.new()
	server_root.name = "ServerRoot"
	server_root.own_world_3d = true
	add_child(server_root)
	_main_swap = {"old_main": old_main, "server_root": server_root, "server_path": server_root.get_path(), "client": null}
	var server: GameSession = SESSION_SCENE.instantiate()
	server.name = "MainSession"
	server.advertise_lan = false
	server.level_registry = LevelRegistry.load_from(registry)
	tree.set_multiplayer(SceneMultiplayer.new(), server_root.get_path())
	server_root.add_child(server)
	var fresh_main := SceneMultiplayer.new()
	tree.set_multiplayer(fresh_main)
	var client: GameSession = SESSION_SCENE.instantiate()
	client.name = "MainSession"
	client.advertise_lan = false
	client.returns_to_menu = false
	client.level_registry = LevelRegistry.load_from(registry)
	client.local_player_name = "Ada"
	tree.root.add_child(client)
	_main_swap.client = client
	assert_object(client.multiplayer).is_same(fresh_main)

	assert_int(server.host(TestPorts.at(33203), true)).is_equal(OK)
	await _settle(3)
	var log := TestErrorLog.start()
	assert_int(client.switch_to_join("127.0.0.1", TestPorts.at(33203), "Ada")).is_equal(OK)
	var joined := func() -> bool:
		return client.current_level_id() == &"lobby" and client.get_player(_id(client)) != null
	assert_bool(await _wait_seconds_for(joined, 5.0)).is_true()
	await _settle()
	log.stop()
	assert_array(Array(log.errors())).is_empty()
	assert_object(tree.get_multiplayer()).is_same(client.multiplayer)
	assert_object(client.multiplayer).is_not_same(fresh_main)
	assert_object(server.get_player(_id(client))).is_not_null()
	assert_str(server.get_player(_id(client)).player_name).is_equal("Ada")
