class_name PlayerMotor2D
extends Resource
## Top-down motor. Reads only its arguments and the body's collisions, so a server can replay inputs.

@export var walk_speed: float = 200.0
@export var slack: float = 16.0


func step(body: CharacterBody2D, input: PlayerInput, _delta: float) -> void:
	var move := input.move.limit_length(1.0)
	body.velocity = Vector2(move.x, -move.y) * walk_speed
	body.move_and_slide()


func max_speed() -> float:
	return walk_speed
