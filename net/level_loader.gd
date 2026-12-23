class_name LevelLoader
extends Node

## The session's LevelRoot: builds levels from the session's registry and spawns them on every peer
## through LevelSpawner, one at a time. A client reports each level it spawns to the server once the
## level is in the tree (see GameSession, which ends that peer's loading timeouts on the report).

var _session: GameSession = null
var _level_id: StringName = &""
## Built and checked before a swap, handed to the spawner through _spawn_level.
var _pending_level: Level = null
## A swap requested during a physics frame, made once the frame's callbacks are over.
var _queued_level: Level = null
var _queued_level_id: StringName = &""
var _queued_generation: int = 0
var _queued_swap: Callable
## Serial of the last level this loader spawned as server.
var _level_serial: int = 0

@onready var _spawner: MultiplayerSpawner = $LevelSpawner


func _ready() -> void:
	_spawner.spawn_function = _spawn_level
	_spawner.despawned.connect(_on_despawned)
	_spawner.spawned.connect(_on_spawned)


func attach(session: GameSession) -> void:
	_session = session


func spawner() -> MultiplayerSpawner:
	return _spawner


func current_id() -> StringName:
	return _level_id


func get_level() -> Level:
	for child: Node in get_children():
		if child is Level and not child.is_queued_for_deletion():
			return child
	return null


## A level ready for swap(), or null, with the current level kept, when it cannot be built or spawned.
func build(level_id: StringName) -> Level:
	var level := _build_level(level_id)
	if level != null and not can_spawn():
		level.free()
		return null
	return level


## What LevelSpawner.spawn() needs, checked before the old level is freed.
func can_spawn() -> bool:
	return (_session.is_server() and _spawner.is_inside_tree() and _spawner.is_multiplayer_authority()
			and _spawner.spawn_function.is_valid())


## Replaces the current level with `level`, from build(). False, with `level` freed, if the spawn fails.
func swap(level: Level, level_id: StringName) -> bool:
	free_level()
	_pending_level = level
	_level_serial += 1
	var spawned := _spawner.spawn([level_id, _level_serial])
	_pending_level = null
	if spawned == null:
		push_error("Could not spawn level '%s'." % level_id)
		if not level.is_inside_tree():
			level.free()
		return false
	return true


## Calls `swap_with` with `level` once the physics frame is over, unless the session ended or another
## queue() in the same frame replaced it.
func queue(level: Level, level_id: StringName, swap_with: Callable) -> void:
	if _queued_level != null:
		_queued_level.free()
	else:
		_swap_queued.call_deferred()
	_queued_level = level
	_queued_level_id = level_id
	_queued_generation = _session.generation()
	_queued_swap = swap_with


func discard_queued() -> void:
	if _queued_level != null:
		_queued_level.free()
	_queued_level = null
	_queued_level_id = &""


## Removed now so the replacement never shares LevelRoot with it, and freed later because the
## caller may be the level itself (a level script's signal). Never called inside a physics callback,
## where removing a collision object is refused; GameSession.change_level defers those.
func free_level() -> void:
	_level_id = &""
	for child: Node in get_children():
		if child is Level:
			remove_child(child)
			child.queue_free()


func _swap_queued() -> void:
	var level := _queued_level
	var level_id := _queued_level_id
	_queued_level = null
	_queued_level_id = &""
	if level == null:
		return
	if _queued_generation != _session.generation() or not can_spawn():
		level.free()
		return
	_queued_swap.call(level, level_id)


## Returns null, with no error for an unknown id, when the level cannot be built.
func _build_level(level_id: StringName) -> Level:
	var entry := _session.level_registry.find(level_id)
	if entry == null:
		return null
	if not ResourceLoader.exists(entry.scene_path):
		push_error("Level '%s' scene not found: %s" % [level_id, entry.scene_path])
		return null
	var scene := load(entry.scene_path) as PackedScene
	var node: Node = scene.instantiate() if scene != null else null
	var level := node as Level
	if level == null:
		push_error("Level '%s' scene root is not a Level: %s" % [level_id, entry.scene_path])
		if node != null:
			node.free()
	return level


## Runs on every peer with [level_id, serial]: on the server from spawn(), on clients for each
## replicated spawn, including late joins.
func _spawn_level(data: Array) -> Node:
	var level_id: StringName = data[0]
	var level := _pending_level if _pending_level != null else _build_level(level_id)
	_pending_level = null
	if level != null:
		_level_id = level_id
		level.serial = data[1]
	return level


## Emitted on clients only, after the level entered the tree.
func _on_spawned(node: Node) -> void:
	var level := node as Level
	if level != null:
		_level_loaded.rpc_id(GameSession.SERVER, level.serial)


@rpc("any_peer", "call_remote", "reliable")
func _level_loaded(serial: int) -> void:
	if _session != null and _session.is_server():
		_session._on_level_loaded(multiplayer.get_remote_sender_id(), serial)


## Asks the server to load `level_id` in place of the level of `serial` (see GameSession.request_level).
func send_request(level_id: StringName, serial: int) -> void:
	_level_requested.rpc_id(GameSession.SERVER, level_id, serial)


@rpc("any_peer", "call_remote", "reliable")
func _level_requested(level_id: StringName, serial: int) -> void:
	if _session != null and _session.is_server():
		_session._on_level_requested(multiplayer.get_remote_sender_id(), level_id, serial)


func _on_despawned(_node: Node) -> void:
	_level_id = &""
