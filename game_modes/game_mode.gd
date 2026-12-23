class_name GameMode
extends Node

## The rules of a round, placed as a direct child of a Level. The server runs the hooks and ends the
## round; every peer sees the synced state. Extend it and override the hooks; see Collect.

## Emitted once on every peer when the round has ended, a late joiner's copy included.
signal round_ended(winner_peer: int, result_text: String)

enum State { PLAYING, ENDED }

## seconds_left of a round without a clock.
const NO_CLOCK := -1

## Seconds the result stays up before the server loads the return level.
@export var result_seconds: float = 6.0
## Blank means the registry's default level.
@export var return_level: StringName = &""

## Synced from the server at spawn and on change. Setting them on a client changes only that
## client's own copy.
var state: State = State.PLAYING:
	set(value):
		state = value
		if state == State.ENDED and is_node_ready():
			_announce_end.call_deferred()
## Whole seconds left on the round's clock, or NO_CLOCK (any negative) for a round without one.
var seconds_left: int = NO_CLOCK
## 0 for none or a draw.
var winner_peer: int = 0
var result_text: String = ""

var _session: GameSession = null
var _started: bool = false
var _announced: bool = false


func _ready() -> void:
	_session = GameSession.of(self)
	if _is_server():
		# Deferred so the session has spawned the level's bodies first.
		_start.call_deferred()


func _physics_process(delta: float) -> void:
	if _started and state == State.PLAYING and _is_server():
		_tick(delta)


func has_clock() -> bool:
	return seconds_left >= 0


func session() -> GameSession:
	return _session


func level() -> Level:
	return get_parent() as Level


## Peer id to score, for every player in the roster.
func scores() -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	if _session != null:
		for info: PlayerInfo in _session.get_players():
			result[info.peer_id] = info.score
	return result


## Server only, and only once: shows the result and returns to the return level after
## result_seconds.
func end_round(winner: int, text: String) -> void:
	if not _is_server() or state == State.ENDED:
		return
	winner_peer = winner
	result_text = text
	state = State.ENDED
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = maxf(result_seconds, 0.01)
	timer.timeout.connect(_return)
	add_child(timer)
	timer.start()


## Server only. Once, after the level and its bodies exist.
func _on_round_started() -> void:
	pass


## Server only, for a player who joins while the round is playing.
func _on_player_joined(_info: PlayerInfo) -> void:
	pass


## Server only, for a player who leaves while the round is playing.
func _on_player_left(_peer_id: int) -> void:
	pass


## Server only, each physics frame while the round is playing.
func _tick(_delta: float) -> void:
	pass


func _start() -> void:
	if _started or not _is_server():
		return
	_started = true
	_session.player_joined.connect(_handle_player_joined)
	_session.player_left.connect(_handle_player_left)
	_on_round_started()


func _handle_player_joined(info: PlayerInfo) -> void:
	if state == State.PLAYING and _is_server():
		_on_player_joined(info)


func _handle_player_left(peer_id: int) -> void:
	if state == State.PLAYING and _is_server():
		_on_player_left(peer_id)


func _return() -> void:
	if not _is_server():
		return
	var fallback := _session.level_registry.default_id()
	if not return_level.is_empty():
		if _session.change_level(return_level):
			return
		push_warning("Could not load return level '%s', loading the default." % return_level)
	if not _session.change_level(fallback):
		push_error("Could not load the default level '%s' after the round." % fallback)


func _announce_end() -> void:
	if _announced or state != State.ENDED:
		return
	_announced = true
	round_ended.emit(winner_peer, result_text)


## False once the level has been taken out of the tree, while it waits to be freed.
func _is_server() -> bool:
	return _session != null and _session.is_server() and is_inside_tree()
