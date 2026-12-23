class_name Level
extends Node

## A level of either dimension: its contents are 2D or 3D nodes, and it names the player scene and
## holds the spawn points its players use.

## The body spawned for each player here; none when null.
@export var player_scene: PackedScene

## Set by the session when it loads the level: the same on every peer, and different for every level
## the session loads, a reload of the same scene included. 0 outside a session.
var serial: int = 0


## The nearest Level above `node`, or null outside one.
static func of(node: Node) -> Level:
	var at := node.get_parent() if node != null else null
	while at != null and not at is Level:
		at = at.get_parent()
	return at as Level


## The serial of the level `node` is in, or 0 outside one. Requests to the server carry it, so one
## made for an earlier level is ignored.
static func serial_of(node: Node) -> int:
	var level := of(node)
	return level.serial if level != null else 0


## The global_transform of SpawnPoints child `index` % count, of whichever dimension the level is, or
## null when there are none.
func spawn_transform(index: int) -> Variant:
	var points := get_node_or_null(^"SpawnPoints")
	if points == null or points.get_child_count() == 0:
		return null
	return points.get_child(posmod(index, points.get_child_count())).get(&"global_transform")


## The level's round rules: its first GameMode child, or null.
func game_mode() -> GameMode:
	for child: Node in get_children():
		if child is GameMode:
			return child
	return null
