class_name SessionHarness
extends GdUnitTestSuite

## In-process sessions for network suites: a dedicated server and clients, each in its own world.
##
## A suite runs a case with each fixture registry by taking `registry: String` with
## `test_parameters := REGISTRIES` and passing it to _start(), or setting registry_path before
## _new_session().

const SESSION_SCENE := preload("res://net/session.tscn")
const REGISTRY_3D := "res://test/fixtures/registry_3d.tres"
const REGISTRY_2D := "res://test/fixtures/registry_2d.tres"
const REGISTRIES := [[REGISTRY_3D], [REGISTRY_2D]]

## The registry _new_session() gives each session; reset after every case.
var registry_path: String = REGISTRY_3D

var _sessions: Array[GameSession] = []


## Each session gets its own physics worlds, or every peer's copy of a body would collide with the others.
func _new_session() -> GameSession:
	var world := SubViewport.new()
	world.name = "World%d" % _sessions.size()
	world.own_world_3d = true
	world.world_2d = World2D.new()
	add_child(world)
	var session: GameSession = SESSION_SCENE.instantiate()
	session.advertise_lan = false
	session.returns_to_menu = false
	session.level_registry = LevelRegistry.load_from(registry_path)
	# Never a real public server list.
	var config := session.config.duplicate() as GameConfig
	config.repository_url = ""
	session.config = config
	session.name = "Session%d" % _sessions.size()
	get_tree().set_multiplayer(SceneMultiplayer.new(), NodePath("%s/%s/%s" % [get_path(), world.name, session.name]))
	world.add_child(session)
	_sessions.append(session)
	return session


func after_test() -> void:
	get_tree().multiplayer_poll = true
	for session: GameSession in _sessions:
		session.returns_to_menu = false
		session.leave()
	# Two frames: a test that ends on a timer resumes mid-frame, and queued frees need a full frame.
	await await_idle_frame()
	await await_idle_frame()
	for session: GameSession in _sessions:
		var path := session.get_path()
		var world := session.get_parent()
		session.free()
		world.free()
		get_tree().set_multiplayer(null, path)
	_sessions.clear()
	registry_path = REGISTRY_3D


## A dedicated server in `level` (blank: the registry default) and a client per name, once every
## client has the whole roster, the level and, when the level has a player scene, every body.
func _start(port: int, client_names: Array[String], level: StringName = &"",
		registry: String = REGISTRY_3D) -> Array[GameSession]:
	registry_path = registry
	var server := _new_session()
	server.start_level = level
	assert_int(server.host(port, true)).is_equal(OK)
	var clients: Array[GameSession] = []
	for player_name: String in client_names:
		var client := _new_session()
		assert_int(client.join("127.0.0.1", port, player_name)).is_equal(OK)
		clients.append(client)
	for i: int in 300:
		await await_idle_frame()
		if clients.all(func(c: GameSession) -> bool: return _has_everyone(c, clients)):
			await _settle()
			return clients
	fail("clients never got the roster, level and bodies")
	return clients


## Whether `session` has the server's level, a PlayerInfo for each of `clients` and, when the level
## has a player scene, a body for each.
func _has_everyone(session: GameSession, clients: Array[GameSession]) -> bool:
	var level := session.get_level()
	if level == null or session.current_level_id() != _server().current_level_id():
		return false
	for c: GameSession in clients:
		if session.get_player(_id(c)) == null:
			return false
		if level.player_scene != null and session.get_body(_id(c)) == null:
			return false
	return true


func _server() -> GameSession:
	return _sessions[0]


func _id(session: GameSession) -> int:
	return session.multiplayer.get_unique_id()


func _leave(session: GameSession) -> void:
	session.leave()


## Sync runs on a 0.05 s interval, and idle frames in the windowed runner can be much shorter.
func _seconds(duration: float) -> void:
	await get_tree().create_timer(duration).timeout


func _settle(frames: int = 20) -> void:
	for i: int in frames:
		await await_idle_frame()


## True once `done` is, false if it is still not after `seconds`.
func _wait_seconds_for(done: Callable, seconds: float) -> bool:
	var deadline := Clock.now() + seconds
	while not done.call() and Clock.now() < deadline:
		await await_idle_frame()
	return done.call()


func _poll(done: Callable, frames: int = 300) -> void:
	for i: int in frames:
		if done.call():
			return
		await await_idle_frame()
