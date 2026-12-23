extends SessionHarness

## Only this suite and lan_advert_test give sessions a repository url or turn LAN on, and on lan_port,
## never the real ServerAdvertiser.DEFAULT_PORT. The repository is a FakeRepository on 127.0.0.1.

var repository_port := TestPorts.at(33231)
var test_port := TestPorts.at(33232)
var other_port := TestPorts.at(33233)
var lan_port := TestPorts.at(33234)
var _protocol: int = GameConfig.load_default().protocol_version

var _fake: FakeRepository = null
var _lists: Array[GameList] = []


func before_test() -> void:
	_fake = FakeRepository.new()
	assert_int(_fake.listen(repository_port)).is_equal(OK)
	add_child(_fake)


func after_test() -> void:
	for list: GameList in _lists:
		list.free()
	_lists.clear()
	await super()
	_fake.stop()
	_fake.free()


func _with_repository(session: GameSession, url: String) -> void:
	var config := session.config.duplicate() as GameConfig
	config.repository_url = url
	session.config = config


func _public_session() -> GameSession:
	var session := _new_session()
	_with_repository(session, _fake.url())
	session.list_publicly = true
	return session


func _list(url: String, lan: bool = false) -> GameList:
	var session := _new_session()
	_with_repository(session, url)
	if lan:
		session.advertise_lan = true
		session.lan_port = lan_port
	var list := GameList.new()
	add_child(list)
	_lists.append(list)
	list.setup(session)
	await _settle(2)
	return list


func _raw(server_name: String, ip: String = "203.0.113.5", port: int = 31000) -> Dictionary:
	return {"ip": ip, "name": server_name, "port": port, "protocol": _protocol, "players": 1, "max_players": 8}


func _near(server_name: String, protocol: int = _protocol, players: int = 0) -> Dictionary:
	return {"name": server_name, "port": 31000, "protocol": protocol, "players": players, "max_players": 8}


func test_a_public_host_registers_updates_on_a_join_and_unregisters_on_leave() -> void:
	var server := _public_session()
	assert_int(server.host(test_port, true)).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests.size() == 1, 3.0)).is_true()
	var post: Dictionary = _fake.requests[0]
	assert_str(post.method).is_equal("POST")
	assert_dict(post.body).is_equal({"name": server.config.game_name, "port": test_port,
			"protocol": server.config.protocol_version, "players": 0, "max_players": server.config.max_players})

	var client := _new_session()
	assert_int(client.join("127.0.0.1", test_port, "Ada")).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests_with("PUT").size() == 1, 3.0)).is_true()
	var put: Dictionary = _fake.requests_with("PUT")[0]
	assert_str(put.path).is_equal("/servers/s1")
	assert_int(put.body.players).is_equal(1)
	assert_bool(JSON.stringify(_fake.requests).contains("Ada")).is_false()

	server.leave()
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests_with("DELETE").size() == 1, 3.0)).is_true()
	assert_str(_fake.requests_with("DELETE")[0].path).is_equal("/servers/s1")
	assert_int(_fake.requests_with("POST").size()).is_equal(1)


func test_quiet_sessions_make_no_request() -> void:
	var unlisted := _new_session()
	_with_repository(unlisted, _fake.url())
	assert_bool(unlisted.list_publicly).is_false()
	assert_int(unlisted.host(test_port, true)).is_equal(OK)

	var blank := _new_session()
	blank.list_publicly = true
	assert_str(blank.config.repository_url).is_empty()
	assert_int(blank.host(other_port, true)).is_equal(OK)

	var client := _public_session()
	assert_int(client.join("127.0.0.1", test_port, "Ada")).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return unlisted.get_player(_id(client)) != null, 3.0)).is_true()
	await _seconds(0.5)
	assert_int(_fake.connections).is_equal(0)


func test_a_game_too_large_to_list_is_not_listed() -> void:
	var server := _public_session()
	var config := server.config.duplicate() as GameConfig
	config.max_players = ServerInfo.MAX_ADVERTISED_PLAYERS + 1
	server.config = config
	var log := TestErrorLog.start()
	assert_int(server.host(test_port, true)).is_equal(OK)
	log.stop()
	assert_int(log.warnings().size()).is_equal(1)
	assert_str(log.warnings()[0]).contains("max_players")
	await _seconds(0.3)
	assert_int(_fake.connections).is_equal(0)


func test_the_list_shows_valid_public_games_only() -> void:
	var long_name := "x".repeat(10000)
	var wrong_types := _raw("Typed")
	wrong_types.port = "31000"
	_fake.servers = [
		_raw("Far game"),
		wrong_types,
		_raw("Portless", "203.0.113.6", 0),
		_raw(long_name, "203.0.113.7"),
		_raw("No address", ""),
		_raw("Named host", "repo.example.com"),
		_raw("Local name", "localhost"),
		_raw("Address with port", "203.0.113.8:31000"),
		_raw("Loopback", "127.0.0.1"),
		_raw("Loopback v6", "::1"),
		_raw("Unspecified", "0.0.0.0"),
		_raw("Unspecified v6", "::"),
		_raw("Broadcast", "255.255.255.255"),
		{"name": "No ip", "port": 31000, "protocol": _protocol, "players": 1, "max_players": 8},
		5,
	]
	var list := await _list(_fake.url())
	assert_bool(await _wait_seconds_for(func() -> bool: return list.shown_names().size() == 2, 3.0)).is_true()
	await _seconds(0.2)
	var names := list.shown_names()
	assert_int(names.size()).is_equal(2)
	assert_bool(names.has("Far game")).is_true()
	assert_bool(names.has("x".repeat(ServerInfo.MAX_NAME))).is_true()
	assert_bool(list.row_button(names.find("Far game")).disabled).is_false()
	assert_str(list.row_detail(names.find("Far game"))).is_equal("Public  1/8")
	assert_str(_fake.requests[0].method).is_equal("GET")


func test_the_list_fetches_again_after_the_refresh_interval() -> void:
	var list := await _list(_fake.url())
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests.size() == 1, 3.0)).is_true()
	list.public_refresh_seconds = 0.3
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests.size() >= 2, 3.0)).is_true()
	list.hide()
	await _settle()
	var count := _fake.requests.size()
	await _seconds(0.8)
	assert_int(_fake.requests.size()).is_equal(count)


## Counts the failed fetches of `list`'s repository client.
func _count_failures(list: GameList) -> Array[int]:
	var failures: Array[int] = [0]
	var client := list.get_node("RepositoryClient") as ServerRepositoryClient
	client.failed.connect(func(_message: String) -> void: failures[0] += 1)
	return failures


func test_the_list_keeps_lan_games_when_the_repository_fails() -> void:
	_fake.mode = FakeRepository.Mode.ERROR_500
	var list := await _list(_fake.url(), true)
	var failures := _count_failures(list)
	var browser := list.get_node("LanBrowser") as LanBrowser
	browser.feed(_near("Near game"), "192.168.1.9")
	list.public_refresh_seconds = 0.3
	assert_bool(await _wait_seconds_for(func() -> bool: return failures[0] >= 2, 3.0)).is_true()
	await _settle()
	assert_array(list.shown_names()).contains_exactly(["Near game"])
	assert_str(list.row_detail(0)).is_equal("LAN  0/8")


func test_public_rows_last_through_one_failed_fetch_only() -> void:
	_fake.servers = [_raw("Far game")]
	var list := await _list(_fake.url())
	var failures := _count_failures(list)
	assert_bool(await _wait_seconds_for(func() -> bool: return list.shown_names().size() == 1, 3.0)).is_true()
	_fake.mode = FakeRepository.Mode.ERROR_500
	list.public_refresh_seconds = 0.3
	assert_bool(await _wait_seconds_for(func() -> bool: return failures[0] == 1, 3.0)).is_true()
	await await_idle_frame()
	assert_array(list.shown_names()).contains_exactly(["Far game"])
	assert_bool(await _wait_seconds_for(func() -> bool: return failures[0] == 2, 3.0)).is_true()
	await await_idle_frame()
	assert_array(list.shown_names()).is_empty()


func test_a_lan_game_and_a_public_one_are_marked_and_lan_comes_first() -> void:
	_fake.servers = [_raw("A public game")]
	var list := await _list(_fake.url(), true)
	var browser := list.get_node("LanBrowser") as LanBrowser
	browser.feed(_near("Z near game"), "192.168.1.9")
	assert_bool(await _wait_seconds_for(func() -> bool: return list.shown_names().size() == 2, 3.0)).is_true()
	assert_array(list.shown_names()).is_equal(["Z near game", "A public game"] as Array[String])
	assert_str(list.row_detail(0)).is_equal("LAN  0/8")
	assert_str(list.row_detail(1)).is_equal("Public  1/8")


func test_a_blank_url_means_no_public_list() -> void:
	var list := await _list("")
	assert_object(list.get_node_or_null("RepositoryClient")).is_null()
	await _seconds(0.5)
	assert_int(_fake.connections).is_equal(0)


func test_harness_sessions_have_no_public_listing() -> void:
	var session := _new_session()
	assert_bool(session.list_publicly).is_false()
	assert_str(session.config.repository_url).is_empty()


func test_lan_is_off_when_the_session_does_not_advertise() -> void:
	var list := await _list("")
	assert_object(list.get_node_or_null("LanBrowser")).is_null()
	assert_str(list.status_text()).is_equal(GameList.LAN_OFF_TEXT)


func test_other_version_and_full_rows_cannot_be_joined() -> void:
	var list := await _list("", true)
	var browser := list.get_node("LanBrowser") as LanBrowser
	browser.feed(_near("Old", _protocol + 1), "192.168.1.9")
	var full := _near("Full")
	full.players = 8
	browser.feed(full, "192.168.1.10")
	browser.feed(_near("Open"), "192.168.1.11")
	await _settle()
	assert_array(list.shown_names()).is_equal(["Full", "Open", "Old"] as Array[String])
	assert_bool(list.row_button(0).disabled).is_true()
	assert_str(list.row_detail(0)).is_equal("LAN  8/8  Full")
	assert_bool(list.row_button(1).disabled).is_false()
	assert_bool(list.row_button(2).disabled).is_true()
	assert_str(list.row_detail(2)).is_equal("LAN  0/8  Other version")


func test_a_join_button_joins_that_game() -> void:
	var server := _new_session()
	assert_int(server.host(test_port, true)).is_equal(OK)
	var list := await _list("", true)
	var joiner := list._session as GameSession
	joiner.local_player_name = "Ada"
	var raw := _near("Local game")
	raw.port = test_port
	(list.get_node("LanBrowser") as LanBrowser).feed(raw, "127.0.0.1")
	await _settle()
	list.row_button(0).pressed.emit()
	await _poll(func() -> bool: return joiner.is_active() and joiner.get_player(_id(joiner)) != null)
	assert_bool(joiner.is_active()).is_true()
	assert_object(server.get_player(_id(joiner))).is_not_null()
	assert_str(joiner.settings.recent_addresses[0]).is_equal("127.0.0.1:%d" % test_port)


func test_the_list_listens_only_while_shown() -> void:
	var list := await _list("", true)
	var browser := list.get_node("LanBrowser") as LanBrowser
	assert_bool(browser.is_listening()).is_true()
	list.hide()
	await await_idle_frame()
	assert_object(list.get_node_or_null("LanBrowser")).is_null()
	list.show()
	await _settle(2)
	assert_bool((list.get_node("LanBrowser") as LanBrowser).is_listening()).is_true()


func test_a_taken_listener_port_is_reported() -> void:
	var holder := PacketPeerUDP.new()
	assert_int(holder.bind(lan_port)).is_equal(OK)
	var log := TestErrorLog.start()
	var list := await _list("", true)
	log.stop()
	holder.close()
	assert_str(list.status_text()).is_equal(GameList.PORT_IN_USE_TEXT)


func test_an_empty_list_says_it_is_looking() -> void:
	var list := await _list("", true)
	assert_str(list.status_text()).is_equal(GameList.LOOKING_TEXT)
	assert_array(list.shown_names()).is_empty()


## A network that filters broadcasts hears nothing, so after a while the list says so.
func test_an_empty_list_points_to_join_by_address_after_a_while() -> void:
	assert_float(GameList.NOTHING_FOUND_SECONDS).is_equal(5.0)
	assert_str(GameList.NOTHING_FOUND_TEXT).is_equal("No LAN games found. Join by address.")
	var list := await _list("", true)
	list.nothing_found_seconds = 0.5
	assert_str(list.status_text()).is_equal(GameList.LOOKING_TEXT)
	var hint := func() -> bool: return list.status_text() == GameList.NOTHING_FOUND_TEXT
	assert_bool(await _wait_seconds_for(hint, 2.0)).is_true()
	var browser := list.get_node("LanBrowser") as LanBrowser
	browser.feed(_near("Hal's game"), "192.168.1.9")
	await _settle(2)
	assert_array(list.shown_names()).is_equal(["Hal's game"] as Array[String])
	assert_str(list.status_text()).is_equal("1 game found.")
	# Once the last game goes, the list looks again for the whole wait before it gives the hint.
	assert_bool(await _wait_seconds_for(func() -> bool: return list.shown_names().is_empty(),
			LanBrowser.FORGET_SECONDS + 2.0)).is_true()
	var emptied_at := Clock.now()
	await _settle(2)
	assert_str(list.status_text()).is_equal(GameList.LOOKING_TEXT)
	assert_bool(await _wait_seconds_for(hint, 2.0)).is_true()
	assert_float(Clock.now() - emptied_at).is_greater_equal(list.nothing_found_seconds - 0.1)


## The list says the port is taken until the other listener lets go, then that it is looking.
func test_the_list_listens_once_the_port_frees() -> void:
	var first := LanBrowser.new()
	first.listen_port = lan_port
	add_child(first)
	var log := TestErrorLog.start()
	var list := await _list("", true)
	assert_str(list.status_text()).is_equal(GameList.PORT_IN_USE_TEXT)
	await _seconds(LanBrowser.RETRY_SECONDS * 2.0 + 0.5)
	log.stop()
	assert_int(log.warnings().size()).is_equal(1)
	assert_str(list.status_text()).is_equal(GameList.PORT_IN_USE_TEXT)
	first.free()
	var looking := func() -> bool: return list.status_text() == GameList.LOOKING_TEXT
	assert_bool(await _wait_seconds_for(looking, LanBrowser.RETRY_SECONDS + 1.0)).is_true()
