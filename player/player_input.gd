class_name PlayerInput
extends RefCounted
## One frame of player intent. Plain data, so it can be sent, stored and replayed.

## x right, y forward, length at most 1.
var move: Vector2 = Vector2.ZERO
var jump: bool = false
## Radians; used by 3D motors only.
var yaw: float = 0.0


## `typing` (see TextFocus) leaves movement and jump unread.
static func read_local(yaw: float, typing: bool = false) -> PlayerInput:
	var input := PlayerInput.new()
	if not typing:
		input.move = Input.get_vector("move_left", "move_right", "move_back", "move_forward")
		input.jump = Input.is_action_pressed("jump")
	input.yaw = yaw
	return input
