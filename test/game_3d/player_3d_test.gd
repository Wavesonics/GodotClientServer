extends GdUnitTestSuite

## A Player3D placed at a spawn point turned a quarter turn, run by its own _physics_process.

const PLAYER_SCENE := preload("res://game_3d/player/player_3d.tscn")
const YAW := PI / 2.0


func after_test() -> void:
	Input.action_release(&"move_forward")


func _make_floor() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	add_child(floor_body)


## physics_frame is emitted before the frame's _physics_process calls, so wait for the next one.
func _physics_ran() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame


func _spawn(peer_id: int) -> Player3D:
	var player: Player3D = PLAYER_SCENE.instantiate()
	player.transform = Transform3D(Basis(Vector3.UP, YAW), Vector3(0, 0.1, 0))
	PlayerSync.of(player).peer_id = peer_id
	add_child(player)
	return player


## The horizontal direction of `v`.
func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z).normalized()


func _forward_of(node: Node3D) -> Vector2:
	return _flat(-node.global_basis.z)


## A relayed facing is in world space, so a copy shows it the same whatever its spawn point's yaw.
func test_remote_copy_shows_relayed_facing_in_world_space() -> void:
	var player := _spawn(multiplayer.get_unique_id() + 1)
	await _physics_ran()
	var model := player.get_node("Model") as Node3D
	assert_float(_forward_of(model).dot(_flat(Basis(Vector3.UP, YAW) * Vector3.FORWARD))).is_greater(0.99)
	player.facing = 0.0
	await _physics_ran()
	assert_float(_forward_of(model).dot(_flat(Vector3.FORWARD))).is_greater(0.99)


func test_rotated_spawn_walks_where_the_camera_looks() -> void:
	_make_floor()
	var player := _spawn(multiplayer.get_unique_id())
	for i: int in 10:
		await get_tree().physics_frame
	var camera := player.get_node("CameraPivot/SpringArm3D/Camera3D") as Camera3D
	var looking := _forward_of(camera)
	assert_float(looking.dot(_flat(Basis(Vector3.UP, YAW) * Vector3.FORWARD))).is_greater(0.99)
	var start := player.global_position
	Input.action_press(&"move_forward")
	for i: int in 30:
		await get_tree().physics_frame
	var walked := _flat(player.global_position - start)
	assert_float(walked.dot(looking)).is_greater(0.99)
	assert_float(_forward_of(player.get_node("Model") as Node3D).dot(walked)).is_greater(0.99)
