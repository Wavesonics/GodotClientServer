class_name Chat
extends Node

## Text chat through the server: clients submit, the server checks and relays to everyone.

## Messages each peer may send per second, and in one burst.
const RATE := 1.0
const BURST := 3

signal received(peer_id: int, player_name: String, text: String)

## Server only.
var limiter: RateLimiter = RateLimiter.new(RATE, BURST)

var _session: GameSession = null


func _ready() -> void:
	_session = GameSession.of(self)
	if _session != null:
		_session.player_left.connect(limiter.forget)


func send(text: String) -> void:
	var cleaned := ChatRules.clean(text)
	if _session == null or not _session.is_active() or cleaned.is_empty():
		return
	if _session.is_server():
		_on_submitted(multiplayer.get_unique_id(), cleaned)
	else:
		_submit.rpc_id(GameSession.SERVER, cleaned)


@rpc("any_peer", "call_remote", "reliable")
func _submit(text: String) -> void:
	if _session != null and _session.is_server():
		_on_submitted(multiplayer.get_remote_sender_id(), text)


func _on_submitted(peer_id: int, text: String) -> void:
	var info := _session.get_player(peer_id)
	if info == null or not limiter.allow(peer_id, Clock.now()):
		return
	var cleaned := ChatRules.clean(text)
	if cleaned.is_empty():
		return
	_deliver.rpc(peer_id, info.player_name, cleaned)


@rpc("authority", "call_local", "reliable")
func _deliver(peer_id: int, player_name: String, text: String) -> void:
	received.emit(peer_id, player_name, text)
