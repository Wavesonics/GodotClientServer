class_name ServerList
extends RefCounted

## The games the menu lists: those heard on the LAN and those from a public list, one row
## per address, a LAN entry winning over a public one. LAN games come first and public ones only fill
## what is left, so an untrusted list can never push a LAN game off the list.

const MAX_SERVERS := 50

var _lan: Array[ServerInfo] = []
var _public: Array[ServerInfo] = []


func set_lan(servers: Array[ServerInfo]) -> void:
	_lan = servers.duplicate()


func set_public(servers: Array[ServerInfo]) -> void:
	_public = servers.duplicate()


## LAN games, then public ones, each group compatible first and then by name ignoring case, at most
## MAX_SERVERS.
func rows(own_protocol: int) -> Array[ServerInfo]:
	var lan_by_key: Dictionary[String, ServerInfo] = {}
	for info: ServerInfo in _lan:
		lan_by_key[info.key()] = info
	var public_by_key: Dictionary[String, ServerInfo] = {}
	for info: ServerInfo in _public:
		if not lan_by_key.has(info.key()):
			public_by_key[info.key()] = info
	var result := _sorted(lan_by_key.values(), own_protocol, MAX_SERVERS)
	result.append_array(_sorted(public_by_key.values(), own_protocol, MAX_SERVERS - result.size()))
	return result


static func _sorted(infos: Array, own_protocol: int, limit: int) -> Array[ServerInfo]:
	var result: Array[ServerInfo] = []
	result.assign(infos)
	result.sort_custom(func(a: ServerInfo, b: ServerInfo) -> bool: return _before(a, b, own_protocol))
	if result.size() > limit:
		result.resize(limit)
	return result


static func compatible(info: ServerInfo, own_protocol: int) -> bool:
	return info.protocol == own_protocol


static func is_full(info: ServerInfo) -> bool:
	return info.players >= info.max_players


static func _before(a: ServerInfo, b: ServerInfo, own_protocol: int) -> bool:
	var a_ok := compatible(a, own_protocol)
	if a_ok != compatible(b, own_protocol):
		return a_ok
	var a_name := a.name.to_lower()
	var b_name := b.name.to_lower()
	if a_name != b_name:
		return a_name < b_name
	return a.key() < b.key()
