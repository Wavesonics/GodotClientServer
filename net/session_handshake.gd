class_name SessionHandshake
extends RefCounted

## A session's side of authentication, on its own SceneMultiplayer and on a pending join's (see
## SessionSwitch). Until both sides complete authentication, SceneMultiplayer sends a peer no spawns
## or sync and drops everything it sends except authentication messages.

var _session: GameSession
## Server only: raw names of peers whose handshake was accepted, until they connect.
var admitted: Dictionary[int, String] = {}
## The handlers connected to each SceneMultiplayer, by its instance id, to disconnect them later.
var _handlers: Dictionary[int, Array] = {}


func _init(session: GameSession) -> void:
	_session = session


## The handlers get the API's instance id, not the API: a callable the API holds that held the API
## would keep it alive for ever.
func watch(api: SceneMultiplayer) -> void:
	var api_id := api.get_instance_id()
	var handlers: Array[Callable] = [_on_peer_authenticating.bind(api_id), _on_peer_authentication_failed.bind(api_id)]
	api.auth_callback = _on_auth_received.bind(api_id)
	api.auth_timeout = GameSession.AUTH_TIMEOUT
	api.peer_authenticating.connect(handlers[0])
	api.peer_authentication_failed.connect(handlers[1])
	_handlers[api_id] = handlers


## Leaves auth_callback set when `clear_callback` is false, for a caller that may be running inside it.
func unwatch(api: SceneMultiplayer, clear_callback: bool = true) -> void:
	var handlers: Array = _handlers.get(api.get_instance_id(), [])
	_handlers.erase(api.get_instance_id())
	if clear_callback:
		api.auth_callback = Callable()
	if handlers.size() == 2:
		api.peer_authenticating.disconnect(handlers[0])
		api.peer_authentication_failed.disconnect(handlers[1])


## Every API still watched, for a session that is going away.
func unwatch_all() -> void:
	for api_id: int in _handlers.keys():
		var api := instance_from_id(api_id) as SceneMultiplayer
		if api != null:
			unwatch(api)
	_handlers.clear()


func _on_peer_authenticating(id: int, api_id: int) -> void:
	var api := instance_from_id(api_id) as SceneMultiplayer
	if api == null:
		return
	_session._link.set_timeout(id, false, api)
	# Before any packet of the session: the throttle starts at its maximum and must stay there.
	_session._link.configure_throttle(id, api)
	if api.is_server() or id != 1:
		return
	api.send_auth(1, Handshake.encode_hello(_session.config.protocol_version, _session._hello_name))
	api.complete_auth(1)


func _on_auth_received(id: int, data: PackedByteArray, api_id: int) -> void:
	var api := instance_from_id(api_id) as SceneMultiplayer
	if api == null:
		return
	if not api.is_server():
		if id == 1:
			var reason := Handshake.decode_reason(data)
			_refused(api, reason if not reason.is_empty() else GameSession.REASON_CONNECT_FAILED)
		return
	if not _session.is_active() or api != _session.multiplayer or admitted.has(id):
		return
	var config := _session.config
	var reason := Handshake.validate_hello(data, config.protocol_version,
			_session.get_players().size() + admitted.size(), config.max_players)
	if not reason.is_empty():
		api.send_auth(id, Handshake.encode_reason(reason))
		_session._link.disconnect_after_send(id)
		return
	admitted[id] = Handshake.hello_name(data)
	# Emits peer_connected at once when the client has already completed its side.
	api.complete_auth(id)


func _on_peer_authentication_failed(id: int, api_id: int) -> void:
	var api := instance_from_id(api_id) as SceneMultiplayer
	if api == null:
		return
	if api == _session.multiplayer:
		admitted.erase(id)
	if not api.is_server() and id == 1:
		_refused(api, GameSession.REASON_CONNECT_FAILED)


func _refused(api: SceneMultiplayer, reason: String) -> void:
	if _session._switch.is_joining_on(api):
		_session._switch.fail_join(api, reason)
	elif api == _session.multiplayer and _session.is_active():
		_session.leave(reason)
