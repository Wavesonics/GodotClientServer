extends GdUnitTestSuite


func _buffer() -> StateBuffer:
	return StateBuffer.new(0.1, 10.0)


func test_empty_has_nothing() -> void:
	assert_object(_buffer().sample(1.0)).is_null()


func test_blends_between_states_delay_seconds_ago() -> void:
	var buffer := _buffer()
	buffer.push(1.0, Vector3.ZERO, Vector3.ZERO, 0.0)
	buffer.push(1.1, Vector3(2, 0, 0), Vector3(4, 0, 0), 1.0)
	var state := buffer.sample(1.15)
	assert_vector(state.position).is_equal_approx(Vector3(1, 0, 0), Vector3.ONE * 0.001)
	assert_vector(state.velocity).is_equal_approx(Vector3(2, 0, 0), Vector3.ONE * 0.001)
	assert_float(state.facing).is_equal_approx(0.5, 0.001)


func test_holds_the_first_state_until_its_time_and_the_last_after() -> void:
	var buffer := _buffer()
	buffer.push(1.0, Vector2(1, 0), Vector2.ZERO, 0.0)
	buffer.push(1.1, Vector2(2, 0), Vector2.ZERO, 0.0)
	assert_vector(buffer.sample(1.05).position).is_equal(Vector2(1, 0))
	assert_vector(buffer.sample(5.0).position).is_equal(Vector2(2, 0))


func test_a_far_state_is_a_jump_not_a_slide() -> void:
	var buffer := _buffer()
	buffer.push(1.0, Vector3.ZERO, Vector3.ZERO, 0.0)
	buffer.push(1.1, Vector3(1, 0, 0), Vector3.ZERO, 0.0)
	buffer.push(1.2, Vector3(30, 0, 0), Vector3.ZERO, 0.0)
	assert_vector(buffer.sample(1.2).position).is_equal(Vector3(30, 0, 0))
	buffer.push(1.3, Vector3(31, 0, 0), Vector3.ZERO, 0.0)
	assert_vector(buffer.sample(1.35).position).is_equal_approx(Vector3(30.5, 0, 0), Vector3.ONE * 0.001)


func test_facing_turns_the_short_way() -> void:
	var buffer := _buffer()
	buffer.push(1.0, Vector3.ZERO, Vector3.ZERO, PI - 0.1)
	buffer.push(1.1, Vector3.ZERO, Vector3.ZERO, -PI + 0.1)
	assert_float(absf(buffer.sample(1.15).facing)).is_equal_approx(PI, 0.001)
