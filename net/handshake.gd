class_name Handshake
extends RefCounted

const REASON_VERSION := "Version mismatch: this game is v%d, the server is v%d."
const REASON_FULL := "The server is full."
const REASON_INVALID := "The server could not read this game's handshake."
const MAX_NAME_LENGTH := 24
## Names are cut to this many characters before they are sent and before sanitize_name, which is
## quadratic in the input length.
const MAX_RAW_NAME_LENGTH := MAX_NAME_LENGTH * 4
## A protocol version and a name of MAX_RAW_NAME_LENGTH characters of up to 4 UTF-8 bytes each.
const MAX_HELLO_BYTES := 4 + MAX_RAW_NAME_LENGTH * 4
const MAX_REASON_BYTES := 1024
## A decoded reason is cut to this many characters: it is shown on a sign in the menu room.
const MAX_REASON_LENGTH := 160
const DEFAULT_NAME := "Player"


## Returns an empty string when the client is accepted, else the refusal reason.
static func validate(client_version: int, server_version: int, player_count: int, max_players: int) -> String:
	if client_version != server_version:
		return REASON_VERSION % [client_version, server_version]
	if player_count >= max_players:
		return REASON_FULL
	return ""


## The client's authentication message: protocol version as 4 little-endian bytes, then the name in
## UTF-8. The version comes first so any future build can still read it and say why it is refused.
static func encode_hello(protocol_version: int, player_name: String) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(4)
	data.encode_u32(0, protocol_version)
	data.append_array(player_name.left(MAX_RAW_NAME_LENGTH).to_utf8_buffer())
	return data


## Like validate(), for an encoded hello from an untrusted peer; REASON_INVALID if it is malformed.
## The version is read before the size limit, which a later version's hello may exceed.
static func validate_hello(data: PackedByteArray, server_version: int, player_count: int, max_players: int) -> String:
	if data.size() < 4:
		return REASON_INVALID
	var version := data.decode_u32(0)
	if version != server_version:
		return validate(version, server_version, player_count, max_players)
	if data.size() > MAX_HELLO_BYTES:
		return REASON_INVALID
	var reason := validate(version, server_version, player_count, max_players)
	if reason.is_empty() and not is_valid_utf8(data.slice(4)):
		return REASON_INVALID
	return reason


## The name in a hello that validate_hello() accepted.
static func hello_name(data: PackedByteArray) -> String:
	return data.slice(4).get_string_from_utf8().left(MAX_RAW_NAME_LENGTH)


static func encode_reason(reason: String) -> PackedByteArray:
	return reason.to_utf8_buffer()


## Empty if the bytes are not a reason. Control characters become spaces.
static func decode_reason(data: PackedByteArray) -> String:
	if data.size() > MAX_REASON_BYTES or not is_valid_utf8(data):
		return ""
	return without_controls(data.get_string_from_utf8()).left(MAX_REASON_LENGTH).strip_edges()


## `text` with C0 and C1 control characters replaced by spaces.
static func without_controls(text: String) -> String:
	var cleaned := ""
	for i: int in text.length():
		var c := text.unicode_at(i)
		cleaned += " " if c < 0x20 or (c >= 0x7F and c <= 0x9F) else String.chr(c)
	return cleaned


## Checked before decoding untrusted bytes, because Godot logs an error for every malformed sequence.
## Rejects what Godot rejects: overlong forms, surrogates and code points above U+10FFFF.
static func is_valid_utf8(data: PackedByteArray) -> bool:
	var i := 0
	var size := data.size()
	while i < size:
		var b := data[i]
		var extra := 0
		var low := 0x80
		var high := 0xBF
		if b < 0x80:
			i += 1
			continue
		elif b >= 0xC2 and b <= 0xDF:
			extra = 1
		elif b >= 0xE0 and b <= 0xEF:
			extra = 2
			if b == 0xE0:
				low = 0xA0
			elif b == 0xED:
				high = 0x9F
		elif b >= 0xF0 and b <= 0xF4:
			extra = 3
			if b == 0xF0:
				low = 0x90
			elif b == 0xF4:
				high = 0x8F
		else:
			return false
		if i + extra >= size:
			return false
		for k: int in extra:
			var c := data[i + 1 + k]
			if c < (low if k == 0 else 0x80) or c > (high if k == 0 else 0xBF):
				return false
		i += extra + 1
	return true


## Brackets are stripped so names cannot inject BBCode into rich text labels. Control characters,
## and the invisible formatting ones that could make one name look like two lines or reorder the text
## around it, become spaces.
static func sanitize_name(raw: String, max_length: int = MAX_NAME_LENGTH) -> String:
	var cleaned := ""
	for i: int in raw.length():
		var c := raw.unicode_at(i)
		if c == 0x5B or c == 0x5D:
			continue
		if c < 0x20 or (c >= 0x7F and c <= 0x9F) or _is_invisible_format(c):
			cleaned += " "
		else:
			cleaned += String.chr(c)
	while cleaned.contains("  "):
		cleaned = cleaned.replace("  ", " ")
	cleaned = cleaned.strip_edges().left(max_length).strip_edges()
	return cleaned if not cleaned.is_empty() else DEFAULT_NAME


## Zero-width characters and marks, line and paragraph separators, bidi embeddings, overrides and
## isolates, the soft hyphen, the Arabic letter mark, the Mongolian vowel separator, the word joiner
## and invisible operators, and the byte order mark.
static func _is_invisible_format(c: int) -> bool:
	return ((c >= 0x200B and c <= 0x200F) or c == 0x2028 or c == 0x2029 or (c >= 0x202A and c <= 0x202E)
			or (c >= 0x2060 and c <= 0x2064) or (c >= 0x2066 and c <= 0x2069) or c == 0xFEFF or c == 0x00AD
			or c == 0x061C or c == 0x180E)
