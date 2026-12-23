class_name PlayerSync
extends Node

## A body's network sync, as its child named Sync. The body is a CharacterBody2D or CharacterBody3D
## with `motor` (a PlayerMotor2D or PlayerMotor3D) and `facing: float`; this node reads and writes
## its position and velocity as whatever vector type it has.
##
## The owning peer moves its body and sends its state to the server every SEND_INTERVAL. The server
## checks each state with a MoveCheck and relays the ones it accepts to every other player; on one it
## rejects it moves the owner back to the last good position with a correction. Each correction bumps
## the body's correction id, and the server checks only states carrying the current one: older ones
## were sent before the owner applied the correction, so they would only be corrected again, and no
## honest owner has a newer one. A state with an older id gets the last correction again, at most
## once per CORRECTION_INTERVAL, so an owner that missed one catches up; the owner ignores ids it
## already has. Everyone but the owner shows the body through a StateBuffer, except a dedicated
## server, which places it at once.
##
## Bodies are respawned under the same node path on every level change, so every packet carries the
## serial of the level its body was spawned in, and a packet for another serial is dropped. A state
## the old body sent before its despawn reached its owner never reaches the new body's check.

signal corrected(to: Variant)

const SEND_INTERVAL := 0.05
## The server corrects a body at most this often.
const CORRECTION_INTERVAL := 0.25
## States the server takes from the owner per second, and in one burst: above the send rate.
const STATE_RATE := 30.0
const STATE_BURST := 30
## Two send intervals, so one lost state does not leave a gap.
const SHOW_DELAY := 0.1
## Seconds of top speed; a state farther than that from the one before is shown as a jump.
const SNAP_SECONDS := 0.5

var peer_id: int = 0
var session: GameSession = null

var _correction_id: int = 0
## Server only: where the last correction put the body (its spawn point before any), sent again to
## an owner that is behind.
var _correction_to: Variant = null
## The serial of the level this body was spawned in; 0 until that level is known.
var _serial: int = 0
var _since_send: float = 0.0
## Server only, for bodies of other peers.
var _check: MoveCheck = null
var _states_allowed: RateLimiter = RateLimiter.new(STATE_RATE, STATE_BURST)
var _last_correction: float = -INF
var _shown: StateBuffer = null


## The PlayerSync of `body`, or null when it has none.
static func of(body: Node) -> PlayerSync:
	if body == null:
		return null
	return body.get_node_or_null(^"Sync") as PlayerSync


func _ready() -> void:
	var motor: Variant = _body().get(&"motor")
	_shown = StateBuffer.new(SHOW_DELAY, motor.max_speed() * SNAP_SECONDS)
	_spawn_serial()
	if session != null and session.is_server() and not is_local():
		_check = MoveCheck.new(_body().get(&"position"), Clock.now(), motor.max_speed(), motor.slack)
		_correction_to = _body().get(&"position")


func is_local() -> bool:
	return is_inside_tree() and peer_id == multiplayer.get_unique_id()


func info() -> PlayerInfo:
	if session == null:
		return null
	return session.get_player(peer_id)


## Server only: where the server last accepted the body to be. On a player host a remote body's
## shown position trails this by SHOW_DELAY.
func authoritative_position() -> Variant:
	if _check != null:
		return _check.last_good
	return _body().get(&"position")


## Server only: moves the body to `to`. The owner's first state there passes the movement check.
func server_teleport(to: Variant) -> void:
	if session == null or not session.is_server():
		return
	if is_local():
		_move_to(to)
		return
	_check.expect(to)
	_place(to, _zero(), _facing())
	_send_correction(to)


func _physics_process(delta: float) -> void:
	if session == null or not session.is_active():
		return
	if is_local():
		_since_send += delta
		# Three physics ticks of 1/60 s add up to a hair under SEND_INTERVAL.
		if _since_send >= SEND_INTERVAL * 0.99:
			_since_send = minf(_since_send - SEND_INTERVAL, SEND_INTERVAL)
			_send_state()
	elif not session.is_dedicated():
		var state := _shown.sample(Clock.now())
		if state != null:
			_apply(state.position, state.velocity, state.facing)


func _send_state() -> void:
	if _spawn_serial() == 0:
		return
	var position: Variant = _body().get(&"position")
	var velocity: Variant = _body().get(&"velocity")
	if session.is_server():
		_relay(position, velocity, _facing())
	else:
		_report_state.rpc_id(GameSession.SERVER, position, velocity, _facing(), _correction_id, _serial)


## Owner to server.
@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _report_state(position: Variant, velocity: Variant, facing: float, correction_id: int,
		serial: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _check == null or sender != peer_id or not _states_allowed.allow(sender, Clock.now()):
		return
	if serial != _spawn_serial() or not _is_state(position, velocity, facing):
		return
	var now := Clock.now()
	var spaced := now - _last_correction >= CORRECTION_INTERVAL
	if correction_id < _correction_id and spaced:
		_resend_correction()
	if correction_id != _correction_id:
		return
	if _check.accept(position, now):
		_place(position, velocity, facing)
		_relay(position, velocity, facing)
	elif spaced:
		_send_correction(_check.last_good)


## Server to every player but the owner.
@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _relay_state(position: Variant, velocity: Variant, facing: float, serial: int) -> void:
	if multiplayer.get_remote_sender_id() != GameSession.SERVER or is_local():
		return
	if serial == _spawn_serial() and _is_state(position, velocity, facing):
		_place(position, velocity, facing)


## Server to the owner.
@rpc("any_peer", "call_remote", "reliable", 2)
func _correct(to: Variant, correction_id: int, serial: int) -> void:
	if multiplayer.get_remote_sender_id() != GameSession.SERVER or not is_local():
		return
	if serial != _spawn_serial() or correction_id <= _correction_id:
		return
	if typeof(to) != typeof(_body().get(&"position")):
		return
	_correction_id = correction_id
	_move_to(to)


func _send_correction(to: Variant) -> void:
	_correction_id += 1
	_correction_to = to
	_resend_correction()


func _resend_correction() -> void:
	_last_correction = Clock.now()
	_correct.rpc_id(peer_id, _correction_to, _correction_id, _serial)


func _relay(position: Variant, velocity: Variant, facing: float) -> void:
	for info: PlayerInfo in session.get_players():
		if info.peer_id != peer_id and info.peer_id != GameSession.SERVER:
			_relay_state.rpc_id(info.peer_id, position, velocity, facing, _serial)


## Shows a state of a body this peer does not move.
func _place(position: Variant, velocity: Variant, facing: float) -> void:
	if session.is_dedicated():
		_apply(position, velocity, facing)
	else:
		_shown.push(Clock.now(), position, velocity, facing)


func _move_to(to: Variant) -> void:
	_body().set(&"position", to)
	_body().set(&"velocity", _zero())
	corrected.emit(to)


func _apply(position: Variant, velocity: Variant, facing: float) -> void:
	_body().set(&"position", position)
	_body().set(&"velocity", velocity)
	_body().set(&"facing", facing)


## Whether a received state has this body's vector type and finite values.
func _is_state(position: Variant, velocity: Variant, facing: float) -> bool:
	var kind := typeof(_body().get(&"position"))
	return (typeof(position) == kind and typeof(velocity) == kind and position.is_finite()
			and velocity.is_finite() and is_finite(facing))


## A body that spawns on a client before its level has arrived learns the serial on first use.
func _spawn_serial() -> int:
	if _serial == 0 and session != null and session.get_level() != null:
		_serial = session.get_level().serial
	return _serial


func _body() -> Node:
	return get_parent()


func _facing() -> float:
	return _body().get(&"facing")


func _zero() -> Variant:
	return _body().get(&"velocity") * 0.0
