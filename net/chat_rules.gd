class_name ChatRules
extends RefCounted

const MAX_LENGTH := 200
## Client text is cut to this before cleaning, which costs more than linear time. Room enough for
## edge whitespace that the cleaning trims.
const MAX_RAW_LENGTH := MAX_LENGTH * 4


## `text` with control characters made spaces and edge whitespace trimmed, cut to MAX_LENGTH. Blank
## stays blank.
static func clean(text: String) -> String:
	var cleaned := Handshake.without_controls(text.left(MAX_RAW_LENGTH)).strip_edges()
	return cleaned.left(MAX_LENGTH).strip_edges()
