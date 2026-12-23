extends GdUnitTestSuite


func test_spaced() -> void:
	assert_float(Clock.SERVER_INTERVAL_SHARE).is_equal(0.8)
	assert_bool(Clock.spaced(10.0, -INF, 0.25)).is_true()
	assert_bool(Clock.spaced(10.21, 10.0, 0.25)).is_true()
	assert_bool(Clock.spaced(10.19, 10.0, 0.25)).is_false()
	assert_bool(Clock.spaced(10.0, 10.0, 0.0)).is_true()


func test_now_moves_forward() -> void:
	var before := Clock.now()
	OS.delay_msec(5)
	assert_float(Clock.now()).is_greater(before)
