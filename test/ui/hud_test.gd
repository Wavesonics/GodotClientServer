extends SessionHarness

## The HUD on a client of a dedicated server.

const HUD_SCENE := preload("res://ui/hud.tscn")

var _huds: Array[Hud] = []


func after_test() -> void:
	for hud: Hud in _huds:
		hud.free()
	_huds.clear()
	await super()


func _hud(session: GameSession) -> Hud:
	var hud: Hud = HUD_SCENE.instantiate()
	add_child(hud)
	_huds.append(hud)
	hud.setup(session)
	hud.show()
	return hud


## The next session's chat must not start with the last one's lines.
func test_chat_lines_clear_when_the_session_ends() -> void:
	var clients := await _start(TestPorts.at(33953), ["ann"])
	var hud := _hud(clients[0])
	(clients[0].get_node("Chat") as Chat).send("hello")
	var shown := func() -> bool: return hud._chat_log.text == "ann: hello"
	assert_bool(await _wait_seconds_for(shown, 3.0)).is_true()
	clients[0].leave()
	assert_str(hud._chat_log.text).is_empty()
	assert_int(hud._chat_lines.size()).is_equal(0)


func test_chat_action_opens_the_input() -> void:
	var clients := await _start(TestPorts.at(33952), ["ann"])
	var hud := _hud(clients[0])
	assert_bool(hud._chat_input.visible).is_false()
	var event := InputEventAction.new()
	event.action = &"chat"
	event.pressed = true
	hud._unhandled_input(event)
	assert_bool(hud._chat_input.visible).is_true()
	assert_bool(hud._chat_input.has_focus()).is_true()
