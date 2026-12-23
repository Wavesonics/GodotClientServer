class_name LaunchArgs
extends RefCounted

enum Mode { MENU, HOST, JOIN, SERVER }

var mode: Mode = Mode.MENU
var address: String = ""
## 0 means use the config default.
var port: int = 0
var server_name: String = ""
var player_name: String = ""
var is_public: bool = false
var lan: bool = true
var level: StringName = &""
## 0 means use the config default.
var max_players: int = 0


## A build with the `dedicated_server` feature tag passes `dedicated_build` and is always a server.
static func parse(args: PackedStringArray, dedicated_build: bool = false) -> LaunchArgs:
	var result := LaunchArgs.new()
	for arg: String in args:
		var key := arg
		var value := ""
		var eq := arg.find("=")
		if eq >= 0:
			key = arg.substr(0, eq)
			value = arg.substr(eq + 1)
		match key:
			"--server":
				result.mode = Mode.SERVER
			"--host":
				result.mode = Mode.HOST
			"--join":
				var address := Address.parse(value)
				if address != null:
					result.mode = Mode.JOIN
					result.address = address.host
					if address.port > 0:
						result.port = address.port
			"--port":
				var p := _parse_port(value)
				if p > 0:
					result.port = p
			"--name":
				result.server_name = value
			"--player":
				result.player_name = value
			"--public":
				result.is_public = true
			"--nolan":
				result.lan = false
			"--level":
				result.level = StringName(value)
			"--max-players":
				if value.is_valid_int() and value.to_int() > 0:
					result.max_players = value.to_int()
	if dedicated_build:
		result.mode = Mode.SERVER
	return result


static func _parse_port(value: String) -> int:
	if not value.is_valid_int():
		return 0
	var p := value.to_int()
	if p < 1 or p > 65535:
		return 0
	return p
