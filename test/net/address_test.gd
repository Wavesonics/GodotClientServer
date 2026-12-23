extends GdUnitTestSuite

func _a(text: String) -> Array:
	var address := Address.parse(text)
	return [address.host, address.port] if address != null else []

func test_hosts_and_ports() -> void:
	assert_array(_a("10.0.0.5")).is_equal(["10.0.0.5", 0])
	assert_array(_a(" 10.0.0.5:4000 ")).is_equal(["10.0.0.5", 4000])
	assert_array(_a("my-pc.local:31000")).is_equal(["my-pc.local", 31000])

func test_ipv6() -> void:
	assert_array(_a("fe80::1")).is_equal(["fe80::1", 0])
	assert_array(_a("[fe80::1]")).is_equal(["fe80::1", 0])
	assert_array(_a("[fe80::1]:4000")).is_equal(["fe80::1", 4000])

func test_unusable() -> void:
	var log := TestErrorLog.start()
	var unusable: Array[String] = ["", "   ", ":4000", "host:0", "host:65536", "host:abc", "[fe80::1", "a\nb",
			"x".repeat(256), "host:", "host:" + "9".repeat(20), "host:+80", "host:080", "host:-1", "host:８０",
			"a\u0085b", "a\u200Bb", "a\u200Eb", "a\u202Eb", "a\u2066b", "a]:80", "[x[y]", "a b", "[a b]:80",
			"[fe80::1]x", "[]:80", "a/b", "a@b:80"]
	for text: String in unusable:
		assert_object(Address.parse(text)).override_failure_message("parsed: %s" % text.c_escape()).is_null()
	log.stop()
	assert_array(Array(log.errors())).is_empty()
	assert_array(Array(log.warnings())).is_empty()


func test_zone_and_punctuation() -> void:
	assert_array(_a("fe80::1%eth0")).is_equal(["fe80::1%eth0", 0])
	assert_array(_a("[fe80::1%eth0]")).is_equal(["fe80::1%eth0", 0])
	assert_array(_a("[fe80::1%eth0]:4000")).is_equal(["fe80::1%eth0", 4000])
	assert_array(_a("my_pc-2.lan:65535")).is_equal(["my_pc-2.lan", 65535])


func test_host_needs_a_letter_or_digit() -> void:
	for text: String in ["...", "-", ":::", "[:::]", "[...]:80", "_.-:80", "%"]:
		assert_object(Address.parse(text)).override_failure_message("parsed: %s" % text).is_null()
	assert_array(_a("::1")).is_equal(["::1", 0])
	assert_array(_a("a.")).is_equal(["a.", 0])


## Someone who typed only a port.
func test_bare_number_is_not_a_host() -> void:
	for text: String in ["4000", " 4000 ", "4000:31000", "[4000]", "0"]:
		assert_object(Address.parse(text)).override_failure_message("parsed: %s" % text).is_null()
	assert_array(_a("10.0.0.5")).is_equal(["10.0.0.5", 0])
	assert_array(_a("4000a")).is_equal(["4000a", 0])
	assert_array(_a("localhost")).is_equal(["localhost", 0])
	assert_array(_a("3com.local")).is_equal(["3com.local", 0])
