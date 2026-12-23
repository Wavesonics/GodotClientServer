extends GdUnitTestSuite

const RESPAWN := 5.0
const REACH := 1.5


func test_coin_race_has_one_winner() -> void:
	var rules := CollectRules.new(RESPAWN)
	assert_bool(rules.claim(3, 0.5, REACH, 10.0)).is_true()
	assert_bool(rules.claim(3, 0.2, REACH, 10.0)).is_false()
	assert_array(Array(rules.taken())).contains_exactly([3])


func test_out_of_reach_is_refused() -> void:
	var rules := CollectRules.new(RESPAWN)
	assert_bool(rules.claim(1, REACH + 0.01, REACH, 0.0)).is_false()
	assert_array(Array(rules.taken())).is_empty()
	assert_bool(rules.claim(1, REACH, REACH, 0.0)).is_true()


func test_coin_comes_back_after_respawn() -> void:
	var rules := CollectRules.new(RESPAWN)
	assert_bool(rules.claim(2, 0.0, REACH, 1.0)).is_true()
	assert_bool(rules.claim(4, 0.0, REACH, 2.0)).is_true()
	assert_array(rules.release_due(1.0 + RESPAWN - 0.01)).is_empty()
	assert_bool(rules.claim(2, 0.0, REACH, 1.0 + RESPAWN - 0.01)).is_false()
	assert_array(rules.release_due(1.0 + RESPAWN)).contains_exactly([2])
	assert_array(Array(rules.taken())).contains_exactly([4])
	assert_array(rules.release_due(1.0 + RESPAWN)).is_empty()
	assert_bool(rules.claim(2, 0.0, REACH, 1.0 + RESPAWN)).is_true()


func test_leader_none_on_tie() -> void:
	assert_int(CollectRules.leader({7: 2, 9: 2, 11: 1} as Dictionary[int, int])).is_equal(0)
	assert_int(CollectRules.leader({} as Dictionary[int, int])).is_equal(0)


func test_leader_is_the_single_highest() -> void:
	assert_int(CollectRules.leader({7: 2, 9: 3, 11: 1} as Dictionary[int, int])).is_equal(9)
	assert_int(CollectRules.leader({7: 0} as Dictionary[int, int])).is_equal(7)
