extends GdUnitTestSuite

func test_player_hosted_is_always_peer_one() -> void:
	assert_int(HostRole.pick(0, [1, 55, 77], true)).is_equal(1)
	assert_int(HostRole.pick(55, [1, 55], true)).is_equal(1)

func test_dedicated_keeps_current_host() -> void:
	assert_int(HostRole.pick(77, [55, 77], false)).is_equal(77)

func test_dedicated_passes_to_first_joined_when_host_leaves() -> void:
	assert_int(HostRole.pick(55, [77, 99], false)).is_equal(77)

func test_dedicated_empty_has_no_host() -> void:
	assert_int(HostRole.pick(55, [], false)).is_equal(0)
