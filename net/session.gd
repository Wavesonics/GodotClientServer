class_name GameSession
extends Node

signal session_started
signal session_ended(reason: String)
signal player_joined(info: PlayerInfo)
signal player_left(peer_id: int)
signal level_changed(level_id: StringName)
## When a switch_to_join() starts or stops waiting for the server to admit the player.
signal connecting_changed(connecting: bool)
## At the end of the frame a session ended in for any reason other than a switch, or a switch or
## join failed outside a session, when returns_to_menu is set. last_end_reason says why.
signal menu_requested

const PLAYER_INFO_SCENE := preload("res://net/player_info.tscn")
## ENet reports a host that left, a server that stopped and a lost connection alike.
const REASON_CONNECTION_ENDED := "The connection to the server ended."
const REASON_CONNECT_FAILED := "Could not connect."
## Seconds a connecting peer has to finish the handshake before it is dropped.
const AUTH_TIMEOUT := 5.0
## Extra ENet slots above max_players, so a peer over the limit still connects and hears why it was refused.
const REFUSAL_SLOTS := 4
## Requests each peer may make per second, and in one burst.
const REQUEST_RATE := 20.0
const REQUEST_BURST := 20
## The server's peer id.
const SERVER := 1
## A requested level id longer than this is ignored.
const MAX_LEVEL_ID_LENGTH := 64

var config: GameConfig = GameConfig.load_default()
var player_hosted: bool = false
## The name given at launch (--player), blank when none was: see chosen_name().
var local_player_name: String = ""
var level_registry: LevelRegistry = LevelRegistry.load_from(config.level_registry)
## Level host() loads; blank or unknown means the registry default.
var start_level: StringName = &""
## Server only: caps each peer's requests.
var requests: RateLimiter = RateLimiter.new(REQUEST_RATE, REQUEST_BURST)
## Whether menu_requested follows a session's end. Off for a dedicated server, which has no menu.
var returns_to_menu: bool = true
## Why the last session ended, or a switch failed: blank after a deliberate leave.
var last_end_reason: String = ""
## In memory unless boot loads the saved ones.
var settings: UserSettings = UserSettings.new()
## Whether a game this session hosts is announced on the LAN. Test sessions turn it off so a test
## run never touches the network's port.
var advertise_lan: bool = true
## The UDP port a hosted game is announced on, and the menu listens on.
var lan_port: int = ServerAdvertiser.DEFAULT_PORT
## The name announced for a hosted game; blank means "<host player name>'s game", or the game's name
## on a dedicated server.
var server_name: String = ""
## The port the last host() or switch_to_host() listens on.
var host_port: int = 0
## Whether a game this session hosts is listed on the public server list.
var list_publicly: bool = false

var _active: bool = false
## Bumped on every host, join and leave so timers from an earlier session do nothing.
var _generation: int = 0
var _join_order: Array[int] = []
## The generation a leave() during a physics frame was queued in; one is waiting while it
## equals _generation.
var _queued_leave_generation: int = -1
## The name the last join sends in its hello.
var _hello_name: String = ""
var _link: PeerLink = PeerLink.new(self)
var _switch: SessionSwitch = SessionSwitch.new(self)
var _handshake: SessionHandshake = SessionHandshake.new(self)

@onready var _roster: Node = $Roster
@onready var _roster_spawner: MultiplayerSpawner = $Roster/RosterSpawner
@onready var _levels: LevelLoader = $LevelRoot
@onready var _bodies: BodySpawner = $Bodies
@onready var _lan_advert: LanAdvert = $LanAdvert
@onready var _public_listing: PublicListing = $PublicListing


func _ready() -> void:
	_handshake.watch(multiplayer as SceneMultiplayer)
	_switch.watch_connection(multiplayer)
	_roster_spawner.spawned.connect(_on_roster_spawned)
	_roster_spawner.despawned.connect(_on_roster_despawned)
	_levels.attach(self)
	_levels.spawner().spawned.connect(_on_level_spawned)
	_levels.spawner().despawned.connect(_on_level_despawned)
	_bodies.attach(self)
	player_left.connect(_on_player_left_forget_requests)
	session_started.connect(_on_session_started_clear_reason)
	session_started.connect(_lan_advert.start)
	session_ended.connect(_lan_advert.stop.unbind(1))
	player_joined.connect(_lan_advert.refresh.unbind(1))
	player_left.connect(_lan_advert.refresh.unbind(1))
	session_started.connect(_public_listing.start)
	session_ended.connect(_public_listing.stop.unbind(1))
	player_joined.connect(_public_listing.refresh.unbind(1))
	player_left.connect(_public_listing.refresh.unbind(1))


## The nearest GameSession above `node`, or null outside one. Nodes find their session this way, not
## through the Session autoload, so in-process tests with several sessions work.
static func of(node: Node) -> GameSession:
	var at := node.get_parent() if node != null else null
	while at != null and not at is GameSession:
		at = at.get_parent()
	return at as GameSession


func host(port: int, dedicated: bool) -> Error:
	if _active:
		return ERR_ALREADY_IN_USE
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, config.max_players + REFUSAL_SLOTS)
	if err != OK:
		return err
	host_port = port
	return _host_with(peer, dedicated)


## The name the local player hosts and joins under: the launch name when one was given, which keeps
## two instances on one machine apart although they share the settings, else the saved one. Blank
## when neither is set; the handshake makes that "Player".
func chosen_name() -> String:
	if not local_player_name.strip_edges().is_empty():
		return local_player_name
	return settings.player_name


## Loads start_level, or the registry default when that fails.
func _host_with(peer: ENetMultiplayerPeer, dedicated: bool) -> Error:
	_generation += 1
	_active = true
	player_hosted = not dedicated
	multiplayer.multiplayer_peer = peer
	if not _load_level(start_level):
		if not start_level.is_empty():
			push_warning("Could not load level '%s', loading the default." % start_level)
		if not _load_level(level_registry.default_id()):
			push_error("Could not load the default level.")
			_active = false
			player_hosted = false
			peer.close()
			multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
			return ERR_CANT_CREATE
	if player_hosted:
		_add_player(1, chosen_name())
	session_started.emit()
	return OK


func join(address: String, port: int, player_name: String) -> Error:
	if _active:
		return ERR_ALREADY_IN_USE
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	return _join_with(peer, player_name)


func _join_with(peer: ENetMultiplayerPeer, player_name: String) -> Error:
	PeerLink.set_connect_timeout(peer)
	_hello_name = player_name
	multiplayer.multiplayer_peer = peer
	_begin_client()
	return OK


func _begin_client() -> void:
	_generation += 1
	_active = true
	player_hosted = false


## Leaves nothing behind that a SceneMultiplayer or an open socket could hang on to.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_switch.release()
		_handshake.unwatch_all()


func _process(_delta: float) -> void:
	_switch.poll_lookup()
	if get_tree().multiplayer_poll:
		_switch.poll()


## Ends the current session at the end of the frame, without returning to the menu, and hosts on
## `port`, taken at once. When hosting fails the menu is asked for with the reason (see SessionSwitch).
func switch_to_host(port: int) -> Error:
	return _switch.host(port)


## Connects while the current session goes on, and switches once the server admits the player. A
## join that fails or is refused only sets last_end_reason.
func switch_to_join(address: String, port: int, player_name: String) -> Error:
	return _switch.join(address, port, player_name)


func is_connecting() -> bool:
	return _switch.is_connecting()


## The address a pending join is connecting to, or "".
func connecting_address() -> String:
	return _switch.connecting_address()


## What a pending join is doing, for the menu to show, or "".
func connecting_text() -> String:
	if _switch.is_looking_up():
		return "Looking up %s" % connecting_address()
	if is_connecting():
		return "Connecting to %s" % connecting_address()
	return ""


## During a physics frame (a trigger's body_entered, say) the level cannot leave the tree yet, so the
## session stays active until the frame's callbacks are over and ends then; further calls before then
## are ignored, and the first reason is kept. A level change queued in the same frame is dropped at
## once. Call host() or join() only after session_ended has fired; the switches wait for it themselves.
func leave(reason: String = "") -> void:
	if Engine.is_in_physics_frame():
		_levels.discard_queued()
		if _queued_leave_generation != _generation:
			_queued_leave_generation = _generation
			_leave_queued.call_deferred(reason, _generation)
		return
	_end(reason)


func _end(reason: String) -> void:
	_queued_leave_generation = -1
	_switch.on_session_ending()
	var was_active := _active
	if _active:
		last_end_reason = reason
		_active = false
		_generation += 1
		player_hosted = false
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		_join_order.clear()
		_handshake.admitted.clear()
		_link.clear()
		# Freed at once so a host() in the same frame can reuse the peer id names.
		for child: Node in _roster.get_children():
			if child is PlayerInfo:
				child.free()
	_bodies.free_all()
	_levels.discard_queued()
	_levels.free_level()
	session_ended.emit(reason)
	_switch.on_session_ended(was_active)


## Does nothing if the session already ended or started again since the leave() that queued it.
func _leave_queued(reason: String, generation: int) -> void:
	if generation == _generation and _queued_leave_generation == generation:
		_end(reason)


func is_active() -> bool:
	return _active


func is_server() -> bool:
	return _active and multiplayer.is_server()


## A server with no player of its own.
func is_dedicated() -> bool:
	return is_server() and not player_hosted


func get_players() -> Array[PlayerInfo]:
	var players: Array[PlayerInfo] = []
	for child: Node in _roster.get_children():
		if child is PlayerInfo and not child.is_queued_for_deletion():
			players.append(child)
	return players


func get_player(peer_id: int) -> PlayerInfo:
	for info: PlayerInfo in get_players():
		if info.peer_id == peer_id:
			return info
	return null


func host_peer_id() -> int:
	for info: PlayerInfo in get_players():
		if info.is_host:
			return info.peer_id
	return 0


## False, with the current level kept, when the level cannot be built. During a physics frame (a
## portal's body_entered, say) the old level cannot leave the tree yet, so the swap happens once the
## frame's callbacks are over; the last request in a frame wins. False after a leave() in the frame.
func change_level(level_id: StringName) -> bool:
	if not is_server() or _queued_leave_generation == _generation:
		return false
	var level := _levels.build(level_id)
	if level == null:
		return false
	if not Engine.is_in_physics_frame():
		return _swap_level(level, level_id)
	_levels.queue(level, level_id, _swap_level)
	return true


## Asks the server to load `level_id`. The server takes it only from the host, for a selectable level
## of the registry, and only while the level it was asked from is still the current one.
func request_level(level_id: StringName) -> void:
	var level := get_level()
	if not _active or level == null:
		return
	if is_server():
		_on_level_requested(multiplayer.get_unique_id(), level_id, level.serial)
	else:
		_levels.send_request(level_id, level.serial)


func current_level_id() -> StringName:
	return _levels.current_id()


func get_level() -> Level:
	return _levels.get_level()


func get_body(peer_id: int) -> Node:
	return _bodies.get_body(peer_id)


## Peer ids of the players in the order they joined; the server's alone is complete.
func join_order() -> Array[int]:
	return _join_order.duplicate()


## Bumped on every host, join and leave.
func generation() -> int:
	return _generation


func _add_player(peer_id: int, raw_name: String) -> void:
	var info: PlayerInfo = PLAYER_INFO_SCENE.instantiate()
	info.name = str(peer_id)
	info.peer_id = peer_id
	info.player_name = Handshake.sanitize_name(raw_name)
	_roster.add_child(info)
	_join_order.append(peer_id)
	_update_host()
	player_joined.emit(info)


func _update_host() -> void:
	var host_id := HostRole.pick(host_peer_id(), _join_order, player_hosted)
	for info: PlayerInfo in get_players():
		info.is_host = info.peer_id == host_id


## A dedicated server nobody is on goes back to the default level, so the next joiner starts fresh.
func _reset_if_empty() -> void:
	if not is_dedicated() or not get_players().is_empty():
		return
	var default_id := level_registry.default_id()
	if current_level_id() != default_id:
		change_level(default_id)


func _on_peer_connected(id: int) -> void:
	if not is_server() or not _handshake.admitted.has(id):
		return
	var raw_name: String = _handshake.admitted[id]
	_handshake.admitted.erase(id)
	# The level and bodies go out in this poll, and a slow machine cannot answer while it loads them.
	_link.raise_timeout(id)
	_add_player(id, raw_name)


func _on_peer_disconnected(id: int) -> void:
	if not is_server():
		return
	_handshake.admitted.erase(id)
	_link.forget(id)
	var info := get_player(id)
	if info == null:
		return
	_join_order.erase(id)
	info.queue_free()
	_update_host()
	player_left.emit(id)
	_reset_if_empty()


func _on_connected_to_server() -> void:
	_link.raise_timeout(1)


func _on_connection_failed() -> void:
	leave(REASON_CONNECT_FAILED)


func _on_server_disconnected() -> void:
	leave(REASON_CONNECTION_ENDED)


func _on_roster_spawned(node: Node) -> void:
	var info := node as PlayerInfo
	if info == null:
		return
	player_joined.emit(info)
	if info.peer_id == multiplayer.get_unique_id():
		session_started.emit()


func _on_roster_despawned(node: Node) -> void:
	var info := node as PlayerInfo
	if info != null:
		player_left.emit(info.peer_id)


func _load_level(level_id: StringName) -> bool:
	var level := _levels.build(level_id)
	return level != null and _swap_level(level, level_id)


func _swap_level(level: Level, level_id: StringName) -> bool:
	if not _levels.swap(level, level_id):
		return false
	for peer_id: int in multiplayer.get_peers():
		_link.raise_timeout(peer_id)
	for info: PlayerInfo in get_players():
		info.score = 0
	level_changed.emit(level_id)
	return true


func _on_level_spawned(_node: Node) -> void:
	_link.end_loading(1, PeerLink.LEVEL_ARRIVED_GRACE)
	level_changed.emit(_levels.current_id())


## A client's report that it spawned the level of `serial` (see LevelLoader).
func _on_level_loaded(peer_id: int, serial: int) -> void:
	# A report the limiter drops leaves the loading timeouts until the grace ends.
	if get_player(peer_id) == null or not requests.allow(peer_id, Clock.now()):
		return
	var level := get_level()
	# The short grace covers the acks the client sent with the report, as on the client.
	if level != null and serial == level.serial:
		_link.end_loading(peer_id, PeerLink.LEVEL_ARRIVED_GRACE)


## A request_level() from `peer_id`, made while the level of `serial` was loaded.
func _on_level_requested(peer_id: int, level_id: StringName, serial: int) -> void:
	if get_player(peer_id) == null or not requests.allow(peer_id, Clock.now()):
		return
	if peer_id != host_peer_id() or String(level_id).length() > MAX_LEVEL_ID_LENGTH:
		return
	var entry := level_registry.find(level_id)
	var level := get_level()
	if entry == null or not entry.selectable or level == null or level.serial != serial:
		return
	change_level(level_id)


func _on_level_despawned(_node: Node) -> void:
	_link.raise_timeout(1)


func _on_session_started_clear_reason() -> void:
	last_end_reason = ""


func _on_player_left_forget_requests(peer_id: int) -> void:
	requests.forget(peer_id)
