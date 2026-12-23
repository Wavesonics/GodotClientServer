class_name StateBuffer
extends RefCounted

## The states received for a body someone else moves, by local arrival time. A body is shown `delay`
## seconds in the past, blended between the two states around that time, so a late or lost packet
## does not make it stutter. Works with Vector2 and Vector3.


class State:
	var time: float
	var position: Variant
	var velocity: Variant
	var facing: float


var delay: float
## A state farther than this from the one before is a teleport: the body is shown there at once
## instead of sliding across.
var snap_distance: float

var _states: Array[State] = []


func _init(delay_seconds: float, snap: float) -> void:
	delay = delay_seconds
	snap_distance = snap


func push(time: float, position: Variant, velocity: Variant, facing: float) -> void:
	if not _states.is_empty() and _states.back().position.distance_to(position) > snap_distance:
		_states.clear()
	var state := State.new()
	state.time = time
	state.position = position
	state.velocity = velocity
	state.facing = facing
	_states.append(state)


## The state to show at `now`, or null before the first push.
func sample(now: float) -> State:
	if _states.is_empty():
		return null
	var at := now - delay
	while _states.size() >= 2 and _states[1].time <= at:
		_states.pop_front()
	var from := _states[0]
	if _states.size() == 1 or at <= from.time:
		return from
	var to := _states[1]
	var weight := (at - from.time) / (to.time - from.time)
	var state := State.new()
	state.time = at
	state.position = from.position.lerp(to.position, weight)
	state.velocity = from.velocity.lerp(to.velocity, weight)
	state.facing = lerp_angle(from.facing, to.facing, weight)
	return state
