class_name LanBrowser
extends Node

## The games ServerAdvertiser announces on the LAN, heard through a ServerListener that tells games
## apart by ip and port. The listener checks only that a packet is a Dictionary, so every entry goes
## through ServerInfo.parse and the invalid ones are dropped.
##
## Only one process on a machine can bind the port. A browser that cannot warns once, stays empty
## and tries again every RETRY_SECONDS, so it starts listening once the other process lets go. Each
## try binds a socket of its own first and makes the listener only once that bind works, as the
## listener prints a line for every port it fails to take. Another process can still take the port
## between the probe and the listener's bind; the addon then prints one line and the retry goes on.

## At most once a frame, after the games heard changed.
signal changed

## How long a game given to feed() is kept without being fed again. Only fed games expire here:
## games the listener hears are forgotten when it emits remove_server.
const FORGET_SECONDS := 3.0
## Seconds between tries to take the port while another process holds it.
const RETRY_SECONDS := 2.0


class Heard:
	extends RefCounted
	var info: ServerInfo = null
	## The listener's key, or "" for a game given to feed().
	var listener_key: String = ""
	## Clock.now() when it was last fed.
	var fed_at: float = 0.0


var listen_port: int = ServerAdvertiser.DEFAULT_PORT

var _listener: ServerListener = null
## By ServerInfo.key().
var _heard: Dictionary[String, Heard] = {}
var _dirty: bool = false
var _warned: bool = false
## Clock.now() of the next try to take the port while not listening.
var _retry_at: float = 0.0


func _ready() -> void:
	_listen()


func _listen() -> void:
	if not _port_free():
		_wait_for_port()
		return
	_listener = ServerListener.new()
	_listener.name = "ServerListener"
	_listener.listenPort = listen_port
	_listener.unique_by_port = true
	_listener.new_server.connect(_on_heard)
	_listener.update_server.connect(_on_heard)
	_listener.remove_server.connect(_on_removed)
	add_child(_listener)
	if _listener.socketUDP.is_bound():
		_dirty = true
		return
	_listener.free()
	_listener = null
	_wait_for_port()


func _port_free() -> bool:
	var probe := PacketPeerUDP.new()
	var bound := probe.bind(listen_port) == OK
	probe.close()
	return bound


func _wait_for_port() -> void:
	if not _warned:
		_warned = true
		push_warning("Not listening for LAN games: port %d is in use. Trying again every %d seconds." % [
				listen_port, RETRY_SECONDS])
	_retry_at = Clock.now() + RETRY_SECONDS


## Whether it holds the port and hears announcements.
func is_listening() -> bool:
	return _listener != null


func _process(_delta: float) -> void:
	var now := Clock.now()
	if _listener == null and now >= _retry_at:
		_listen()
	var quiet: Array[String] = []
	for key: String in _heard:
		var heard := _heard[key]
		if heard.listener_key.is_empty() and now - heard.fed_at > FORGET_SECONDS:
			quiet.append(key)
	for key: String in quiet:
		_heard.erase(key)
		_dirty = true
	if _dirty:
		_dirty = false
		changed.emit()


## The games heard lately.
func servers() -> Array[ServerInfo]:
	var result: Array[ServerInfo] = []
	for heard: Heard in _heard.values():
		result.append(heard.info)
	return result


## Takes `raw` as if announced from `ip`, for tests.
func feed(raw: Variant, ip: String) -> void:
	_take(ServerInfo.parse(raw, ip), "")


func _on_heard(raw: Variant) -> void:
	if not raw is Dictionary:
		return
	var values := raw as Dictionary
	var ip: Variant = values.get("ip")
	var listener_key: Variant = values.get("key")
	if not ip is String or not listener_key is String:
		return
	var info := ServerInfo.parse(values, ip)
	if info == null:
		_on_removed(listener_key)
	else:
		_take(info, listener_key)


func _on_removed(listener_key: Variant) -> void:
	for key: String in _heard.keys():
		if _heard[key].listener_key == listener_key:
			_heard.erase(key)
			_dirty = true


func _take(info: ServerInfo, listener_key: String) -> void:
	if info == null:
		return
	var key := info.key()
	var heard: Heard = _heard.get(key)
	if heard == null:
		heard = Heard.new()
		_heard[key] = heard
	var same := heard.info != null and heard.info.to_dictionary() == info.to_dictionary()
	heard.info = info
	heard.listener_key = listener_key
	heard.fed_at = Clock.now()
	if not same:
		_dirty = true
