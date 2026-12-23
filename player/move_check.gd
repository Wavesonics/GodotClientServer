class_name MoveCheck
extends RefCounted
## Server-side plausibility check for a client-reported position. Works with Vector2 and Vector3.

const SPEED_MARGIN := 1.25

var last_good: Variant

var _last_time: float
var _max_speed: float
var _slack: float
var _expected: Array = []


func _init(start: Variant, start_time: float, max_speed: float, slack: float) -> void:
	last_good = start
	_last_time = start_time
	_max_speed = max_speed
	_slack = slack


## Positions the server moved the player to; the next report near one passes and consumes it.
func expect(to: Variant) -> void:
	_expected.append(to)


func accept(position: Variant, now: float) -> bool:
	var ok := false
	for i in _expected.size():
		if _expected[i].distance_to(position) <= _slack:
			_expected.remove_at(i)
			ok = true
			break
	if not ok:
		ok = last_good.distance_to(position) <= _max_speed * (now - _last_time) * SPEED_MARGIN + _slack
	if ok:
		last_good = position
		_last_time = now
	return ok
