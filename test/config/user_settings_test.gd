extends GdUnitTestSuite

const DIR := "user://test_settings"


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)


func after_test() -> void:
	_remove(DIR)


static func _remove(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file: String in dir.get_files():
		dir.remove(file)
	for sub: String in dir.get_directories():
		_remove(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _path(file_name: String) -> String:
	return DIR.path_join(file_name)


func _write(file_name: String, text: String) -> String:
	var path := _path(file_name)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	return path


func _assert_defaults(settings: UserSettings) -> void:
	assert_str(settings.player_name).is_equal("")
	assert_array(settings.recent_addresses).is_empty()


func test_missing_file_gives_defaults() -> void:
	var log := TestErrorLog.start()
	var settings := UserSettings.load_from(_path("missing.cfg"))
	log.stop()
	_assert_defaults(settings)
	assert_str(settings.path).is_equal(_path("missing.cfg"))
	assert_array(log.errors()).is_empty()
	assert_array(log.warnings()).is_empty()


func test_round_trip() -> void:
	var settings := UserSettings.new()
	settings.path = _path("round.cfg")
	settings.player_name = "Ada Lovelace"
	settings.recent_addresses.assign(["10.0.0.5", "[::1]:4000", "example.org:31999"])
	assert_int(settings.save()).is_equal(OK)

	var loaded := UserSettings.load_from(_path("round.cfg"))
	assert_str(loaded.player_name).is_equal("Ada Lovelace")
	assert_array(loaded.recent_addresses).is_equal(["10.0.0.5", "[::1]:4000", "example.org:31999"])
	assert_str(loaded.path).is_equal(_path("round.cfg"))


func test_corrupt_file_gives_defaults() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6
	var bytes := PackedByteArray()
	for i: int in 2000:
		bytes.append(rng.randi() % 256)
	var path := _path("corrupt.cfg")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	var garbage := _write("garbage.cfg", "[settings\nplayer_name = = \"x\"\nrecent_addresses = Object(Node, \"name\": \"x\")\n}{")

	var log := TestErrorLog.start()
	var from_bytes := UserSettings.load_from(path)
	var from_garbage := UserSettings.load_from(garbage)
	log.stop()
	_assert_defaults(from_bytes)
	_assert_defaults(from_garbage)
	assert_array(log.errors()).is_empty()


func test_wrong_types_fall_back_per_field() -> void:
	var path := _write("types.cfg", "[settings]\nplayer_name = 12\nrecent_addresses = 7\n")
	var settings := UserSettings.load_from(path)
	assert_str(settings.player_name).is_equal("")
	assert_array(settings.recent_addresses).is_empty()

	path = _write("types2.cfg", "[settings]\nplayer_name = \"Bob\"\nrecent_addresses = [\"10.0.0.7\", 3, null]\n")
	settings = UserSettings.load_from(path)
	assert_str(settings.player_name).is_equal("Bob")
	assert_array(settings.recent_addresses).is_equal(["10.0.0.7"])


func test_name_and_addresses_are_cleaned() -> void:
	var raw_name := "[b]Ada[/b]\nthe\ngreat"
	var addresses := JSON.stringify(["10.0.0.5", "", "host:99999", "a\nb"])
	var path := _write("dirty.cfg", "[settings]\nplayer_name = %s\nrecent_addresses = %s\n" % [JSON.stringify(raw_name), addresses])
	var settings := UserSettings.load_from(path)
	assert_str(settings.player_name).is_equal(Handshake.sanitize_name(raw_name))
	assert_str(settings.player_name).is_equal("bAda/b the great")
	assert_array(settings.recent_addresses).is_equal(["10.0.0.5"])

	var nine: Array[String] = []
	for i: int in 9:
		nine.append("10.0.0.%d" % (i + 1))
	path = _write("nine.cfg", "[settings]\nrecent_addresses = %s\n" % JSON.stringify(nine))
	settings = UserSettings.load_from(path)
	assert_array(settings.recent_addresses).is_equal(nine.slice(0, UserSettings.MAX_RECENT))


func test_remember_address_orders_and_caps() -> void:
	var settings := UserSettings.new()
	for i: int in 6:
		settings.remember_address("10.0.0.%d" % (i + 1))
	assert_array(settings.recent_addresses).is_equal(["10.0.0.6", "10.0.0.5", "10.0.0.4", "10.0.0.3", "10.0.0.2"])
	settings.remember_address("10.0.0.3")
	assert_array(settings.recent_addresses).is_equal(["10.0.0.3", "10.0.0.6", "10.0.0.5", "10.0.0.4", "10.0.0.2"])
	settings.remember_address("  10.0.0.4  ")
	assert_array(settings.recent_addresses).is_equal(["10.0.0.4", "10.0.0.3", "10.0.0.6", "10.0.0.5", "10.0.0.2"])
	settings.remember_address("host:99999")
	settings.remember_address("")
	assert_array(settings.recent_addresses).is_equal(["10.0.0.4", "10.0.0.3", "10.0.0.6", "10.0.0.5", "10.0.0.2"])


func test_blank_path_never_writes() -> void:
	var real_existed := FileAccess.file_exists(UserSettings.PATH)
	var real_modified := FileAccess.get_modified_time(UserSettings.PATH) if real_existed else 0
	var settings := UserSettings.new()
	assert_str(settings.path).is_equal("")
	settings.player_name = "Ada"
	assert_int(settings.save()).is_equal(OK)
	assert_bool(FileAccess.file_exists(UserSettings.PATH)).is_equal(real_existed)
	if real_existed:
		assert_int(FileAccess.get_modified_time(UserSettings.PATH)).is_equal(real_modified)
	assert_array(DirAccess.get_files_at(DIR)).is_empty()


func test_unwritable_path_warns_once() -> void:
	_write("file_not_dir", "x")
	var settings := UserSettings.new()
	settings.path = _path("file_not_dir/x.cfg")
	var log := TestErrorLog.start()
	var err := settings.save()
	log.stop()
	assert_int(err).is_not_equal(OK)
	assert_int(log.warnings().size()).is_equal(1)
	assert_array(log.errors()).is_empty()


## Where the temporary file should go is taken, so the write fails before the good file is touched.
func test_failed_write_keeps_the_old_file() -> void:
	var settings := UserSettings.new()
	settings.path = _path("keep.cfg")
	settings.player_name = "Ada"
	assert_int(settings.save()).is_equal(OK)
	assert_bool(FileAccess.file_exists(settings.path + ".tmp")).is_false()
	DirAccess.make_dir_absolute(settings.path + ".tmp")
	settings.player_name = "Bob"
	var log := TestErrorLog.start()
	var err := settings.save()
	log.stop()
	assert_int(err).is_not_equal(OK)
	assert_int(log.warnings().size()).is_equal(1)
	assert_array(log.errors()).is_empty()
	assert_str(UserSettings.load_from(settings.path).player_name).is_equal("Ada")
	DirAccess.remove_absolute(settings.path + ".tmp")


## The target is a directory holding a file, so the rename fails after the write.
func test_failed_rename_leaves_no_temporary_file() -> void:
	var target := _path("taken")
	DirAccess.make_dir_absolute(target)
	_write("taken/inside", "x")
	var settings := UserSettings.new()
	settings.path = target
	var log := TestErrorLog.start()
	var err := settings.save()
	log.stop()
	assert_int(err).is_not_equal(OK)
	assert_int(log.warnings().size()).is_equal(1)
	assert_array(log.errors()).is_empty()
	assert_bool(FileAccess.file_exists(target + ".tmp")).is_false()
	assert_bool(DirAccess.dir_exists_absolute(target)).is_true()


func test_saved_name_is_cleaned() -> void:
	var settings := UserSettings.new()
	settings.path = _path("name.cfg")
	for pair: Array in [["[b]Ada[/b]\nthe great", "bAda/b the great"], ["   ", ""], ["", ""], ["[]", Handshake.DEFAULT_NAME]]:
		settings.player_name = pair[0]
		assert_int(settings.save()).is_equal(OK)
		var text := FileAccess.get_file_as_string(settings.path)
		assert_str(text).contains("player_name = " + JSON.stringify(pair[1]))
		assert_str(UserSettings.load_from(settings.path).player_name).is_equal(pair[1])


## A save with nothing changed since the last save, or since the file was read, writes nothing: the
## comment added by hand stays until a value changes.
func test_save_writes_only_when_a_value_changed() -> void:
	var settings := UserSettings.new()
	settings.path = _path("same.cfg")
	settings.player_name = "Ada"
	assert_int(settings.save()).is_equal(OK)
	var marked := "; by hand\n" + FileAccess.get_file_as_string(settings.path)
	_write("same.cfg", marked)
	assert_int(settings.save()).is_equal(OK)
	assert_str(FileAccess.get_file_as_string(settings.path)).is_equal(marked)

	var loaded := UserSettings.load_from(settings.path)
	assert_int(loaded.save()).is_equal(OK)
	assert_str(FileAccess.get_file_as_string(settings.path)).is_equal(marked)

	loaded.player_name = "Bob"
	assert_int(loaded.save()).is_equal(OK)
	assert_str(FileAccess.get_file_as_string(settings.path)).not_contains("by hand")
	assert_str(UserSettings.load_from(settings.path).player_name).is_equal("Bob")


## A missing file is written even with every value at its default.
func test_save_writes_a_missing_file() -> void:
	var settings := UserSettings.load_from(_path("new.cfg"))
	assert_int(settings.save()).is_equal(OK)
	assert_bool(FileAccess.file_exists(_path("new.cfg"))).is_true()
	DirAccess.remove_absolute(_path("new.cfg"))
	assert_int(settings.save()).is_equal(OK)
	assert_bool(FileAccess.file_exists(_path("new.cfg"))).is_true()
