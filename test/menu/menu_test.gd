extends SessionHarness

## The menu on a session of its own, joining a dedicated server with switch_to_join as a player does.

const MENU_SCENE := preload("res://menu/menu.tscn")

var _menus: Array[Menu] = []


func after_test() -> void:
	for menu: Menu in _menus:
		menu.free()
	_menus.clear()
	await super()


func _menu(session: GameSession, port: int) -> Menu:
	var menu: Menu = MENU_SCENE.instantiate()
	add_child(menu)
	_menus.append(menu)
	menu.setup(session, port)
	return menu


func _locked(menu: Menu) -> bool:
	return menu._host_button.disabled and menu._join_button.disabled


func test_host_and_join_are_disabled_while_hosting() -> void:
	var session := _new_session()
	var menu := _menu(session, TestPorts.at(33951))
	assert_int(session.switch_to_host(TestPorts.at(33951))).is_equal(OK)
	assert_bool(await _wait_seconds_for(session.is_active, 3.0)).is_true()
	assert_bool(_locked(menu)).is_true()
	session.leave()
	assert_bool(_locked(menu)).is_false()


## A stray click between admission and session_started would replace the session just joined.
func test_host_and_join_are_disabled_while_a_session_runs() -> void:
	var port := TestPorts.at(33950)
	var server := _new_session()
	assert_int(server.host(port, true)).is_equal(OK)
	var client := _new_session()
	var menu := _menu(client, port)
	assert_bool(_locked(menu)).is_false()
	var at_admission: Array[bool] = []
	client.connecting_changed.connect(func(connecting: bool) -> void:
		if not connecting:
			at_admission.append(_locked(menu)))
	assert_int(client.switch_to_join("127.0.0.1", port, "a")).is_equal(OK)
	assert_bool(_locked(menu)).is_true()
	assert_bool(await _wait_seconds_for(func() -> bool: return not at_admission.is_empty(), 5.0)).is_true()
	assert_bool(at_admission[0]).is_true()
	var started := func() -> bool: return client.get_player(_id(client)) != null
	assert_bool(await _wait_seconds_for(started, 5.0)).is_true()
	assert_bool(_locked(menu)).is_true()
	client.leave()
	assert_bool(_locked(menu)).is_false()
