extends GdUnitTestSuite


func _info(server_name: String, ip: String = "10.0.0.1", port: int = 31000, protocol: int = 1,
		players: int = 0, max_players: int = 8, is_public: bool = false) -> ServerInfo:
	var info := ServerInfo.new()
	info.name = server_name
	info.ip = ip
	info.port = port
	info.protocol = protocol
	info.players = players
	info.max_players = max_players
	info.is_public = is_public
	return info


func _names(rows: Array[ServerInfo]) -> Array[String]:
	var names: Array[String] = []
	for info: ServerInfo in rows:
		names.append(info.name)
	return names


func test_a_server_on_both_lists_appears_once_marked_lan() -> void:
	var list := ServerList.new()
	list.set_public([_info("Public copy", "10.0.0.1", 31000, 1, 0, 8, true), _info("Elsewhere", "8.8.8.8", 31000, 1, 0, 8, true)])
	list.set_lan([_info("Hal's game", "10.0.0.1", 31000)])
	var rows := list.rows(1)
	assert_int(rows.size()).is_equal(2)
	assert_array(_names(rows)).is_equal(["Hal's game", "Elsewhere"])
	assert_bool(rows[0].is_public).is_false()
	assert_bool(rows[1].is_public).is_true()


func test_same_ip_other_port_is_another_row() -> void:
	var list := ServerList.new()
	list.set_lan([_info("A", "10.0.0.1", 31000), _info("B", "10.0.0.1", 31001)])
	assert_int(list.rows(1).size()).is_equal(2)


func test_compatible_first_then_by_name_ignoring_case() -> void:
	var list := ServerList.new()
	list.set_lan([_info("zeta", "10.0.0.1"), _info("Alpha", "10.0.0.2", 31000, 2), _info("beta", "10.0.0.3"),
			_info("Gamma", "10.0.0.4")])
	list.set_public([_info("apple", "10.0.0.5", 31000, 0, 0, 8, true)])
	assert_array(_names(list.rows(1))).is_equal(["beta", "Gamma", "zeta", "Alpha", "apple"])


func test_lan_games_come_before_public_ones() -> void:
	var public: Array[ServerInfo] = []
	for i: int in 60:
		public.append(_info("0", "203.0.113.%d" % i, 31000, 1, 0, 8, true))
	var list := ServerList.new()
	list.set_public(public)
	list.set_lan([_info("zzz", "10.0.0.1")])
	var rows := list.rows(1)
	assert_int(rows.size()).is_equal(ServerList.MAX_SERVERS)
	assert_str(rows[0].name).is_equal("zzz")
	assert_bool(rows[0].is_public).is_false()
	assert_bool(rows.slice(1).all(func(r: ServerInfo) -> bool: return r.is_public)).is_true()


func test_a_huge_public_list_keeps_every_lan_game() -> void:
	var public: Array[ServerInfo] = []
	for i: int in 5000:
		public.append(_info("A%d" % i, "198.51.%d.%d" % [i / 250, i % 250], 31000, 1, 0, 8, true))
	var lan: Array[ServerInfo] = []
	for i: int in 40:
		lan.append(_info("z%d" % i, "10.0.0.%d" % (i + 1)))
	var list := ServerList.new()
	list.set_public(public)
	list.set_lan(lan)
	var rows := list.rows(1)
	assert_int(rows.size()).is_equal(ServerList.MAX_SERVERS)
	assert_int(rows.filter(func(r: ServerInfo) -> bool: return not r.is_public).size()).is_equal(40)
	assert_bool(rows.slice(0, 40).all(func(r: ServerInfo) -> bool: return not r.is_public)).is_true()


func test_rows_are_capped() -> void:
	var lan: Array[ServerInfo] = []
	for i: int in 5000:
		lan.append(_info("Game %d" % i, "10.0.%d.%d" % [i / 250, i % 250]))
	var list := ServerList.new()
	list.set_lan(lan)
	assert_int(list.rows(1).size()).is_equal(ServerList.MAX_SERVERS)
	assert_int(ServerList.MAX_SERVERS).is_equal(50)


func test_is_full_at_its_boundary() -> void:
	assert_bool(ServerList.is_full(_info("a", "10.0.0.1", 31000, 1, 7, 8))).is_false()
	assert_bool(ServerList.is_full(_info("a", "10.0.0.1", 31000, 1, 8, 8))).is_true()
	assert_bool(ServerList.is_full(_info("a", "10.0.0.1", 31000, 1, 9, 8))).is_true()


func test_compatible_only_with_the_same_protocol() -> void:
	assert_bool(ServerList.compatible(_info("a", "10.0.0.1", 31000, 1), 1)).is_true()
	assert_bool(ServerList.compatible(_info("a", "10.0.0.1", 31000, 2), 1)).is_false()
	assert_bool(ServerList.compatible(_info("a", "10.0.0.1", 31000, 0), 1)).is_false()
