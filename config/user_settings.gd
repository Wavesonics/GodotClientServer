class_name UserSettings
extends RefCounted

## The player's own settings, kept in a small file. The file may be hand-edited or corrupt, so it is
## read with its own small parser rather than ConfigFile, whose parser logs syntax errors and builds
## any Object a value names. The format is a subset of ConfigFile's: one [settings] section of
## `key = value` lines, each value in JSON. Anything unreadable gives that field's default.
##
## save() writes only when the file would change: it remembers the text of the values last saved or
## read, and skips the write while that text is the same and the file is there.

const PATH := "user://settings.cfg"
const MAX_RECENT := 5
const SECTION := "settings"
## A larger file is not read at all.
const MAX_FILE_BYTES := 64 * 1024

var player_name: String = ""
## Most recent first, each one Address.parse accepts.
var recent_addresses: Array[String] = []
## Where save() writes; blank means never written.
var path: String = ""

## What save() last wrote to `_saved_path`, or would have written for the values read from it.
var _saved_text: String = ""
var _saved_path: String = ""


## Always usable settings that save to `from_path`, with what can be read from it.
static func load_from(from_path: String) -> UserSettings:
	var settings := UserSettings.new()
	settings.path = from_path
	var values := _read(from_path)
	var raw_name: Variant = values.get("player_name")
	if raw_name is String:
		settings.player_name = clean_name(raw_name)
	var raw_addresses: Variant = values.get("recent_addresses")
	if raw_addresses is Array:
		for entry: Variant in raw_addresses:
			if entry is String and settings.recent_addresses.size() < MAX_RECENT:
				var text := (entry as String).strip_edges()
				if Address.parse(text) != null and not settings.recent_addresses.has(text):
					settings.recent_addresses.append(text)
	if not values.is_empty():
		settings._saved_text = settings._text()
		settings._saved_path = from_path
	return settings


## OK without writing when `path` is blank. Writes a temporary file beside `path` and renames it over
## `path`, so a failed save leaves the old file as it was. Any failure is one warning and its error.
func save() -> Error:
	if path.is_empty():
		return OK
	var text := _text()
	if text == _saved_text and path == _saved_path and FileAccess.file_exists(path):
		return OK
	var temporary := path + ".tmp"
	var err := _write(temporary, text)
	if err == OK:
		err = DirAccess.rename_absolute(temporary, path)
	if err == OK:
		_saved_text = text
		_saved_path = path
	else:
		if FileAccess.file_exists(temporary):
			DirAccess.remove_absolute(temporary)
		push_warning("Could not save settings to %s: %s" % [path, error_string(err)])
	return err


func _text() -> String:
	var lines: PackedStringArray = ["[%s]" % SECTION, ""]
	lines.append("player_name = " + JSON.stringify(clean_name(player_name)))
	lines.append("recent_addresses = " + JSON.stringify(recent_addresses))
	return "\n".join(lines) + "\n"


static func _write(to_path: String, text: String) -> Error:
	var file := FileAccess.open(to_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var stored := file.store_string(text)
	var err := file.get_error()
	file.close()
	if err == OK and not stored:
		err = ERR_FILE_CANT_WRITE
	return err


## Blank stays blank; anything else is cleaned as a name read from outside.
static func clean_name(raw: String) -> String:
	return "" if raw.strip_edges().is_empty() else Handshake.sanitize_name(raw)


## Puts `text` first among the recent addresses, once, keeping at most MAX_RECENT. An address
## Address.parse rejects is ignored.
func remember_address(text: String) -> void:
	var trimmed := text.strip_edges()
	if Address.parse(trimmed) == null:
		return
	recent_addresses.erase(trimmed)
	recent_addresses.push_front(trimmed)
	if recent_addresses.size() > MAX_RECENT:
		recent_addresses.resize(MAX_RECENT)


## The values of the [settings] section that parse as JSON, by key; empty when the file is missing,
## too large, or not UTF-8.
static func _read(from_path: String) -> Dictionary[String, Variant]:
	var values: Dictionary[String, Variant] = {}
	if from_path.is_empty() or not FileAccess.file_exists(from_path):
		return values
	var file := FileAccess.open(from_path, FileAccess.READ)
	if file == null or file.get_length() > MAX_FILE_BYTES:
		return values
	var bytes := file.get_buffer(file.get_length())
	file.close()
	if not Handshake.is_valid_utf8(bytes) or bytes.has(0):
		return values
	var in_section := false
	var json := JSON.new()
	for raw_line: String in bytes.get_string_from_utf8().split("\n"):
		var line := raw_line.strip_edges()
		if line.is_empty() or line.begins_with(";") or line.begins_with("#"):
			continue
		if line.begins_with("["):
			in_section = line == "[%s]" % SECTION
			continue
		var equals := line.find("=")
		if not in_section or equals < 1:
			continue
		if json.parse(line.substr(equals + 1).strip_edges()) == OK:
			values[line.substr(0, equals).strip_edges()] = json.data
	return values
