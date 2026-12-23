extends GdUnitTestSuite


func test_clean_strips_controls_and_caps() -> void:
	var cleaned := ChatRules.clean("hi\u0007\n" + "x".repeat(300))
	assert_int(cleaned.length()).is_equal(ChatRules.MAX_LENGTH)
	assert_bool(cleaned == Handshake.without_controls(cleaned)).is_true()
	assert_str(cleaned).starts_with("hi")


func test_blank_is_dropped() -> void:
	assert_str(ChatRules.clean("  \t\n ")).is_empty()
	assert_str(ChatRules.clean("")).is_empty()


func test_edges_are_stripped() -> void:
	assert_str(ChatRules.clean("  hello \n")).is_equal("hello")


## Client text has no length limit on the wire, so cleaning must not cost more for a longer one.
func test_huge_text_is_capped_fast() -> void:
	var huge := "\u0007" + "x".repeat(500_000)
	var started := Time.get_ticks_msec()
	var cleaned := ChatRules.clean(huge)
	assert_int(Time.get_ticks_msec() - started).is_less(100)
	assert_str(cleaned).is_equal("x".repeat(ChatRules.MAX_LENGTH))
