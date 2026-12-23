extends SessionHarness

## ENet's packet throttle drops unreliable packets (player states and sync) at random while it reads
## a link as congested, and a peer that stalls (loading a level, or on a loaded CPU) acks late, which
## reads as congestion. The session never lets the throttle close.

const STALL_SECONDS := 0.25


func _packet_peer(session: GameSession, peer_id: int) -> ENetPacketPeer:
	var enet := session.multiplayer.multiplayer_peer as ENetMultiplayerPeer
	return enet.get_peer(peer_id) if enet != null else null


func _throttle(session: GameSession, peer_id: int) -> Array[float]:
	var peer := _packet_peer(session, peer_id)
	return [peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_ACCELERATION),
			peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_DECELERATION),
			peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_INTERVAL)]


func _expected() -> Array[float]:
	return [float(ENetPacketPeer.PACKET_THROTTLE_SCALE), float(PeerLink.THROTTLE_DECELERATION),
			float(PeerLink.THROTTLE_INTERVAL_MS)]


func _assert_both_ends(server: GameSession, client: GameSession) -> void:
	assert_array(_throttle(client, 1)).is_equal(_expected())
	assert_array(_throttle(server, _id(client))).is_equal(_expected())


## The throttle a peer has now on its link to `peer_id`, or the maximum before the link exists.
func _now(session: GameSession, peer_id: int) -> float:
	var peer := _packet_peer(session, peer_id)
	if peer == null or peer.get_state() != ENetPacketPeer.STATE_CONNECTED:
		return float(ENetPacketPeer.PACKET_THROTTLE_SCALE)
	return peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE)


func _joined(server: GameSession, client: GameSession) -> bool:
	var id := _id(client)
	return server.get_player(id) != null and client.get_player(id) != null and client.get_level() != null


func test_both_ends_of_every_link_use_the_session_throttle(registry: String,
		test_parameters := REGISTRIES) -> void:
	var clients := await _start(TestPorts.at(32510), ["Ada"], &"", registry)
	var late := _new_session()
	assert_int(late.join("127.0.0.1", TestPorts.at(32510), "Bob")).is_equal(OK)
	await _poll(func() -> bool: return _joined(_server(), late))
	clients.append(late)
	assert_int(PeerLink.THROTTLE_DECELERATION).is_equal(0)
	for client: GameSession in clients:
		_assert_both_ends(_server(), client)


## A join from the menu connects on a pending SceneMultiplayer that the session adopts once admitted.
func test_a_join_from_the_menu_uses_the_session_throttle(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32512), true)).is_equal(OK)
	var session := _new_session()
	await _settle()
	assert_int(session.switch_to_join("127.0.0.1", TestPorts.at(32512), "Ada")).is_equal(OK)
	var joined := func() -> bool: return session.is_active() and _joined(server, session)
	assert_bool(await _wait_seconds_for(joined, 5.0)).is_true()
	_assert_both_ends(server, session)


func test_a_host_from_the_menu_uses_the_session_throttle(registry: String,
		test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var host := _new_session()
	await _settle()
	assert_int(host.switch_to_host(TestPorts.at(32513))).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return host.is_active(), 2.0)).is_true()
	var client := _new_session()
	assert_int(client.join("127.0.0.1", TestPorts.at(32513), "Ada")).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return _joined(host, client), 5.0)).is_true()
	_assert_both_ends(host, client)


## A client that stalls again and again, from its connect on, while the server goes on: its acks
## arrive late on the server and the server's late on it. Neither end throttles, and it still joins.
func test_stalls_never_throttle_unreliable_packets(registry: String, test_parameters := REGISTRIES) -> void:
	registry_path = registry
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32511), true)).is_equal(OK)
	var client := _new_session()
	assert_int(client.join("127.0.0.1", TestPorts.at(32511), "Ada")).is_equal(OK)
	var lowest := float(ENetPacketPeer.PACKET_THROTTLE_SCALE)
	var stalls_end := Clock.now() + 8.0
	while Clock.now() < stalls_end:
		get_tree().multiplayer_poll = false
		var stall_end := Clock.now() + STALL_SECONDS
		while Clock.now() < stall_end:
			server.multiplayer.poll()
			await await_idle_frame()
		get_tree().multiplayer_poll = true
		for i: int in 3:
			await await_idle_frame()
			lowest = minf(lowest, minf(_now(client, 1), _now(server, _id(client))))
	assert_float(lowest).is_equal(float(ENetPacketPeer.PACKET_THROTTLE_SCALE))
	assert_bool(await _wait_seconds_for(func() -> bool: return _joined(server, client), 3.0)).is_true()
