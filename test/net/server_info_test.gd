extends GdUnitTestSuite


func _raw() -> Dictionary:
	return {"name": "Hal's game", "port": 31000, "protocol": 1, "players": 2, "max_players": 8}


func test_valid_dictionary_parses_and_round_trips() -> void:
	var info := ServerInfo.parse(_raw(), "192.168.1.20")
	assert_object(info).is_not_null()
	assert_str(info.name).is_equal("Hal's game")
	assert_str(info.ip).is_equal("192.168.1.20")
	assert_int(info.port).is_equal(31000)
	assert_int(info.protocol).is_equal(1)
	assert_int(info.players).is_equal(2)
	assert_int(info.max_players).is_equal(8)
	assert_bool(info.is_public).is_false()
	assert_str(info.key()).is_equal("192.168.1.20:31000")
	assert_dict(info.to_dictionary()).is_equal(_raw())
	assert_bool(info.to_dictionary().has("ip")).is_false()
	var again := ServerInfo.parse(info.to_dictionary(), info.ip)
	assert_dict(again.to_dictionary()).is_equal(_raw())


func test_unusable_input_is_null() -> void:
	var log := TestErrorLog.start()
	var cases: Array = [
		["not a dictionary", "x", "10.0.0.1"],
		["an array", [1, 2], "10.0.0.1"],
		["null", null, "10.0.0.1"],
	]
	var changes: Array = [
		["missing name", "name", null],
		["name an int", "name", 5],
		["port 0", "port", 0],
		["port 65536", "port", 65536],
		["port a string", "port", "31000"],
		["players -1", "players", -1],
		["max_players 0", "max_players", 0],
		["max_players 65", "max_players", 65],
		["port 31000.5", "port", 31000.5],
		["port infinite", "port", INF],
		["port NaN", "port", NAN],
		["players huge", "players", 1e300],
		["protocol a bool", "protocol", true],
	]
	for change: Array in changes:
		var raw := _raw()
		if change[2] == null:
			raw.erase(change[1])
		else:
			raw[change[1]] = change[2]
		cases.append([change[0], raw, "10.0.0.1"])
	cases.append(["blank ip", _raw(), ""])
	cases.append(["ip with a port", _raw(), "10.0.0.1:80"])
	cases.append(["ip with a space", _raw(), "10.0.0 .1"])
	for c: Array in cases:
		assert_object(ServerInfo.parse(c[1], c[2])).override_failure_message("parsed: %s" % c[0]).is_null()
	log.stop()
	assert_array(Array(log.errors())).is_empty()


func test_hostile_name_comes_out_clean_and_short() -> void:
	var raw := _raw()
	raw["name"] = "[b]Big[/b]\n\tgame\r\n" + "x".repeat(10000)
	var info := ServerInfo.parse(raw, "10.0.0.1")
	assert_object(info).is_not_null()
	assert_int(info.name.length()).is_less_equal(ServerInfo.MAX_NAME)
	assert_bool(info.name.contains("[")).is_false()
	assert_bool(info.name.contains("]")).is_false()
	assert_bool(info.name.contains("\n")).is_false()
	assert_bool(info.name.contains("\t")).is_false()
	assert_str(info.name.left(13)).is_equal("bBig/b game x")


func test_names_up_to_max_name_are_kept() -> void:
	var raw := _raw()
	raw["name"] = "y".repeat(ServerInfo.MAX_NAME + 5)
	assert_str(ServerInfo.parse(raw, "10.0.0.1").name).is_equal("y".repeat(ServerInfo.MAX_NAME))


func test_whole_floats_are_accepted() -> void:
	var raw := {"name": "Json", "port": 31000.0, "protocol": 1.0, "players": 0.0, "max_players": 64.0}
	var info := ServerInfo.parse(raw, "10.0.0.1")
	assert_object(info).is_not_null()
	assert_int(info.port).is_equal(31000)
	assert_int(info.max_players).is_equal(64)


func test_extra_keys_are_ignored() -> void:
	var raw := _raw()
	raw["extra"] = {"nested": "z".repeat(1024 * 1024)}
	raw["ip"] = "6.6.6.6"
	raw[7] = "seven"
	var info := ServerInfo.parse(raw, "10.0.0.1")
	assert_object(info).is_not_null()
	assert_str(info.ip).is_equal("10.0.0.1")
	assert_dict(info.to_dictionary()).is_equal(_raw())


func test_ipv6_key() -> void:
	var info := ServerInfo.parse(_raw(), "fe80::1")
	assert_str(info.key()).is_equal("fe80::1:31000")
	assert_str(info.address_text()).is_equal("[fe80::1]:31000")
	assert_str(ServerInfo.parse(_raw(), "10.0.0.1").address_text()).is_equal("10.0.0.1:31000")


func test_public_list_refuses_loopback_unspecified_and_broadcast() -> void:
	for ip: String in ["127.0.0.1", "127.5.6.7", "0.0.0.0", "0.1.2.3", "255.255.255.255", "::1", "::",
			"0:0:0:0:0:0:0:1", "0::0", "::ffff:127.0.0.1", "::ffff:0.0.0.0", "::FFFF:255.255.255.255"]:
		assert_bool(ServerInfo.may_list_publicly(ip)).override_failure_message("accepted %s" % ip).is_false()
	for ip: String in ["203.0.113.5", "10.0.0.1", "192.168.1.255", "2001:db8::1", "fe80::1", "::ffff:203.0.113.5",
			"128.0.0.1", "1::"]:
		assert_bool(ServerInfo.may_list_publicly(ip)).override_failure_message("refused %s" % ip).is_true()


## The broadcast address written other ways is still the broadcast address. Godot 4.7 refuses these
## forms as IP addresses before the numbers are compared, so the comparison is also checked alone.
func test_public_list_refuses_the_broadcast_address_however_written() -> void:
	for ip: String in ["255.255.255.0255", "+255.255.255.255", "255.255.0255.255", "::ffff:255.255.255.0255"]:
		assert_bool(ServerInfo.may_list_publicly(ip)).override_failure_message("accepted %s" % ip).is_false()
		if not ip.contains(":"):
			assert_bool(ServerInfo._may_list_v4(ip)).override_failure_message("numbers accepted %s" % ip).is_false()
	assert_bool(ServerInfo._may_list_v4("192.168.1.255")).is_true()
