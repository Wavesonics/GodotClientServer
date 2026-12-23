extends SessionHarness

const EMPTY_3D_PATH := "res://test/fixtures/empty_level_3d.tscn"
const EMPTY_2D_PATH := "res://test/fixtures/empty_level_2d.tscn"
const NOT_A_LEVEL_PATH := "res://test/fixtures/not_a_level.tscn"
const PORTAL_PATH := "res://test/fixtures/portal_level.tscn"
const EMPTY_LEVELS := [[EMPTY_3D_PATH], [EMPTY_2D_PATH]]


func _level_children(session: GameSession) -> Array[Level]:
	var levels: Array[Level] = []
	for child: Node in session.get_node("LevelRoot").get_children():
		if child is Level:
			levels.append(child)
	return levels


func _instance(path: String) -> Level:
	var level: Level = auto_free((load(path) as PackedScene).instantiate())
	add_child(level)
	return level


func test_spawn_transform_wraps(path: String, test_parameters := EMPTY_LEVELS) -> void:
	var level := _instance(path)
	var count := level.get_node("SpawnPoints").get_child_count()
	assert_int(count).is_equal(4)
	assert_bool(level.spawn_transform(count + 1) == level.spawn_transform(1)).is_true()
	assert_bool(level.spawn_transform(0) == level.spawn_transform(1)).is_false()


func test_spawn_transform_is_the_markers_global_transform() -> void:
	var level_3d := _instance(EMPTY_3D_PATH)
	var marker_3d := level_3d.get_node("SpawnPoints").get_child(2) as Node3D
	assert_bool(level_3d.spawn_transform(2) is Transform3D).is_true()
	assert_bool(level_3d.spawn_transform(2) == marker_3d.global_transform).is_true()
	var level_2d := _instance(EMPTY_2D_PATH)
	var marker_2d := level_2d.get_node("SpawnPoints").get_child(2) as Node2D
	assert_bool(level_2d.spawn_transform(2) is Transform2D).is_true()
	assert_bool(level_2d.spawn_transform(2) == marker_2d.global_transform).is_true()


func test_spawn_transform_without_markers_is_null() -> void:
	var level: Level = auto_free(Level.new())
	add_child(level)
	assert_object(level.spawn_transform(3)).is_null()


func test_serial_of_finds_the_level() -> void:
	var level := _instance(EMPTY_3D_PATH)
	level.serial = 7
	var deep := Node.new()
	level.get_node("SpawnPoints").add_child(deep)
	assert_int(Level.serial_of(deep)).is_equal(7)
	assert_int(Level.serial_of(level)).is_equal(0)
	assert_int(Level.serial_of(null)).is_equal(0)


func test_host_loads_default_level(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32120), true)).is_equal(OK)
	assert_str(String(session.current_level_id())).is_equal("lobby")
	assert_object(session.get_level()).is_not_null()


func test_host_loads_start_level(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	session.start_level = &"other"
	assert_int(session.host(TestPorts.at(32121), true)).is_equal(OK)
	assert_str(String(session.current_level_id())).is_equal("other")


func test_host_with_unknown_start_level_loads_default(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	session.start_level = &"nope"
	assert_int(session.host(TestPorts.at(32122), true)).is_equal(OK)
	assert_str(String(session.current_level_id())).is_equal("lobby")


func test_change_level_replaces_level(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32123), true)).is_equal(OK)
	var old: Level = session.get_level()
	var changed: Array[StringName] = []
	session.level_changed.connect(func(id: StringName) -> void: changed.append(id))
	assert_bool(session.change_level(&"other")).is_true()
	await await_idle_frame()
	assert_str(String(session.current_level_id())).is_equal("other")
	assert_int(_level_children(session).size()).is_equal(1)
	assert_object(session.get_level()).is_same(_level_children(session)[0])
	assert_object(session.get_level()).is_not_same(old)
	assert_array(changed).contains_exactly([&"other"])


func test_change_level_unknown_keeps_level(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32124), true)).is_equal(OK)
	var level: Level = session.get_level()
	assert_bool(session.change_level(&"nope")).is_false()
	await await_idle_frame()
	assert_str(String(session.current_level_id())).is_equal("lobby")
	assert_object(session.get_level()).is_same(level)


func test_change_level_when_not_server_fails() -> void:
	var session := _new_session()
	assert_bool(session.change_level(&"lobby")).is_false()
	assert_object(session.get_level()).is_null()
	assert_str(String(session.current_level_id())).is_empty()


func test_leave_frees_level(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32125), true)).is_equal(OK)
	session.leave()
	await await_idle_frame()
	assert_object(session.get_level()).is_null()
	assert_array(_level_children(session)).is_empty()
	assert_str(String(session.current_level_id())).is_empty()


func _entry(id: StringName, scene_path: String) -> LevelEntry:
	var entry := LevelEntry.new()
	entry.id = id
	entry.scene_path = scene_path
	return entry


## `lobby_path` first unless blank, then a missing scene and a scene whose root is not a Level.
func _broken_registry(lobby_path: String) -> LevelRegistry:
	var registry := LevelRegistry.new()
	if not lobby_path.is_empty():
		registry.entries.append(_entry(&"lobby", lobby_path))
	registry.entries.append(_entry(&"missing", "res://test/fixtures/does_not_exist.tscn"))
	registry.entries.append(_entry(&"not_level", NOT_A_LEVEL_PATH))
	return registry


func test_change_level_to_missing_scene_keeps_level(path: String, test_parameters := EMPTY_LEVELS) -> void:
	var session := _new_session()
	session.level_registry = _broken_registry(path)
	assert_int(session.host(TestPorts.at(32126), true)).is_equal(OK)
	var level: Level = session.get_level()
	var changed: Array[StringName] = []
	session.level_changed.connect(func(id: StringName) -> void: changed.append(id))
	assert_bool(session.change_level(&"missing")).is_false()
	await await_idle_frame()
	assert_object(session.get_level()).is_same(level)
	assert_str(String(session.current_level_id())).is_equal("lobby")
	assert_array(changed).is_empty()


func test_change_level_to_non_level_scene_keeps_level(path: String, test_parameters := EMPTY_LEVELS) -> void:
	var session := _new_session()
	session.level_registry = _broken_registry(path)
	assert_int(session.host(TestPorts.at(32127), true)).is_equal(OK)
	var level: Level = session.get_level()
	var changed: Array[StringName] = []
	session.level_changed.connect(func(id: StringName) -> void: changed.append(id))
	assert_bool(session.change_level(&"not_level")).is_false()
	await await_idle_frame()
	assert_object(session.get_level()).is_same(level)
	assert_str(String(session.current_level_id())).is_equal("lobby")
	assert_int(_level_children(session).size()).is_equal(1)
	assert_array(changed).is_empty()


func test_host_with_broken_start_level_loads_default(path: String, test_parameters := EMPTY_LEVELS) -> void:
	var session := _new_session()
	session.level_registry = _broken_registry(path)
	session.start_level = &"not_level"
	assert_int(session.host(TestPorts.at(32128), true)).is_equal(OK)
	assert_str(String(session.current_level_id())).is_equal("lobby")


func test_host_with_no_loadable_level_fails(registry: String, test_parameters := REGISTRIES) -> void:
	var session := _new_session()
	session.level_registry = _broken_registry("")
	assert_int(session.host(TestPorts.at(32129), true)).is_not_equal(OK)
	assert_bool(session.is_active()).is_false()
	assert_object(session.get_level()).is_null()
	assert_str(String(session.current_level_id())).is_empty()
	# The port is released, so hosting again with a working registry succeeds.
	session.level_registry = LevelRegistry.load_from(registry)
	assert_int(session.host(TestPorts.at(32129), true)).is_equal(OK)


func test_change_level_from_inside_level(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32130), true)).is_equal(OK)
	# The level itself emits, as a level script or portal signal would; an object cannot be freed while emitting.
	var level: Level = session.get_level()
	level.add_user_signal("entered")
	var results: Array[bool] = []
	level.connect("entered", func() -> void: results.append(session.change_level(&"other")))
	level.emit_signal("entered")
	assert_array(results).contains_exactly([true])
	await await_idle_frame()
	assert_int(_level_children(session).size()).is_equal(1)
	assert_object(session.get_level()).is_not_same(level)
	assert_str(String(session.current_level_id())).is_equal("other")


func test_change_level_from_portal_body_entered() -> void:
	var session := _new_session()
	var registry := LevelRegistry.new()
	registry.entries.append(_entry(&"portal", PORTAL_PATH))
	registry.entries.append(_entry(&"lobby", EMPTY_3D_PATH))
	session.level_registry = registry
	var errors := TestErrorLog.start()
	assert_int(session.host(TestPorts.at(32131), true)).is_equal(OK)
	assert_str(String(session.current_level_id())).is_equal("portal")
	for i: int in 300:
		await get_tree().physics_frame
		if session.current_level_id() == &"lobby":
			break
	await _settle(2)
	errors.stop()
	assert_str(String(session.current_level_id())).is_equal("lobby")
	assert_int(_level_children(session).size()).is_equal(1)
	assert_str(session.get_level().scene_file_path).is_equal(EMPTY_3D_PATH)
	assert_array(Array(errors.errors())).is_empty()


func test_change_level_twice_in_physics_frame_last_wins(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32132), true)).is_equal(OK)
	var level: Level = session.get_level()
	var changed: Array[StringName] = []
	session.level_changed.connect(func(id: StringName) -> void: changed.append(id))
	await get_tree().physics_frame
	assert_bool(Engine.is_in_physics_frame()).is_true()
	assert_bool(session.change_level(&"other")).is_true()
	assert_bool(session.change_level(&"lobby")).is_true()
	assert_object(session.get_level()).is_same(level)
	await _settle(2)
	assert_array(changed).contains_exactly([&"lobby"])
	assert_int(_level_children(session).size()).is_equal(1)
	assert_object(session.get_level()).is_not_same(level)
	assert_str(String(session.current_level_id())).is_equal("lobby")


func test_leave_drops_level_change_from_physics_frame(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32133), true)).is_equal(OK)
	await get_tree().physics_frame
	var changes: Array[StringName] = []
	session.level_changed.connect(func(level_id: StringName) -> void: changes.append(level_id))
	var entered: Array[Node] = []
	var on_added := func(node: Node) -> void:
		if node is Level:
			entered.append(node)
	get_tree().node_added.connect(on_added)
	assert_bool(session.change_level(&"other")).is_true()
	session.leave()
	assert_bool(session.change_level(&"lobby")).is_false()
	await _settle(2)
	get_tree().node_added.disconnect(on_added)
	assert_array(changes).is_empty()
	assert_array(entered).is_empty()
	assert_object(session.get_level()).is_null()
	assert_array(_level_children(session)).is_empty()
	assert_str(String(session.current_level_id())).is_empty()


func test_change_level_when_spawner_cannot_spawn_keeps_level(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32134), true)).is_equal(OK)
	var level: Level = session.get_level()
	var spawner: MultiplayerSpawner = session.get_node("LevelRoot/LevelSpawner")
	spawner.set_multiplayer_authority(2)
	assert_bool(session.change_level(&"other")).is_false()
	await _settle(2)
	assert_object(session.get_level()).is_same(level)
	assert_str(String(session.current_level_id())).is_equal("lobby")
	spawner.set_multiplayer_authority(1)


func _join(server: GameSession, client: GameSession, port: int) -> void:
	assert_int(server.host(port, true)).is_equal(OK)
	assert_int(client.join("127.0.0.1", port, "Ada")).is_equal(OK)
	for i: int in 300:
		await await_idle_frame()
		if client.get_player(client.multiplayer.get_unique_id()) != null and client.get_level() != null:
			return
	fail("client never joined")


func test_connected_client_follows_level_changes(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _new_session()
	var client := _new_session()
	await _join(server, client, TestPorts.at(32135))
	assert_str(String(client.current_level_id())).is_equal("lobby")
	var changed: Array[StringName] = []
	client.level_changed.connect(func(id: StringName) -> void: changed.append(id))

	assert_bool(server.change_level(&"other")).is_true()
	await _settle()
	assert_int(_level_children(client).size()).is_equal(1)
	assert_str(String(client.current_level_id())).is_equal("other")
	var first: Level = client.get_level()

	assert_bool(server.change_level(&"other")).is_true()
	await _settle()
	assert_int(_level_children(client).size()).is_equal(1)
	assert_str(String(client.current_level_id())).is_equal("other")
	assert_object(client.get_level()).is_not_same(first)
	assert_int(client.get_level().serial).is_equal(server.get_level().serial)
	assert_array(changed).contains_exactly([&"other", &"other"])

	var level: Level = client.get_level()
	assert_bool(client.change_level(&"lobby")).is_false()
	await _settle(2)
	assert_object(client.get_level()).is_same(level)
	assert_str(String(client.current_level_id())).is_equal("other")

	client.leave()
	await await_idle_frame()
	assert_array(_level_children(client)).is_empty()
	assert_str(String(client.current_level_id())).is_empty()


func test_client_clears_level_id_on_despawn(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _new_session()
	var client := _new_session()
	await _join(server, client, TestPorts.at(32136))
	var level: Level = server.get_level()
	level.get_parent().remove_child(level)
	level.queue_free()
	await _settle()
	assert_object(client.get_level()).is_null()
	assert_str(String(client.current_level_id())).is_empty()
