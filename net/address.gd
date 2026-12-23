class_name Address
extends RefCounted

## A server address typed by a person or read from outside the session: `host`, `host:port`, bare
## IPv6, `[ipv6]` or `[ipv6]:port`.

const MAX_LENGTH := 255
const MAX_PORT_DIGITS := 5
## Besides ASCII letters and digits: dots, IPv6 colons, the `%` of an IPv6 zone, `_` and `-`.
const HOST_PUNCTUATION := ".:%_-"

var host: String = ""
## 0 means none was given.
var port: int = 0


## Null when the text is not a usable address.
static func parse(text: String) -> Address:
	var trimmed := text.strip_edges()
	if trimmed.is_empty() or trimmed.length() > MAX_LENGTH:
		return null
	var host_text := trimmed
	var port_text := ""
	var has_port := false
	if trimmed.begins_with("["):
		var close := trimmed.find("]")
		if close < 0:
			return null
		host_text = trimmed.substr(1, close - 1)
		var rest := trimmed.substr(close + 1)
		if not rest.is_empty():
			if not rest.begins_with(":"):
				return null
			has_port = true
			port_text = rest.substr(1)
	elif trimmed.count(":") == 1:
		# Only a single colon separates a port, so bare IPv6 addresses pass through whole.
		var colon := trimmed.find(":")
		host_text = trimmed.substr(0, colon)
		has_port = true
		port_text = trimmed.substr(colon + 1)
	if not _is_host(host_text):
		return null
	var address := Address.new()
	address.host = host_text
	if has_port:
		address.port = _port(port_text)
		if address.port == 0:
			return null
	return address


## 1 to 65535 from 1 to 5 ASCII digits with no leading zero, else 0.
static func _port(text: String) -> int:
	if text.is_empty() or text.length() > MAX_PORT_DIGITS or text.begins_with("0"):
		return 0
	for i: int in text.length():
		if not _is_ascii_digit(text.unicode_at(i)):
			return 0
	var value := text.to_int()
	return value if value <= 65535 else 0


## Needs a letter, or a digit and something besides digits: a bare number is a port typed alone.
## Only ASCII letters, digits and HOST_PUNCTUATION pass, so no control or invisible character can.
static func _is_host(text: String) -> bool:
	var letters := 0
	var digits := 0
	for i: int in text.length():
		var code := text.unicode_at(i)
		if (code >= 0x41 and code <= 0x5A) or (code >= 0x61 and code <= 0x7A):
			letters += 1
		elif _is_ascii_digit(code):
			digits += 1
		elif not HOST_PUNCTUATION.contains(text[i]):
			return false
	return letters > 0 or (digits > 0 and digits < text.length())


static func _is_ascii_digit(code: int) -> bool:
	return code >= 0x30 and code <= 0x39
