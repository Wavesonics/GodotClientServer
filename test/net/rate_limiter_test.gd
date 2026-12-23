extends GdUnitTestSuite


func test_burst_then_refill() -> void:
	var limiter := RateLimiter.new(10.0, 3)
	assert_bool(limiter.allow(7, 0.0)).is_true()
	assert_bool(limiter.allow(7, 0.0)).is_true()
	assert_bool(limiter.allow(7, 0.0)).is_true()
	assert_bool(limiter.allow(7, 0.0)).is_false()
	assert_bool(limiter.allow(7, 0.1)).is_true()
	assert_bool(limiter.allow(7, 0.1)).is_false()


func test_keys_are_independent_and_never_exceed_burst() -> void:
	var limiter := RateLimiter.new(10.0, 2)
	assert_bool(limiter.allow(1, 0.0)).is_true()
	assert_bool(limiter.allow(1, 0.0)).is_true()
	assert_bool(limiter.allow(2, 0.0)).is_true()
	var allowed := 0
	for i: int in 10:
		if limiter.allow(1, 100.0):
			allowed += 1
	assert_int(allowed).is_equal(2)


func test_forget_and_time_going_backwards() -> void:
	var limiter := RateLimiter.new(1.0, 1)
	assert_bool(limiter.allow(1, 5.0)).is_true()
	assert_bool(limiter.allow(1, 4.0)).is_false()
	limiter.forget(1)
	assert_bool(limiter.allow(1, 4.0)).is_true()
