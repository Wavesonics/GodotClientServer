extends GdUnitTestSuite

func _p(a: Array) -> LaunchArgs:
	return LaunchArgs.parse(PackedStringArray(a))

func test_no_args_is_menu() -> void:
	var a := _p([])
	assert_int(a.mode).is_equal(LaunchArgs.Mode.MENU)
	assert_int(a.port).is_equal(0)
	assert_bool(a.lan).is_true()

func test_server_flags() -> void:
	var a := _p(["--server", "--port=31999", "--name=My Server", "--public", "--nolan"])
	assert_int(a.mode).is_equal(LaunchArgs.Mode.SERVER)
	assert_int(a.port).is_equal(31999)
	assert_str(a.server_name).is_equal("My Server")
	assert_bool(a.is_public).is_true()
	assert_bool(a.lan).is_false()

func test_join_with_and_without_port() -> void:
	assert_str(_p(["--join=10.0.0.5"]).address).is_equal("10.0.0.5")
	var a := _p(["--join=10.0.0.5:4000"])
	assert_int(a.mode).is_equal(LaunchArgs.Mode.JOIN)
	assert_str(a.address).is_equal("10.0.0.5")
	assert_int(a.port).is_equal(4000)

func test_bad_port_and_unknown_flags_are_ignored() -> void:
	var a := _p(["--host", "--port=abc", "--port=99999", "--wat", "--level=arena"])
	assert_int(a.mode).is_equal(LaunchArgs.Mode.HOST)
	assert_int(a.port).is_equal(0)
	assert_str(String(a.level)).is_equal("arena")

func test_max_players() -> void:
	assert_int(_p([]).max_players).is_equal(0)
	assert_int(_p(["--max-players=3"]).max_players).is_equal(3)
	assert_int(_p(["--max-players=x"]).max_players).is_equal(0)
	assert_int(_p(["--max-players=-2"]).max_players).is_equal(0)


func test_unusable_join_value_stays_in_menu() -> void:
	assert_int(_p(["--join="]).mode).is_equal(LaunchArgs.Mode.MENU)
	assert_int(_p(["--join=:5"]).mode).is_equal(LaunchArgs.Mode.MENU)


func test_join_bracketed_ipv6_with_port() -> void:
	var a := _p(["--join=[fe80::1]:4000"])
	assert_int(a.mode).is_equal(LaunchArgs.Mode.JOIN)
	assert_str(a.address).is_equal("fe80::1")
	assert_int(a.port).is_equal(4000)


func test_dedicated_build_is_a_server() -> void:
	assert_int(LaunchArgs.parse(PackedStringArray([]), true).mode).is_equal(LaunchArgs.Mode.SERVER)
	assert_int(LaunchArgs.parse(PackedStringArray(["--join=10.0.0.5"]), true).mode).is_equal(LaunchArgs.Mode.SERVER)


func test_every_flag_together() -> void:
	var args := PackedStringArray(["--host", "--port=4000", "--name=Friday", "--player=Hal", "--public",
			"--nolan", "--level=arena", "--max-players=3"])
	var a := LaunchArgs.parse(args)
	assert_int(a.mode).is_equal(LaunchArgs.Mode.HOST)
	assert_int(a.port).is_equal(4000)
	assert_str(a.server_name).is_equal("Friday")
	assert_str(a.player_name).is_equal("Hal")
	assert_bool(a.is_public).is_true()
	assert_bool(a.lan).is_false()
	assert_str(String(a.level)).is_equal("arena")
	assert_int(a.max_players).is_equal(3)
	var joined := LaunchArgs.parse(PackedStringArray(["--join=10.0.0.5:4001"]))
	assert_int(joined.mode).is_equal(LaunchArgs.Mode.JOIN)
	assert_str(joined.address).is_equal("10.0.0.5")
	assert_int(joined.port).is_equal(4001)
