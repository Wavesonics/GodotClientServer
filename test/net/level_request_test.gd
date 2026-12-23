extends SessionHarness

## The host picks the next level with request_level(); the server takes it only from the current host,
## for a selectable level in the registry, and once per level.


func test_host_level_request_changes_level(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33600), ["a", "b"], &"", registry)
	var a := clients[0]
	var b := clients[1]
	assert_int(_server().host_peer_id()).is_equal(_id(a))
	a.request_level(&"other")
	var followed := func() -> bool: return b.current_level_id() == &"other" and a.current_level_id() == &"other"
	assert_bool(await _wait_seconds_for(followed, 3.0)).is_true()
	assert_str(String(_server().current_level_id())).is_equal("other")


func test_non_host_level_request_is_ignored(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33601), ["a", "b"], &"", registry)
	var server := _server()
	var serial := server.get_level().serial
	clients[1].request_level(&"other")
	server._on_level_requested(_id(clients[1]), &"other", serial)
	await _seconds(0.3)
	assert_str(String(server.current_level_id())).is_equal("lobby")
	assert_int(server.get_level().serial).is_equal(serial)


func test_unknown_or_unselectable_level_is_ignored(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33602), ["a"], &"other", registry)
	var server := _server()
	var serial := server.get_level().serial
	clients[0].request_level(&"lobby")
	clients[0].request_level(&"nowhere")
	await _seconds(0.3)
	assert_str(String(server.current_level_id())).is_equal("other")
	assert_int(server.get_level().serial).is_equal(serial)


## A second request made for the same level, a double click on Start say, changes nothing more.
func test_repeated_request_changes_level_once(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33603), ["a"], &"", registry)
	var server := _server()
	var serial := server.get_level().serial
	clients[0].request_level(&"other")
	clients[0].request_level(&"other")
	var changed := func() -> bool: return server.current_level_id() == &"other"
	assert_bool(await _wait_seconds_for(changed, 3.0)).is_true()
	await _seconds(0.3)
	assert_int(server.get_level().serial).is_equal(serial + 1)


func test_player_host_picks_level(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var host := _new_session()
	assert_int(host.host(TestPorts.at(33604), false)).is_equal(OK)
	host.request_level(&"other")
	assert_str(String(host.current_level_id())).is_equal("other")


## On a dedicated server the host role passes to B when A leaves. A request A sent just before
## leaving, and one from A that reaches the server after A has gone, change nothing; B's does.
func test_host_role_passes_and_new_host_picks_level(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33605), ["a", "b"], &"", registry)
	var a := clients[0]
	var b := clients[1]
	var server := _server()
	var a_id := _id(a)
	var serial := server.get_level().serial
	a.request_level(&"other")
	a.leave()
	var passed := func() -> bool: return server.get_player(a_id) == null and server.host_peer_id() == _id(b)
	assert_bool(await _wait_seconds_for(passed, 3.0)).is_true()
	server._on_level_requested(a_id, &"other", serial)
	await _seconds(0.3)
	assert_str(String(server.current_level_id())).is_equal("lobby")
	assert_int(server.get_level().serial).is_equal(serial)

	var host_mark := func() -> bool: return b.get_player(_id(b)) != null and b.get_player(_id(b)).is_host
	assert_bool(await _wait_seconds_for(host_mark, 3.0)).is_true()
	b.request_level(&"other")
	var followed := func() -> bool: return b.current_level_id() == &"other"
	assert_bool(await _wait_seconds_for(followed, 3.0)).is_true()
	assert_int(server.get_level().serial).is_equal(serial + 1)


## The id is capped before the lookup, so even a registry entry with a longer id is never picked.
func test_overlong_level_id_is_ignored(registry: String, test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(33606), ["a"], &"", registry)
	var server := _server()
	var long_id := StringName("x".repeat(GameSession.MAX_LEVEL_ID_LENGTH + 1))
	var entry := server.level_registry.find(&"other").duplicate() as LevelEntry
	entry.id = long_id
	var widened := LevelRegistry.new()
	widened.entries = server.level_registry.entries.duplicate()
	widened.entries.append(entry)
	server.level_registry = widened
	var serial := server.get_level().serial
	clients[0].request_level(long_id)
	await _seconds(0.3)
	assert_str(String(server.current_level_id())).is_equal("lobby")
	assert_int(server.get_level().serial).is_equal(serial)
