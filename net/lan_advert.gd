class_name LanAdvert
extends Node

## Announces the session's game on the LAN while it hosts with advertise_lan set, through a
## ServerAdvertiser child kept up to date as players join and leave. A game for more than
## ServerInfo.MAX_ADVERTISED_PLAYERS players is not announced, since every browser would refuse it.

var _advertiser: ServerAdvertiser = null


## The running advertiser, or null.
func advertiser() -> ServerAdvertiser:
	return _advertiser


func start() -> void:
	stop()
	var session := GameSession.of(self)
	if session == null or not session.advertise_lan or not session.is_server():
		return
	if session.config.max_players > ServerInfo.MAX_ADVERTISED_PLAYERS:
		push_warning("Not announcing this game on the LAN: max_players %d is above the %d that games list." % [
				session.config.max_players, ServerInfo.MAX_ADVERTISED_PLAYERS])
		return
	_advertiser = ServerAdvertiser.new()
	_advertiser.name = "ServerAdvertiser"
	_advertiser.broadcastPort = session.lan_port
	_advertiser.serverInfo = info_for(session).to_dictionary()
	add_child(_advertiser)


func stop() -> void:
	if _advertiser != null:
		_advertiser.free()
		_advertiser = null


## Brings the announced player count up to date.
func refresh() -> void:
	var session := GameSession.of(self)
	if _advertiser != null and session != null:
		_advertiser.serverInfo = info_for(session).to_dictionary()


## What `session` announces; the ip is left blank, since listeners take it from the packet.
static func info_for(session: GameSession) -> ServerInfo:
	var info := ServerInfo.new()
	info.name = Handshake.sanitize_name(server_name_for(session).left(ServerInfo.MAX_NAME * 4), ServerInfo.MAX_NAME)
	info.port = session.host_port
	info.protocol = session.config.protocol_version
	info.players = session.get_players().size()
	info.max_players = session.config.max_players
	return info


## server_name, else "<host player name>'s game", else on a dedicated server the game's name.
static func server_name_for(session: GameSession) -> String:
	if not session.server_name.strip_edges().is_empty():
		return session.server_name
	if session.player_hosted:
		var host := session.get_player(GameSession.SERVER)
		var host_name := host.player_name if host != null else Handshake.sanitize_name(session.chosen_name())
		return "%s's game" % host_name
	return session.config.game_name
