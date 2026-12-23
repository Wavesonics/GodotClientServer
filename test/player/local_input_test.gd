extends GdUnitTestSuite


func after_test() -> void:
	Input.action_release(&"move_forward")
	Input.action_release(&"jump")


func test_keys_are_read_when_not_typing() -> void:
	Input.action_press(&"move_forward")
	Input.action_press(&"jump")
	var input := PlayerInput.read_local(0.5, false)
	assert_float(input.move.y).is_equal(1.0)
	assert_bool(input.jump).is_true()


func test_keys_are_ignored_while_typing() -> void:
	Input.action_press(&"move_forward")
	Input.action_press(&"jump")
	var input := PlayerInput.read_local(0.5, true)
	assert_vector(input.move).is_equal(Vector2.ZERO)
	assert_bool(input.jump).is_false()
	assert_float(input.yaw).is_equal(0.5)


func test_text_field_focus_counts_as_typing() -> void:
	var edit := LineEdit.new()
	add_child(edit)
	assert_bool(TextFocus.active(get_viewport())).is_false()
	edit.grab_focus()
	assert_bool(TextFocus.active(get_viewport())).is_true()
	edit.free()
