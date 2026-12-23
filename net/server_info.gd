class_name ServerInfo
extends RefCounted

## A game a server announces, on the LAN or on a public list. What it says about itself is
## untrusted: parse() checks it and cleans the name; `ip` is where it was heard from.

const MAX_NAME := 32
const MAX_ADVERTISED_PLAYERS := 64
## Larger floats are not whole numbers GDScript can hold exactly, so they are refused before the cast.
const MAX_WHOLE_FLOAT := 9007199254740992.0

var name: String = ""
var ip: String = ""
var port: int = 0
var protocol: int = 0
var players: int = 0
var max_players: int = 0
var is_public: bool = false


func key() -> String:
	return "%s:%d" % [ip, port]


## The address as Address.parse reads it, IPv6 in brackets.
func address_text() -> String:
	return ("[%s]:%d" if ip.contains(":") else "%s:%d") % [ip, port]


## What a server announces about itself; the address is where it is heard from, so it is left out.
func to_dictionary() -> Dictionary:
	return {"name": name, "port": port, "protocol": protocol, "players": players, "max_players": max_players}


## Null unless `raw` is a Dictionary with every field usable and `ip` a bare host address.
static func parse(raw: Variant, ip: String) -> ServerInfo:
	if not raw is Dictionary:
		return null
	var values := raw as Dictionary
	var raw_name: Variant = values.get("name")
	var port_value: Variant = _whole(values.get("port"))
	var protocol_value: Variant = _whole(values.get("protocol"))
	var players_value: Variant = _whole(values.get("players"))
	var max_value: Variant = _whole(values.get("max_players"))
	if not raw_name is String or port_value == null or protocol_value == null or players_value == null or max_value == null:
		return null
	if port_value < 1 or port_value > 65535 or players_value < 0:
		return null
	if max_value < 1 or max_value > MAX_ADVERTISED_PLAYERS:
		return null
	var address := Address.parse(ip)
	if address == null or address.port != 0 or address.host != ip:
		return null
	var info := ServerInfo.new()
	# sanitize_name is quadratic in its input, so it gets a bounded slice.
	info.name = Handshake.sanitize_name((raw_name as String).left(MAX_NAME * 4), MAX_NAME)
	info.ip = ip
	info.port = port_value
	info.protocol = protocol_value
	info.players = players_value
	info.max_players = max_value
	return info


## Whether the literal IP address `ip` may stand for a game on the public list: not a loopback,
## unspecified (0.0.0.0/8, ::) or broadcast address, in IPv4, IPv6 or IPv4-mapped IPv6 form.
static func may_list_publicly(ip: String) -> bool:
	if not ip.is_valid_ip_address():
		return false
	var v4 := ip
	if ip.contains(":"):
		var groups := _ipv6_groups(ip.to_lower())
		if groups.size() != 8:
			return false
		var zeros := 0
		for i: int in 5:
			if groups[i] == 0:
				zeros += 1
		if zeros == 5 and groups[5] == 0 and groups[6] == 0 and groups[7] <= 1:
			return false
		if zeros < 5 or groups[5] != 0xffff:
			return true
		v4 = "%d.%d.%d.%d" % [groups[6] >> 8, groups[6] & 0xff, groups[7] >> 8, groups[7] & 0xff]
	return _may_list_v4(v4)


## Compares the four numbers, not the text, so it does not hang on how strictly the engine reads a
## dotted address ("255.255.255.0255" is the broadcast address too).
static func _may_list_v4(v4: String) -> bool:
	var octets := v4.split(".")
	if octets.size() != 4:
		return false
	var broadcast := true
	for octet: String in octets:
		broadcast = broadcast and octet.to_int() == 255
	var first := octets[0].to_int()
	return first != 127 and first != 0 and not broadcast


## The eight 16-bit groups of a valid textual IPv6 address, a dotted IPv4 tail counted as two.
static func _ipv6_groups(ip: String) -> PackedInt32Array:
	var groups := PackedInt32Array()
	var halves := ip.split("::")
	var parts: Array[PackedInt32Array] = []
	for half: String in halves:
		var values := PackedInt32Array()
		if not half.is_empty():
			for piece: String in half.split(":"):
				if piece.contains("."):
					var octets := piece.split(".")
					if octets.size() != 4:
						return PackedInt32Array()
					values.append(octets[0].to_int() << 8 | octets[1].to_int())
					values.append(octets[2].to_int() << 8 | octets[3].to_int())
				else:
					values.append(piece.hex_to_int())
		parts.append(values)
	groups.append_array(parts[0])
	if parts.size() == 2:
		for i: int in 8 - parts[0].size() - parts[1].size():
			groups.append(0)
		groups.append_array(parts[1])
	return groups


## The int `value` holds, as an int or a whole finite float (JSON gives floats), else null.
static func _whole(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float:
		var f: float = value
		if is_finite(f) and absf(f) < MAX_WHOLE_FLOAT and f == floorf(f):
			return int(f)
	return null
