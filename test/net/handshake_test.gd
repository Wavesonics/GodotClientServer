extends GdUnitTestSuite

func test_accepts_matching_version_with_room() -> void:
	assert_str(Handshake.validate(1, 1, 7, 8)).is_empty()

func test_refuses_version_mismatch_before_full() -> void:
	assert_str(Handshake.validate(2, 1, 8, 8)).is_equal("Version mismatch: this game is v2, the server is v1.")

## The version is checked before the player count, so a mismatched hello on a full server says why.
func test_a_hello_of_another_version_is_refused_for_its_version() -> void:
	var own := GameConfig.load_default().protocol_version
	var reason := Handshake.validate_hello(Handshake.encode_hello(own + 1, "Ada"), own, 8, 8)
	assert_str(reason).is_equal(Handshake.REASON_VERSION % [own + 1, own])

func test_refuses_full_server() -> void:
	assert_str(Handshake.validate(1, 1, 8, 8)).is_equal("The server is full.")

func test_sanitize_name() -> void:
	assert_str(Handshake.sanitize_name("  Ada  ")).is_equal("Ada")
	assert_str(Handshake.sanitize_name("")).is_equal("Player")
	assert_str(Handshake.sanitize_name(" \n\t ")).is_equal("Player")
	assert_str(Handshake.sanitize_name("[b]Big[/b]\nName")).is_equal("bBig/b Name")
	assert_int(Handshake.sanitize_name("x".repeat(100)).length()).is_equal(24)


## Line and paragraph separators, bidi controls, zero-width and invisible characters become spaces,
## so a name cannot look like two lines or reorder the text around it.
func test_sanitize_name_drops_invisible_formatting() -> void:
	for code: int in [0x2028, 0x2029, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069,
			0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0xFEFF, 0x00AD, 0x061C, 0x180E, 0x2060, 0x2061, 0x2062,
			0x2063, 0x2064]:
		assert_str(Handshake.sanitize_name("Ada" + String.chr(code) + "Bob")) \
				.override_failure_message("U+%04X kept" % code).is_equal("Ada Bob")
	assert_str(Handshake.sanitize_name(String.chr(0x202E) + String.chr(0x2028))).is_equal("Player")
	assert_str(Handshake.sanitize_name("Zoë 日本")).is_equal("Zoë 日本")

func test_hello_round_trip() -> void:
	var data := Handshake.encode_hello(1, "Zoë")
	assert_str(Handshake.validate_hello(data, 1, 0, 8)).is_empty()
	assert_str(Handshake.hello_name(data)).is_equal("Zoë")

func test_hello_version_is_the_first_four_bytes() -> void:
	var data := Handshake.encode_hello(7, "Ada")
	assert_int(data.decode_u32(0)).is_equal(7)
	assert_str(Handshake.validate_hello(data, 1, 0, 8)).is_equal("Version mismatch: this game is v7, the server is v1.")

func test_hello_version_is_read_even_when_the_rest_is_unreadable() -> void:
	var data := Handshake.encode_hello(2, "")
	data.append(0xff)
	assert_str(Handshake.validate_hello(data, 1, 0, 8)).is_equal("Version mismatch: this game is v2, the server is v1.")

## A later version may send a larger hello; the version is still read and named.
func test_large_hello_from_a_newer_version_is_refused_for_its_version() -> void:
	var data := Handshake.encode_hello(2, "")
	data.resize(4 + 2000)
	data.fill(0x61)
	data.encode_u32(0, 2)
	assert_str(Handshake.validate_hello(data, 1, 0, 8)).is_equal("Version mismatch: this game is v2, the server is v1.")

func test_hello_full_server() -> void:
	assert_str(Handshake.validate_hello(Handshake.encode_hello(1, "Ada"), 1, 8, 8)).is_equal("The server is full.")

func test_malformed_hello_is_invalid() -> void:
	var bad_utf8 := Handshake.encode_hello(1, "Ada")
	bad_utf8.append_array(PackedByteArray([0xc0, 0x80, 0xed, 0xa0, 0x80, 0xff]))
	var huge := Handshake.encode_hello(1, "")
	huge.resize(Handshake.MAX_HELLO_BYTES + 1)
	for data: PackedByteArray in [PackedByteArray(), PackedByteArray([1, 0, 0]), bad_utf8, huge]:
		assert_str(Handshake.validate_hello(data, 1, 0, 8)).is_equal(Handshake.REASON_INVALID)

func test_longest_name_fits_in_a_hello() -> void:
	var data := Handshake.encode_hello(1, "😀".repeat(Handshake.MAX_RAW_NAME_LENGTH * 2))
	assert_int(data.size()).is_less_equal(Handshake.MAX_HELLO_BYTES)
	assert_str(Handshake.validate_hello(data, 1, 0, 8)).is_empty()
	assert_int(Handshake.hello_name(data).length()).is_equal(Handshake.MAX_RAW_NAME_LENGTH)

func test_utf8_check() -> void:
	assert_bool(Handshake.is_valid_utf8("Ada Zoë 😀 日本".to_utf8_buffer())).is_true()
	assert_bool(Handshake.is_valid_utf8(PackedByteArray())).is_true()
	for bad: Array in [[0xff], [0xc3], [0xc0, 0x80], [0xe0, 0x80, 0x80], [0xed, 0xa0, 0x80], [0xf4, 0x90, 0x80, 0x80], [0x80]]:
		assert_bool(Handshake.is_valid_utf8(PackedByteArray(bad))).is_false()

func test_reason_round_trip() -> void:
	assert_str(Handshake.decode_reason(Handshake.encode_reason("The server is full."))).is_equal("The server is full.")
	assert_str(Handshake.decode_reason(PackedByteArray([0xff]))).is_empty()


func test_decoded_reason_is_capped_and_has_no_control_characters() -> void:
	var long := "x".repeat(1000)
	assert_int(Handshake.decode_reason(Handshake.encode_reason(long)).length()).is_equal(Handshake.MAX_REASON_LENGTH)
	var messy := "Go\naway\tnow\u0007\u0085!"
	assert_str(Handshake.decode_reason(Handshake.encode_reason(messy))).is_equal("Go away now  !")
	assert_str(Handshake.decode_reason(Handshake.encode_reason("\n\nFull.\n"))).is_equal("Full.")
