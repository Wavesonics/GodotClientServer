extends GdUnitTestSuite

const DELTA := 1.0 / 60.0

func _make_body(at: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.height = 2.0
	capsule.radius = 0.4
	shape.shape = capsule
	body.add_child(shape)
	body.position = at
	add_child(body)
	return body

func _make_floor() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	add_child(floor_body)

func _forward(yaw: float = 0.0) -> PlayerInput:
	var input := PlayerInput.new()
	input.move = Vector2(0, 1)
	input.yaw = yaw
	return input

func _settle(motor: PlayerMotor3D, body: CharacterBody3D) -> void:
	for i in 10:
		await get_tree().physics_frame
		motor.step(body, PlayerInput.new(), DELTA)

func test_walks_at_walk_speed() -> void:
	_make_floor()
	var motor := PlayerMotor3D.new()
	var body := _make_body(Vector3(0, 1.0, 0))
	await _settle(motor, body)
	var start := body.position
	for i in 60:
		await get_tree().physics_frame
		motor.step(body, _forward(), DELTA)
	var moved := body.position - start
	assert_float(moved.z).is_equal_approx(-motor.walk_speed, motor.walk_speed * 0.02)
	assert_float(moved.x).is_equal_approx(0.0, 0.01)

func test_movement_follows_yaw() -> void:
	_make_floor()
	var motor := PlayerMotor3D.new()
	var body := _make_body(Vector3(0, 1.0, 0))
	await _settle(motor, body)
	var start := body.position
	for i in 60:
		await get_tree().physics_frame
		motor.step(body, _forward(PI / 2.0), DELTA)
	var moved := body.position - start
	assert_float(moved.x).is_equal_approx(-motor.walk_speed, motor.walk_speed * 0.02)
	assert_float(moved.z).is_equal_approx(0.0, 0.1)

func test_jump_only_from_floor() -> void:
	_make_floor()
	var motor := PlayerMotor3D.new()
	var body := _make_body(Vector3(0, 1.0, 0))
	await _settle(motor, body)
	var jump := PlayerInput.new()
	jump.jump = true
	await get_tree().physics_frame
	motor.step(body, jump, DELTA)
	assert_float(body.velocity.y).is_equal(motor.jump_velocity)
	await get_tree().physics_frame
	motor.step(body, jump, DELTA)
	var with_jump := body.velocity.y
	assert_float(with_jump).is_less(motor.jump_velocity)
	var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
	assert_float(with_jump).is_equal_approx(motor.jump_velocity - gravity * DELTA, 0.001)

func test_same_input_same_result() -> void:
	_make_floor()
	var motor := PlayerMotor3D.new()
	var a := _make_body(Vector3(0, 1.0, 0))
	var b := _make_body(Vector3(0, 1.0, 0))
	b.add_collision_exception_with(a)
	a.add_collision_exception_with(b)
	for i in 60:
		var input := _forward(0.3)
		input.jump = i % 20 == 0
		await get_tree().physics_frame
		motor.step(a, input, DELTA)
		motor.step(b, input, DELTA)
	assert_vector(a.position).is_equal(b.position)

func test_never_faster_than_max_speed() -> void:
	_make_floor()
	var motor := PlayerMotor3D.new()
	var body := _make_body(Vector3(0, 8.0, 0))
	for i in 120:
		var input := _forward()
		input.jump = i % 10 == 0
		var before := body.position
		await get_tree().physics_frame
		motor.step(body, input, DELTA)
		assert_float(body.position.distance_to(before)).is_less_equal(motor.max_speed() * DELTA + 0.0001)

func test_max_speed_value() -> void:
	var motor := PlayerMotor3D.new()
	assert_float(motor.max_speed()).is_equal_approx(Vector2(5.0, 20.0).length(), 0.0001)
