extends GameMode

## Counts its hook calls, for game_mode_test.gd.

var round_started_calls: int = 0
var player_joined_calls: int = 0
var player_left_calls: int = 0
var tick_calls: int = 0


func _on_round_started() -> void:
	round_started_calls += 1


func _on_player_joined(_info: PlayerInfo) -> void:
	player_joined_calls += 1


func _on_player_left(_peer_id: int) -> void:
	player_left_calls += 1


func _tick(_delta: float) -> void:
	tick_calls += 1
