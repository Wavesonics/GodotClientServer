extends GdUnitTestSuite

## A Player2D placed at a spawn point turned a quarter turn, run by its own _physics_process.

const PLAYER_SCENE := preload("res://game_2d/player/player_2d.tscn")
const TURN := PI / 2.0


func after_test() -> void:
	Input.action_release(&"move_forward")


## physics_frame is emitted before the frame's _physics_process calls, so wait for the next one.
func _physics_ran() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame


func _spawn(peer_id: int) -> Player2D:
	var player: Player2D = PLAYER_SCENE.instantiate()
	player.transform = Transform2D(TURN, Vector2.ZERO)
	PlayerSync.of(player).peer_id = peer_id
	add_child(player)
	return player


## Where the sprite points: up at no rotation.
func _sprite_facing(player: Player2D) -> Vector2:
	return Vector2.UP.rotated((player.get_node("Sprite2D") as Node2D).global_rotation)


## A relayed facing is in world space, so a copy shows it the same whatever its spawn point's turn.
func test_remote_copy_shows_relayed_facing_in_world_space() -> void:
	var player := _spawn(multiplayer.get_unique_id() + 1)
	player.facing = 0.0
	await _physics_ran()
	assert_float(_sprite_facing(player).dot(Vector2.UP)).is_greater(0.99)


func test_rotated_spawn_faces_the_way_it_walks() -> void:
	var player := _spawn(multiplayer.get_unique_id())
	await _physics_ran()
	assert_float(_sprite_facing(player).dot(Vector2.UP.rotated(TURN))).is_greater(0.99)
	var start := player.global_position
	Input.action_press(&"move_forward")
	for i: int in 20:
		await get_tree().physics_frame
	var walked := (player.global_position - start).normalized()
	assert_float(walked.dot(Vector2.UP)).is_greater(0.99)
	assert_float(_sprite_facing(player).dot(walked)).is_greater(0.99)
