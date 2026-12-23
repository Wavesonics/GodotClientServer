extends GdUnitTestSuite

const REGISTRIES := [["res://test/fixtures/registry_3d.tres"], ["res://test/fixtures/registry_2d.tres"]]
const GAME_REGISTRY := "res://game_3d/level_registry.tres"


func _ids(entries: Array[LevelEntry]) -> Array[String]:
	var ids: Array[String] = []
	for entry: LevelEntry in entries:
		ids.append(String(entry.id))
	return ids


func test_find_lobby(registry: String, test_parameters := REGISTRIES) -> void:
	var entry := LevelRegistry.load_from(registry).find(&"lobby")
	assert_object(entry).is_not_null()
	assert_bool(ResourceLoader.exists(entry.scene_path)).is_true()


func test_find_unknown_is_null(registry: String, test_parameters := REGISTRIES) -> void:
	assert_object(LevelRegistry.load_from(registry).find(&"nope")).is_null()


func test_default_id_is_lobby(registry: String, test_parameters := REGISTRIES) -> void:
	assert_str(String(LevelRegistry.load_from(registry).default_id())).is_equal("lobby")


func test_entries_in_order(registry: String, test_parameters := REGISTRIES) -> void:
	assert_array(_ids(LevelRegistry.load_from(registry).entries)).contains_exactly(["lobby", "other"])


func test_every_entry_instantiates_as_level(registry: String, test_parameters := REGISTRIES) -> void:
	for entry: LevelEntry in LevelRegistry.load_from(registry).entries:
		var node: Node = (load(entry.scene_path) as PackedScene).instantiate()
		assert_bool(node is Level).override_failure_message("%s is not a Level" % entry.id).is_true()
		node.free()


func test_only_other_is_selectable(registry: String, test_parameters := REGISTRIES) -> void:
	assert_array(_ids(LevelRegistry.load_from(registry).selectable())).contains_exactly(["other"])


func test_game_registry_defaults_to_a_lobby_that_is_a_level() -> void:
	var registry := LevelRegistry.load_from(GAME_REGISTRY)
	assert_str(String(registry.default_id())).is_equal("lobby")
	assert_array(_ids(registry.selectable())).contains_exactly(["arena"])
	for entry: LevelEntry in registry.entries:
		var node: Node = (load(entry.scene_path) as PackedScene).instantiate()
		assert_bool(node is Level).is_true()
		node.free()


func test_the_config_names_the_game_registry() -> void:
	assert_str(GameConfig.load_default().level_registry).is_equal(GAME_REGISTRY)


func test_unreadable_path_gives_an_empty_registry() -> void:
	var registry := LevelRegistry.load_from("res://test/fixtures/does_not_exist.tres")
	assert_object(registry).is_not_null()
	assert_array(registry.entries).is_empty()
	assert_str(String(registry.default_id())).is_empty()
