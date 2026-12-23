class_name Player2D
extends CharacterBody2D

## A top-down sprite that walks. On its owner it steps its motor from local input and has a camera.
## Everywhere else its Sync places it and the camera is freed.

## Below this speed the body keeps facing where it last walked.
const TURN_SPEED := 20.0

@export var motor: PlayerMotor2D
## Radians; 0 faces up.
var facing: float = 0.0

var _local: bool = false

@onready var _sync: PlayerSync = $Sync
@onready var _sprite: Sprite2D = $Sprite2D
@onready var _name_tag: Label = $NameTag
@onready var _camera: Camera2D = $Camera2D


func _ready() -> void:
	# The motor and the synced facing are in world space, so a spawn point's turn goes to the facing,
	# and the body itself stays unturned.
	facing = rotation
	rotation = 0.0
	_local = _sync.is_local()
	_name_tag.visible = not _local
	if _local:
		_camera.make_current()
	else:
		remove_child(_camera)
		_camera.free()


func _physics_process(delta: float) -> void:
	if _local:
		motor.step(self, PlayerInput.read_local(0.0, TextFocus.active(get_viewport())), delta)
		if velocity.length() > TURN_SPEED:
			facing = atan2(velocity.x, -velocity.y)
	_sprite.rotation = facing
	if _name_tag.text.is_empty():
		var player := _sync.info()
		if player != null:
			_name_tag.text = player.player_name
