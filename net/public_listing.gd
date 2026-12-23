class_name PublicListing
extends Node

## Lists the session's game on the public server list (the repository at config.repository_url)
## while it hosts with list_publicly set, kept up to date as players join and leave, and takes
## it off when the session ends. It sends what the LAN announcement says (LanAdvert.info_for) and
## nothing about the players. With a blank or unusable url nothing is sent. A game for more than
## ServerInfo.MAX_ADVERTISED_PLAYERS players is not listed, since every browser would refuse it.

var _client: ServerRepositoryClient = null


## The repository client, made by the first start() that lists the game, else null.
func client() -> ServerRepositoryClient:
	return _client


func start() -> void:
	stop()
	var session := GameSession.of(self)
	if session == null or not session.list_publicly or not session.is_server():
		return
	if not ServerRepositoryClient.is_usable_url(session.config.repository_url):
		return
	if session.config.max_players > ServerInfo.MAX_ADVERTISED_PLAYERS:
		push_warning("Not listing this game publicly: max_players %d is above the %d that games list." % [
				session.config.max_players, ServerInfo.MAX_ADVERTISED_PLAYERS])
		return
	if _client == null:
		_client = ServerRepositoryClient.new()
		_client.name = "RepositoryClient"
		add_child(_client)
	_client.url = session.config.repository_url
	_client.register(LanAdvert.info_for(session).to_dictionary())


## Sends the unregister and does not wait for it: the client stays, so the request finishes.
func stop() -> void:
	if _client != null:
		_client.unregister()


## Brings the listed player count up to date.
func refresh() -> void:
	var session := GameSession.of(self)
	if _client != null and session != null:
		_client.update(LanAdvert.info_for(session).to_dictionary())
