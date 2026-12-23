extends GdUnitTestSuite


func test_empty_picks_zero() -> void:
	assert_int(SpawnSlots.pick([] as Array[int])).is_equal(0)


func test_picks_next_after_a_run() -> void:
	assert_int(SpawnSlots.pick([0, 1, 2] as Array[int])).is_equal(3)


func test_reuses_lowest_gap() -> void:
	assert_int(SpawnSlots.pick([1, 2] as Array[int])).is_equal(0)
	assert_int(SpawnSlots.pick([2, 0, 3] as Array[int])).is_equal(1)
