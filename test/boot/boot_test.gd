extends SessionHarness

const BOOT := preload("res://boot/boot.gd")


## The --player value becomes the launch name, which the session's chosen name prefers to the saved
## one; without it the saved name is used.
func test_launch_name_comes_from_the_player_argument() -> void:
	var session: GameSession = _new_session()
	session.settings.player_name = "Ada"
	BOOT.apply_args(session, LaunchArgs.parse(PackedStringArray(["--join=10.0.0.5", "--player=Hal"])))
	assert_str(session.local_player_name).is_equal("Hal")
	assert_str(session.chosen_name()).is_equal("Hal")

	BOOT.apply_args(session, LaunchArgs.parse(PackedStringArray(["--join=10.0.0.5"])))
	assert_str(session.local_player_name).is_empty()
	assert_str(session.chosen_name()).is_equal("Ada")

	session.settings.player_name = ""
	assert_str(session.chosen_name()).is_empty()


func test_session_values_follow_the_arguments() -> void:
	var session: GameSession = _new_session()
	BOOT.apply_args(session, LaunchArgs.parse(PackedStringArray(["--server", "--level=arena", "--name=Friday",
			"--public", "--nolan", "--max-players=3"])))
	assert_str(String(session.start_level)).is_equal("arena")
	assert_str(session.server_name).is_equal("Friday")
	assert_bool(session.list_publicly).is_true()
	assert_bool(session.advertise_lan).is_false()
	assert_int(session.config.max_players).is_equal(3)


## The shared default config is copied, never changed.
func test_max_players_leaves_the_default_config_alone() -> void:
	var session: GameSession = _new_session()
	BOOT.apply_args(session, LaunchArgs.parse(PackedStringArray(["--server", "--max-players=3"])))
	assert_int(GameConfig.load_default().max_players).is_equal(8)

	BOOT.apply_args(session, LaunchArgs.parse(PackedStringArray(["--server"])))
	assert_int(session.config.max_players).is_equal(3)


func test_port_comes_from_the_arguments_or_the_config() -> void:
	var session: GameSession = _new_session()
	assert_int(BOOT.port_for(session, LaunchArgs.parse(PackedStringArray(["--host", "--port=4000"])))).is_equal(4000)
	assert_int(BOOT.port_for(session, LaunchArgs.parse(PackedStringArray(["--join=10.0.0.5:4001"])))).is_equal(4001)
	assert_int(BOOT.port_for(session, LaunchArgs.parse(PackedStringArray(["--host"])))).is_equal(
			session.config.default_port)


func test_dedicated_build_runs_server_without_menu() -> void:
	var session: GameSession = _new_session()
	session.returns_to_menu = true
	var args := LaunchArgs.parse(PackedStringArray(), true)
	assert_int(args.mode).is_equal(LaunchArgs.Mode.SERVER)
	BOOT.apply_args(session, args)
	assert_bool(session.returns_to_menu).is_false()


func test_windowed_modes_return_to_the_menu() -> void:
	for raw: Array in [[], ["--host"], ["--join=10.0.0.5"]]:
		var session: GameSession = _new_session()
		session.returns_to_menu = false
		BOOT.apply_args(session, LaunchArgs.parse(PackedStringArray(raw)))
		assert_bool(session.returns_to_menu).is_true()
