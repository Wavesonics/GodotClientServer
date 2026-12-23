class_name CollectRules
extends RefCounted

## The Collect round's coin rules, with no network or nodes: who gets a coin, when it comes back, and
## who leads.

var _respawn_seconds: float
## Coin id to the time it comes back.
var _taken: Dictionary[int, float] = {}


func _init(respawn_seconds: float) -> void:
	_respawn_seconds = respawn_seconds


## False when the coin is taken or `distance` is beyond `reach`; true marks it taken until
## `now` + the respawn time. Claims are decided one at a time, so of two at once the first wins.
func claim(coin_id: int, distance: float, reach: float, now: float) -> bool:
	if _taken.has(coin_id) or distance > reach:
		return false
	_taken[coin_id] = now + _respawn_seconds
	return true


## Frees and returns the coins due back by `now`.
func release_due(now: float) -> Array[int]:
	var due: Array[int] = []
	for coin_id: int in _taken:
		if _taken[coin_id] <= now:
			due.append(coin_id)
	for coin_id: int in due:
		_taken.erase(coin_id)
	return due


## The taken coins, sorted.
func taken() -> PackedInt32Array:
	var ids := PackedInt32Array(_taken.keys())
	ids.sort()
	return ids


## The peer with the single highest score; 0 when there are none or the lead is tied.
static func leader(scores: Dictionary[int, int]) -> int:
	var best_peer := 0
	var best_score := 0
	var tied := false
	for peer: int in scores:
		var score: int = scores[peer]
		if best_peer == 0 or score > best_score:
			best_peer = peer
			best_score = score
			tied = false
		elif score == best_score:
			tied = true
	return 0 if tied else best_peer
