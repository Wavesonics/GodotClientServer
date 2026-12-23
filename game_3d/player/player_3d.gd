class_name Player3D
extends CharacterBody3D

## A capsule that walks and jumps. On its owner it steps its motor from local input and has a
## third-person camera: click to capture the mouse and look, Escape to let it go. A click on a HUD
## control never gets here; one in the world also takes keyboard focus from any HUD field. Everywhere
## else its Sync places it and the camera is freed.

const MOUSE_SENSITIVITY := 0.003
const PITCH_MIN := -1.2
const PITCH_MAX := 0.4
## Below this horizontal speed the body keeps facing where it last walked.
const TURN_SPEED := 0.1

@export var motor: PlayerMotor3D
## Radians about +Y; 0 faces -Z.
var facing: float = 0.0

var _local: bool = false

@onready var _sync: PlayerSync = $Sync
@onready var _model: Node3D = $Model
@onready var _name_tag: Label3D = $NameTag
@onready var _pivot: Node3D = $CameraPivot
@onready var _arm: SpringArm3D = $CameraPivot/SpringArm3D


func _ready() -> void:
	# The motor and the synced facing are in world space, so a spawn point's yaw goes to the camera
	# and the facing, and the body itself stays unturned.
	facing = rotation.y
	rotation = Vector3.ZERO
	_local = _sync.is_local()
	_name_tag.visible = not _local
	set_process_unhandled_input(_local)
	if _local:
		_pivot.rotation.y = facing
		_arm.add_excluded_object(get_rid())
		($CameraPivot/SpringArm3D/Camera3D as Camera3D).make_current()
	else:
		remove_child(_pivot)
		_pivot.free()


func _physics_process(delta: float) -> void:
	if _local:
		motor.step(self, PlayerInput.read_local(_pivot.rotation.y, TextFocus.active(get_viewport())), delta)
		var walk := Vector2(velocity.x, velocity.z)
		if walk.length() > TURN_SPEED:
			facing = atan2(-walk.x, -walk.y)
	_model.rotation.y = facing
	if _name_tag.text.is_empty():
		var player := _sync.info()
		if player != null:
			_name_tag.text = player.player_name


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		get_viewport().gui_release_focus()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed(&"ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif (event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			and not TextFocus.active(get_viewport())):
		var motion := event as InputEventMouseMotion
		_pivot.rotation.y -= motion.relative.x * MOUSE_SENSITIVITY
		_arm.rotation.x = clampf(_arm.rotation.x - motion.relative.y * MOUSE_SENSITIVITY, PITCH_MIN, PITCH_MAX)
