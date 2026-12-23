class_name PlayerMotor3D
extends Resource
## Reads only its arguments and the body's collisions, so a server can replay a client's inputs.

@export var walk_speed: float = 5.0
@export var jump_velocity: float = 4.5
@export var max_fall_speed: float = 20.0
@export var slack: float = 0.5


func step(body: CharacterBody3D, input: PlayerInput, delta: float) -> void:
	var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
	var velocity := body.velocity
	if body.is_on_floor():
		if input.jump:
			velocity.y = jump_velocity
	else:
		velocity.y -= gravity * delta
	velocity.y = maxf(velocity.y, -max_fall_speed)
	var move := input.move.limit_length(1.0)
	var direction := Vector3(move.x, 0.0, -move.y).rotated(Vector3.UP, input.yaw)
	velocity.x = direction.x * walk_speed
	velocity.z = direction.z * walk_speed
	body.velocity = velocity
	body.move_and_slide()


func max_speed() -> float:
	return Vector2(walk_speed, maxf(jump_velocity, max_fall_speed)).length()
