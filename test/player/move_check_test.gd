extends GdUnitTestSuite

func test_legal_move_passes() -> void:
	var c := MoveCheck.new(Vector3.ZERO, 0.0, 5.0, 0.5)
	assert_bool(c.accept(Vector3(5, 0, 0), 1.0)).is_true()
	assert_vector(c.last_good).is_equal(Vector3(5, 0, 0))

func test_too_far_is_rejected_and_kept() -> void:
	var c := MoveCheck.new(Vector3.ZERO, 0.0, 5.0, 0.5)
	assert_bool(c.accept(Vector3(20, 0, 0), 1.0)).is_false()
	assert_vector(c.last_good).is_equal(Vector3.ZERO)

func test_expected_teleport_passes_once() -> void:
	var c := MoveCheck.new(Vector3.ZERO, 0.0, 5.0, 0.5)
	c.expect(Vector3(100, 0, 0))
	assert_bool(c.accept(Vector3(100, 0, 0), 0.1)).is_true()
	assert_bool(c.accept(Vector3(200, 0, 0), 0.2)).is_false()

func test_works_in_2d() -> void:
	var c := MoveCheck.new(Vector2.ZERO, 0.0, 200.0, 16.0)
	assert_bool(c.accept(Vector2(120, 160), 1.0)).is_true()
	assert_bool(c.accept(Vector2(2000, 160), 1.1)).is_false()

func test_failed_move_keeps_the_clock() -> void:
	var c := MoveCheck.new(Vector3.ZERO, 0.0, 5.0, 0.5)
	assert_bool(c.accept(Vector3(50, 0, 0), 1.0)).is_false()
	assert_bool(c.accept(Vector3(10, 0, 0), 2.0)).is_true()
