extends GdUnitTestSuite


func test_default_config_values() -> void:
	var cfg := GameConfig.load_default()
	assert_int(cfg.protocol_version).is_equal(1)
	assert_int(cfg.default_port).is_equal(31000)
	assert_int(cfg.max_players).is_equal(8)
	assert_str(cfg.repository_url).is_empty()
	assert_str(cfg.level_registry).is_equal("res://game_3d/level_registry.tres")
