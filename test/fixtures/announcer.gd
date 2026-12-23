class_name TestAnnouncer
extends Node

## A level object that tells every client something on the reliable channel, as a door or a coin would.

signal shown(peer_id: int)


@rpc("authority", "call_remote", "reliable")
func announce(peer_id: int) -> void:
	shown.emit(peer_id)
