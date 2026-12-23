class_name GameConfig
extends Resource

const DEFAULT_PATH := "res://config/game_config.tres"

@export var game_name: String = "Client Server Template"
@export var protocol_version: int = 1
@export var default_port: int = 31000
@export var max_players: int = 8
## Public server list endpoint. Blank hides the public list.
@export var repository_url: String = ""
@export var level_registry: String = "res://game_3d/level_registry.tres"


static func load_default() -> GameConfig:
	return load(DEFAULT_PATH) as GameConfig
