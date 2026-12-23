class_name BodySpawner
extends Node

## The session's Bodies node: one body of the level's player scene per PlayerInfo, spawned by the
## server once a level exists, respawned at the new level's spawn points after a level change and
## freed when the player leaves. A level with no player scene gets no bodies.

var _session: GameSession = null
## Server only: the spawn index each living body was placed at.
var _spawn_slots: Dictionary[int, int] = {}

@onready var _spawner: MultiplayerSpawner = $BodySpawner


func _ready() -> void:
	_spawner.spawn_function = _spawn_body


## Called by the session as it connects its own signals, so the order of its listeners stays fixed.
func attach(session: GameSession) -> void:
	_session = session
	session.player_joined.connect(_on_player_joined)
	session.player_left.connect(_on_player_left)
	session.level_changed.connect(_on_level_changed)


func get_body(peer_id: int) -> Node:
	var body := get_node_or_null(str(peer_id))
	if body == null or body.is_queued_for_deletion():
		return null
	return body


## Removed now so respawned bodies can take the same names, and freed later in case a body is the caller.
func free_all() -> void:
	_spawn_slots.clear()
	for child: Node in get_children():
		if child != _spawner:
			remove_child(child)
			child.queue_free()


func _spawn_player_body(peer_id: int) -> void:
	var level := _session.get_level()
	if level == null or level.player_scene == null or get_body(peer_id) != null:
		return
	var used: Array[int] = []
	used.assign(_spawn_slots.values())
	var slot := SpawnSlots.pick(used)
	_spawn_slots[peer_id] = slot
	_spawner.spawn([peer_id, level.player_scene.resource_path, level.spawn_transform(slot)])


## Runs on every peer with [peer_id, scene path, spawn transform or null], so authority is the owning
## peer everywhere and the body's PlayerSync, when it has one, knows its peer and session before its
## _ready.
func _spawn_body(data: Array) -> Node:
	var peer_id: int = data[0]
	var scene := load(data[1]) as PackedScene
	if scene == null:
		push_error("Could not load the player scene %s." % data[1])
		return null
	var body := scene.instantiate()
	body.name = str(peer_id)
	if data[2] != null:
		body.set(&"transform", data[2])
	body.set_multiplayer_authority(peer_id)
	var sync := PlayerSync.of(body)
	if sync != null:
		sync.peer_id = peer_id
		sync.session = _session
	return body


func _on_player_joined(info: PlayerInfo) -> void:
	if _session.is_server():
		_spawn_player_body(info.peer_id)


func _on_player_left(peer_id: int) -> void:
	if not _session.is_server():
		return
	_spawn_slots.erase(peer_id)
	var body := get_body(peer_id)
	if body != null:
		remove_child(body)
		body.queue_free()


## The old bodies stood in the old level, so every player starts again at a spawn point of the new one.
func _on_level_changed(_level_id: StringName) -> void:
	if not _session.is_server():
		return
	free_all()
	for peer_id: int in _session.join_order():
		_spawn_player_body(peer_id)
