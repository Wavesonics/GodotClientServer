extends Node
class_name ServerListener

signal new_server
# Emitted when a server that is already known broadcasts different info
# than it did last time, for example a new player count
signal update_server
signal remove_server

# Larger packets than this are ignored
const MAX_PACKET_BYTES := 4096
# An encoded Dictionary is at least a type and a size, 4 bytes each
const MIN_PACKET_BYTES := 8
# How often to look for servers that have gone quiet
const CLEAN_UP_INTERVAL := 1.0
# Packets read per frame. The rest wait in the socket for the next frame
const MAX_PACKETS_PER_FRAME := 32

var cleanUpTimer := Timer.new()
var socketUDP := PacketPeerUDP.new()
var listenPort := ServerAdvertiser.DEFAULT_PORT
var knownServers = {}

# Number of seconds to wait when a server hasn't been heard from
# before calling remove_server
@export var server_cleanup_threshold: int = 3

# When false, there is one server per IP address, and its key is the IP.
# When true, servers are told apart by the "port" they advertise, and the
# key is "ip:port", so one machine can host several games
@export var unique_by_port: bool = false

# New servers are ignored while this many are already known
@export var max_servers: int = 64

# With unique_by_port, new servers from an IP address are ignored while
# this many from that address are already known
@export var max_servers_per_ip: int = 8

func _init():
	cleanUpTimer.wait_time = CLEAN_UP_INTERVAL
	cleanUpTimer.one_shot = false
	cleanUpTimer.autostart = true
	cleanUpTimer.timeout.connect(clean_up)
	add_child(cleanUpTimer)

func _ready():
	knownServers.clear()

	if socketUDP.bind(listenPort) != OK:
		print("GameServer LAN service: Error listening on port: " + str(listenPort))
	else:
		print("GameServer LAN service: Listening on port: " + str(listenPort))

func _process(delta):
	var packets_read = 0
	while socketUDP.get_available_packet_count() > 0 and packets_read < MAX_PACKETS_PER_FRAME:
		packets_read += 1
		var array_bytes = socketUDP.get_packet()
		var serverIp = socketUDP.get_packet_ip()
		var serverPort = socketUDP.get_packet_port()

		if serverIp != '' and serverPort > 0:
			receive_packet(array_bytes, serverIp)

# Anyone on the network can send to this port, so anything that is not a
# reasonably sized Dictionary is ignored
func receive_packet(array_bytes: PackedByteArray, serverIp: String):
	if array_bytes.size() < MIN_PACKET_BYTES or array_bytes.size() > MAX_PACKET_BYTES:
		return
	# Checked before decoding, because decoding bytes that are not a Variant logs an error
	if (array_bytes.decode_u32(0) & 0xFFFF) != TYPE_DICTIONARY:
		return
	var serverMessage = bytes_to_var(array_bytes)
	if typeof(serverMessage) != TYPE_DICTIONARY:
		return

	var key = server_key(serverMessage, serverIp)
	var now = Time.get_unix_time_from_system()

	# We've discovered a new server! Add it to the list and let people know
	if not knownServers.has(key):
		if knownServers.size() >= max_servers:
			return
		if unique_by_port and servers_from(serverIp) >= max_servers_per_ip:
			return
		var gameInfo = serverMessage
		gameInfo.ip = serverIp
		gameInfo.key = key
		gameInfo.lastSeen = now
		knownServers[key] = gameInfo
		print("New server found: %s" % key)
		emit_signal("new_server", gameInfo)
	else:
		var gameInfo = knownServers[key]
		var changed = false
		# Fields that the listener adds are not part of what was advertised
		for field in gameInfo.keys():
			if field != "ip" and field != "key" and field != "lastSeen" and not serverMessage.has(field):
				gameInfo.erase(field)
				changed = true
		for field in serverMessage:
			if field == "ip" or field == "key" or field == "lastSeen":
				continue
			if not gameInfo.has(field) or typeof(gameInfo[field]) != typeof(serverMessage[field]) or gameInfo[field] != serverMessage[field]:
				gameInfo[field] = serverMessage[field]
				changed = true
		# Update the last seen time
		gameInfo.lastSeen = now
		if changed:
			emit_signal("update_server", gameInfo)

func server_key(serverMessage: Dictionary, serverIp: String) -> String:
	if unique_by_port and serverMessage.has("port"):
		var port = serverMessage["port"]
		if typeof(port) == TYPE_INT and port > 0 and port <= 65535:
			return "%s:%d" % [serverIp, port]
	return serverIp

func servers_from(serverIp: String) -> int:
	var count = 0
	for key in knownServers:
		if knownServers[key].ip == serverIp:
			count += 1
	return count

func clean_up():
	var now = Time.get_unix_time_from_system()
	for key in knownServers.keys():
		var serverInfo = knownServers[key]
		if (now - serverInfo.lastSeen) > server_cleanup_threshold:
			knownServers.erase(key)
			print('Remove old server: %s' % key)
			emit_signal("remove_server", key)

func _exit_tree():
	socketUDP.close()
