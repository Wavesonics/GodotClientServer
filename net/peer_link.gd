class_name PeerLink
extends RefCounted

## ENet timeouts and throttle for each peer of a session.

## ENet drops a peer that has not answered for between the min and max timeout, so a crashed or
## asleep peer goes within about 20 s.
const PEER_TIMEOUT_LIMIT := 32
const PEER_TIMEOUT_MIN_MS := 10000
const PEER_TIMEOUT_MAX_MS := 20000
## Used while a level loads, because a peer blocked loading a level cannot answer.
const LOADING_TIMEOUT_MIN_MS := 60000
const LOADING_TIMEOUT_MAX_MS := 120000
## ENet drops unreliable packets at random once a link's throttle falls below its maximum, and lowers
## the throttle by the deceleration on every late ack. A peer that stalls (loading a level, or on a
## loaded CPU) acks late, so with ENet's default of 2 the throttle reaches 0 within a second of load
## and every player state and sync packet is lost until it recovers. With 0 it never falls from
## the maximum it starts at: unreliable traffic is never throttled. The interval is ENet's default.
const THROTTLE_INTERVAL_MS := 5000
const THROTTLE_DECELERATION := 0
## Used from create_client until authentication starts, so an address nobody answers fails in seconds.
## ENet checks a timeout only when a resend times out, about 1, 3 and 7 s into a connect, so with this
## limit an unanswered connect gives up after about 7.5 s; with the default limit it would be 15 s.
const CONNECT_TIMEOUT_LIMIT := 8
const CONNECT_TIMEOUT_MIN_MS := 3000
const CONNECT_TIMEOUT_MAX_MS := 8000
## Seconds the loading timeouts last on the server after it sends a level, and on a client at most
## while it waits for one.
const LEVEL_LOAD_GRACE := 30.0
## Seconds a client keeps the loading timeouts after its level arrives. ENet checks timeouts before it
## reads the acks that came in while the client was blocked, so they must outlast the next poll.
const LEVEL_ARRIVED_GRACE := 2.0

## The timeouts and grace in use; tests shorten them so a load of many seconds takes a few.
var peer_timeout_min_ms: int = PEER_TIMEOUT_MIN_MS
var peer_timeout_max_ms: int = PEER_TIMEOUT_MAX_MS
var loading_timeout_min_ms: int = LOADING_TIMEOUT_MIN_MS
var loading_timeout_max_ms: int = LOADING_TIMEOUT_MAX_MS
var level_load_grace: float = LEVEL_LOAD_GRACE

var _session: GameSession
## Per peer, the token of the current grace timer; older timers do nothing. Only ever counts up
## while the peer is connected, so a timer from an earlier raise never matches a later one.
var _timeout_tokens: Dictionary[int, int] = {}
## Peers on the loading timeouts.
var _loading: Dictionary[int, bool] = {}
## Loading peers whose load has ended, on the loading timeouts only until the grace timer runs out.
var _ending: Dictionary[int, bool] = {}


func _init(session: GameSession) -> void:
	_session = session


## Call right after create_client.
static func set_connect_timeout(client: ENetMultiplayerPeer) -> void:
	var packet_peer := client.get_peer(1)
	if packet_peer != null:
		packet_peer.set_timeout(CONNECT_TIMEOUT_LIMIT, CONNECT_TIMEOUT_MIN_MS, CONNECT_TIMEOUT_MAX_MS)


## `api` defaults to the session's; a pending join passes its own.
func set_timeout(id: int, loading: bool, api: MultiplayerAPI = null) -> void:
	var packet_peer := _packet_peer(id, api)
	if packet_peer == null:
		return
	if loading:
		packet_peer.set_timeout(PEER_TIMEOUT_LIMIT, loading_timeout_min_ms, loading_timeout_max_ms)
	else:
		packet_peer.set_timeout(PEER_TIMEOUT_LIMIT, peer_timeout_min_ms, peer_timeout_max_ms)


## ENet sends the setting to the other end, which applies it too.
func configure_throttle(id: int, api: MultiplayerAPI = null) -> void:
	var packet_peer := _packet_peer(id, api)
	if packet_peer != null:
		packet_peer.throttle_configure(THROTTLE_INTERVAL_MS, ENetPacketPeer.PACKET_THROTTLE_SCALE,
				THROTTLE_DECELERATION)


## Loading timeouts for `id` for level_load_grace, or until a later raise or lower.
func raise_timeout(id: int) -> void:
	raise_timeout_for(id, level_load_grace)


## Loading timeouts for `id` until `seconds` from now or a later raise or lower.
func raise_timeout_for(id: int, seconds: float) -> void:
	set_timeout(id, true)
	_loading[id] = true
	_ending.erase(id)
	lower_timeout_after(id, seconds)


## Ends the load of `id` after `grace`, once per load: a later call before the next raise does nothing,
## so a peer cannot keep the loading timeouts by ending its load again and again.
func end_loading(id: int, grace: float) -> void:
	if not is_loading(id) or _ending.has(id):
		return
	_ending[id] = true
	lower_timeout_after(id, grace)


func lower_timeout_after(id: int, seconds: float) -> void:
	var token: int = _timeout_tokens.get(id, 0) + 1
	_timeout_tokens[id] = token
	_session.get_tree().create_timer(seconds).timeout.connect(
			_on_grace_over.bind(id, token, _session.generation()))


## Whether `id` has the loading timeouts, until the current grace timer ends them.
func is_loading(id: int) -> bool:
	return _loading.has(id)


func forget(id: int) -> void:
	_timeout_tokens.erase(id)
	_loading.erase(id)
	_ending.erase(id)


func clear() -> void:
	_timeout_tokens.clear()
	_loading.clear()
	_ending.clear()


## disconnect_peer drops queued packets; disconnecting later lets a just-sent message go out first.
## A peer that ignores the disconnect is still dropped by the authentication timeout.
func disconnect_after_send(id: int) -> void:
	var packet_peer := _packet_peer(id)
	if packet_peer != null:
		packet_peer.peer_disconnect_later()


func _on_grace_over(id: int, token: int, generation: int) -> void:
	if generation != _session.generation() or _timeout_tokens.get(id, 0) != token:
		return
	_loading.erase(id)
	_ending.erase(id)
	set_timeout(id, false)


func _packet_peer(id: int, api: MultiplayerAPI = null) -> ENetPacketPeer:
	var source := api if api != null else _session.multiplayer
	var enet := source.multiplayer_peer as ENetMultiplayerPeer
	return enet.get_peer(id) if enet != null else null
