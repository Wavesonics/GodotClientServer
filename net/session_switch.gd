class_name SessionSwitch
extends RefCounted

## A session's switches to hosting or joining, and its requests to return to the menu.
##
## A switch to host waits for the end of the frame, because controls call it from physics callbacks
## and signal handlers under a level it frees; it runs after any leave() queued before it, and the
## last switch in a frame wins. Its port is taken at once, so its error is known at once.
##
## A switch to join leaves the current session running while the new connection is made and the
## server admits the player. The connection lives on a SceneMultiplayer of its own, polled here, with
## the session's own handshake handlers. Only on admission does the current session end and the
## session take over that SceneMultiplayer, inside its poll and before any of the server's spawns
## are read. A failed or refused join only sets the reason: the player never left.
##
## A join to a host name first looks the name up on the engine's resolver thread, polled each frame,
## so the frame never waits on DNS; a literal IP address connects at once. The lookup counts as
## connecting, and cancelling a join drops it.

## Seconds a host name lookup may take before the join fails.
const LOOKUP_TIMEOUT := 5.0


## The engine's resolver queue; tests replace it so they never query DNS.
class HostLookup:
	extends RefCounted

	func start(host_name: String) -> int:
		return IP.resolve_hostname_queue_item(host_name)

	func status(id: int) -> IP.ResolverStatus:
		return IP.get_resolve_item_status(id)

	func addresses(id: int) -> Array:
		return IP.get_resolve_item_addresses(id)

	func erase(id: int) -> void:
		IP.erase_resolve_item(id)


var lookup: HostLookup = HostLookup.new()

var _session: GameSession
## Returns "" once its session has started, else why not.
var _queued_start: Callable = Callable()
## The ENet peer the queued switch made, closed if another switch replaces it.
var _queued_peer: ENetMultiplayerPeer = null
## While true, an ending session neither returns to the menu nor cancels the pending join.
var _switching: bool = false
var _join_api: SceneMultiplayer = null
## The address as given, a host name while it is looked up.
var _join_address: String = ""
var _lookup_id: int = IP.RESOLVER_INVALID_ID
var _lookup_port: int = 0
var _lookup_deadline: float = 0.0
## Whether a _return_to_menu is waiting for the end of the frame, and the session generation of the
## latest queue_menu_return() it answers.
var _menu_return_queued: bool = false
var _menu_return_generation: int = 0


func _init(session: GameSession) -> void:
	_session = session


func host(port: int) -> Error:
	cancel_join()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, _session.config.max_players + GameSession.REFUSAL_SLOTS)
	if err != OK:
		_queue(_failed.bind("Could not host a game on port %d. Another program may be using it." % port))
		return err
	_queue(_host.bind(peer, port), peer)
	return OK


func join(address: String, port: int, player_name: String) -> Error:
	_cancel_queued()
	cancel_join()
	_session._hello_name = player_name
	if address.is_empty() or address.is_valid_ip_address():
		return _connect(address, address, port)
	var id := lookup.start(address)
	if id == IP.RESOLVER_INVALID_ID:
		_failed_to_connect()
		return ERR_CANT_RESOLVE
	_lookup_id = id
	_lookup_port = port
	_lookup_deadline = Clock.now() + LOOKUP_TIMEOUT
	_join_address = address
	_session.connecting_changed.emit(true)
	return OK


## `shown` is what connecting_address() reports: the host name `ip` was looked up from, if any.
func _connect(ip: String, shown: String, port: int) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		_failed_to_connect()
		return err
	PeerLink.set_connect_timeout(peer)
	var api := SceneMultiplayer.new()
	api.multiplayer_peer = peer
	_session._handshake.watch(api)
	api.connection_failed.connect(_on_join_connection_failed)
	api.connected_to_server.connect(_on_join_admitted)
	_join_api = api
	_join_address = shown
	_session.connecting_changed.emit(true)
	return OK


func _failed_to_connect() -> void:
	_session.last_end_reason = GameSession.REASON_CONNECT_FAILED
	_session.connecting_changed.emit(false)
	if not _session.is_active():
		queue_menu_return()


## For a session that is going away: closes a pending join and a queued switch's peer at once.
func release() -> void:
	_drop_lookup()
	if _join_api != null:
		_drop_join(true)
	_cancel_queued()


## The pending join's SceneMultiplayer, or null.
func join_api() -> SceneMultiplayer:
	return _join_api


func is_connecting() -> bool:
	return _join_api != null or is_looking_up()


func is_looking_up() -> bool:
	return _lookup_id != IP.RESOLVER_INVALID_ID


func connecting_address() -> String:
	return _join_address if is_connecting() else ""


func is_joining_on(api: MultiplayerAPI) -> bool:
	return api != null and api == _join_api


## Called each frame by the session, whether or not the tree polls multiplayer.
func poll_lookup() -> void:
	if not is_looking_up():
		return
	var status := lookup.status(_lookup_id)
	if status == IP.RESOLVER_STATUS_WAITING and Clock.now() < _lookup_deadline:
		return
	var ip := pick_address(lookup.addresses(_lookup_id)) if status == IP.RESOLVER_STATUS_DONE else ""
	var host_name := _join_address
	_drop_lookup()
	if ip.is_empty():
		_failed_to_connect()
	else:
		_connect(ip, host_name, _lookup_port)


## The first IPv4 address of a lookup's answer, else the first IPv6 one, else "". IPv4 first,
## because a name often has an IPv6 address a server bound to IPv4 alone never answers on.
## Link-local IPv6 addresses (fe80::/10) are skipped: ENet cannot reach one without a scope id.
static func pick_address(addresses: Array) -> String:
	var ipv6 := ""
	for entry: Variant in addresses:
		var text := str(entry)
		if not text.is_valid_ip_address():
			continue
		if not text.contains(":"):
			return text
		if ipv6.is_empty() and not _is_link_local_ipv6(text):
			ipv6 = text
	return ipv6


static func _is_link_local_ipv6(address: String) -> bool:
	var first := address.get_slice(":", 0)
	return first.length() == 4 and first.is_valid_hex_number() and (first.hex_to_int() & 0xFFC0) == 0xFE80


## Called each frame by the session while the tree polls multiplayer.
func poll() -> void:
	if _join_api != null:
		_join_api.poll()


func cancel_join() -> void:
	if not is_connecting():
		return
	if is_looking_up():
		_drop_lookup()
	else:
		_drop_join()
	_session.connecting_changed.emit(false)


## The pending join on `api` failed or was refused.
func fail_join(api: MultiplayerAPI, reason: String) -> void:
	if api == null or api != _join_api:
		return
	_drop_join()
	_session.last_end_reason = reason
	_session.connecting_changed.emit(false)
	if not _session.is_active():
		queue_menu_return()


## Called by the session as a session ends.
func on_session_ending() -> void:
	if not _switching:
		cancel_join()


## Called by the session once a session has ended, or a leave() found none to end: only an ended
## session returns to the menu.
func on_session_ended(was_active: bool) -> void:
	if was_active and not _switching:
		queue_menu_return()


## Emits menu_requested at the end of the frame when the session returns to the menu, once however
## many times it is called in the frame.
func queue_menu_return() -> void:
	if not _session.returns_to_menu:
		return
	_menu_return_generation = _session.generation()
	if not _menu_return_queued:
		_menu_return_queued = true
		_return_to_menu.call_deferred()


## Does nothing once another session started, or while a switch or join waits.
func _return_to_menu() -> void:
	_menu_return_queued = false
	if (_menu_return_generation != _session.generation() or _session.is_active() or _queued_start.is_valid()
			or is_connecting() or not _session.returns_to_menu):
		return
	_session.menu_requested.emit()


func _queue(start: Callable, peer: ENetMultiplayerPeer = null) -> void:
	_cancel_queued()
	_run.call_deferred()
	_queued_start = start
	_queued_peer = peer


func _cancel_queued() -> void:
	if _queued_peer != null:
		_queued_peer.close()
	_queued_start = Callable()
	_queued_peer = null


func _run() -> void:
	var start := _queued_start
	if not start.is_valid():
		return
	_queued_start = Callable()
	_queued_peer = null
	_end_for_switch()
	var failure: String = start.call()
	if not failure.is_empty():
		_session.last_end_reason = failure
		queue_menu_return()


func _end_for_switch() -> void:
	if not _session.is_active():
		return
	_switching = true
	_session._end("")
	_switching = false


func _host(peer: ENetMultiplayerPeer, port: int) -> String:
	_session.host_port = port
	var err := _session._host_with(peer, false)
	return "" if err == OK else "Could not host a game (%s)." % error_string(err)


func _failed(reason: String) -> String:
	return reason


func _on_join_connection_failed() -> void:
	fail_join(_join_api, GameSession.REASON_CONNECT_FAILED)


## Runs inside the join's SceneMultiplayer.poll(), right after the server admitted the player.
func _on_join_admitted() -> void:
	var api := _join_api
	_join_api = null
	_join_address = ""
	api.connection_failed.disconnect(_on_join_connection_failed)
	api.connected_to_server.disconnect(_on_join_admitted)
	_end_for_switch()
	_adopt(api)
	_session.connecting_changed.emit(false)


## Connects, or with `watch` false disconnects, the session's connection handlers to `api`.
func watch_connection(api: MultiplayerAPI, watch: bool = true) -> void:
	var s := _session
	var pairs: Array = [[api.peer_connected, s._on_peer_connected], [api.peer_disconnected, s._on_peer_disconnected],
			[api.connected_to_server, s._on_connected_to_server], [api.connection_failed, s._on_connection_failed],
			[api.server_disconnected, s._on_server_disconnected]]
	for pair: Array in pairs:
		var sig: Signal = pair[0]
		if watch:
			sig.connect(pair[1])
		else:
			sig.disconnect(pair[1])


## Makes `api`, whose peer the server has just admitted, the session's MultiplayerAPI where the old
## one was, so the paths of the server's spawns and RPCs resolve as before.
func _adopt(api: SceneMultiplayer) -> void:
	var old := _session.multiplayer as SceneMultiplayer
	_session._handshake.unwatch(old)
	watch_connection(old, false)
	watch_connection(api)
	var tree := _session.get_tree()
	if old == tree.get_multiplayer():
		tree.set_multiplayer(api)
	else:
		tree.set_multiplayer(api, old.root_path)
	_session._begin_client()
	_session._on_connected_to_server()


func _drop_lookup() -> void:
	if not is_looking_up():
		return
	lookup.erase(_lookup_id)
	_lookup_id = IP.RESOLVER_INVALID_ID
	_join_address = ""


## Closed later, because this may run inside the join's own poll.
## Its auth_callback may be the caller, so it is cleared with the close.
func _drop_join(close_now: bool = false) -> void:
	var api := _join_api
	_join_api = null
	_join_address = ""
	_session._handshake.unwatch(api, false)
	api.connection_failed.disconnect(_on_join_connection_failed)
	api.connected_to_server.disconnect(_on_join_admitted)
	if close_now:
		_close(api)
	else:
		_close.call_deferred(api)


static func _close(api: SceneMultiplayer) -> void:
	api.auth_callback = Callable()
	api.multiplayer_peer.close()
