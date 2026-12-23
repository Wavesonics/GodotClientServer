extends GdUnitTestSuite

const DELTA := 1.0 / 60.0

func _make_body() -> CharacterBody2D:
	var body := CharacterBody2D.new()
	add_child(body)
	return body

func test_walks_at_walk_speed() -> void:
	var motor := PlayerMotor2D.new()
	var body := _make_body()
	var input := PlayerInput.new()
	input.move = Vector2(0, 1)
	for i in 60:
		await get_tree().physics_frame
		motor.step(body, input, DELTA)
	assert_float(body.position.y).is_equal_approx(-motor.walk_speed, motor.walk_speed * 0.02)
	assert_float(body.position.x).is_equal_approx(0.0, 0.01)

func test_right_is_plus_x() -> void:
	var motor := PlayerMotor2D.new()
	var body := _make_body()
	var input := PlayerInput.new()
	input.move = Vector2(1, 0)
	await get_tree().physics_frame
	motor.step(body, input, DELTA)
	assert_float(body.velocity.x).is_equal(motor.walk_speed)

func test_same_input_same_result() -> void:
	var motor := PlayerMotor2D.new()
	var a := _make_body()
	var b := _make_body()
	for i in 60:
		var input := PlayerInput.new()
		input.move = Vector2(0.6, 0.8)
		await get_tree().physics_frame
		motor.step(a, input, DELTA)
		motor.step(b, input, DELTA)
	assert_vector(a.position).is_equal(b.position)

func test_never_faster_than_max_speed() -> void:
	var motor := PlayerMotor2D.new()
	var body := _make_body()
	for i in 60:
		var input := PlayerInput.new()
		input.move = Vector2(1, 1)
		var before := body.position
		await get_tree().physics_frame
		motor.step(body, input, DELTA)
		assert_float(body.position.distance_to(before)).is_less_equal(motor.max_speed() * DELTA + 0.0001)
