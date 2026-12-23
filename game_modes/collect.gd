class_name Collect
extends GameMode

## The example round: coins lie around the level, and the first to target_score coins wins, or the
## leader when the clock runs out; a tied lead is a draw.
##
## A player's own client asks for a coin its body touches, with request_claim(). The server decides:
## the first asker whose body is within coin_reach gets it, and it is gone for everyone until it comes
## back. Coins are the level's nodes in COIN_GROUP, each with a unique `coin_id` and a
## `global_position`, and show themselves taken only from the synced taken_coins.

signal taken_changed

const COIN_GROUP := &"coins"

## 0 or less means no score limit.
@export var target_score: int = 10
## 0 or less means no time limit.
@export var round_seconds: int = 120
## How far from a coin, measured from the body's origin, a claim for it is still taken.
@export var coin_reach: float = 1.5
@export var coin_respawn_seconds: float = 5.0

## Synced from the server at spawn and on change, sorted.
var taken_coins: PackedInt32Array = PackedInt32Array():
	set(value):
		taken_coins = value
		taken_changed.emit()

## Server only, from the round's start.
var _rules: CollectRules = null
var _carry: float = 0.0
var _coins: Dictionary[int, Node] = {}


## The Collect round of the level `node` is in, or null.
static func of(node: Node) -> Collect:
	var at := Level.of(node)
	return at.game_mode() as Collect if at != null else null


## The level's coin with `coin_id`, or null.
func coin(coin_id: int) -> Node:
	if _coins.is_empty() and level() != null:
		for node: Node in level().find_children("*", "", true, false):
			if node.is_in_group(COIN_GROUP):
				_cache_coin(node)
	var found: Node = _coins.get(coin_id)
	return found if is_instance_valid(found) else null


func is_taken(coin_id: int) -> bool:
	return taken_coins.has(coin_id)


## Asks the server for coin `coin_id`, which this peer's own body touches. Only while the round is
## played: after it, the level may be gone before the claim arrives.
func request_claim(coin_id: int) -> void:
	if session() == null or not session().is_active() or level() == null or state != State.PLAYING:
		return
	if session().is_server():
		_on_claim(multiplayer.get_unique_id(), coin_id, level().serial)
	else:
		_claim.rpc_id(GameSession.SERVER, coin_id, level().serial)


@rpc("any_peer", "call_remote", "reliable")
func _claim(coin_id: int, serial: int) -> void:
	if session() != null and session().is_server():
		_on_claim(multiplayer.get_remote_sender_id(), coin_id, serial)


## Server only: a request_claim() from `peer_id`, made while the level of `serial` was loaded.
func _on_claim(peer_id: int, coin_id: int, serial: int) -> void:
	var info := session().get_player(peer_id)
	if info == null or not session().requests.allow(peer_id, Clock.now()):
		return
	if level() == null or level() != session().get_level() or level().serial != serial:
		return
	var sync := PlayerSync.of(session().get_body(peer_id))
	var target := coin(coin_id)
	if sync == null or target == null or _rules == null or state != State.PLAYING:
		return
	# The body as the server last accepted it: on a player host the shown position trails it.
	var from: Variant = sync.authoritative_position()
	var to: Variant = target.get(&"global_position")
	if typeof(from) != typeof(to):
		return
	if not _rules.claim(coin_id, from.distance_to(to), coin_reach, Clock.now()):
		return
	info.score += 1
	taken_coins = _rules.taken()
	_check()


## A coin with no int coin_id is left out; of coins sharing one, the first is kept.
func _cache_coin(node: Node) -> void:
	var coin_id: Variant = node.get(&"coin_id")
	if typeof(coin_id) != TYPE_INT:
		push_warning("Coin %s has no int coin_id; it is left out of the round." % node.get_path())
	elif _coins.has(coin_id):
		push_warning("Coins %s and %s share coin_id %d; only the first can be claimed." % [
				_coins[coin_id].get_path(), node.get_path(), coin_id])
	else:
		_coins[coin_id] = node


func _on_round_started() -> void:
	_rules = CollectRules.new(coin_respawn_seconds)
	taken_coins = PackedInt32Array()
	seconds_left = round_seconds if round_seconds > 0 else NO_CLOCK
	_carry = 0.0


func _tick(delta: float) -> void:
	if not _rules.release_due(Clock.now()).is_empty():
		taken_coins = _rules.taken()
	if not has_clock():
		return
	_carry += delta
	if _carry >= 1.0:
		_carry -= 1.0
		seconds_left -= 1
		_check()


func _check() -> void:
	var current := scores()
	var leader := CollectRules.leader(current)
	var reached := target_score > 0 and leader != 0 and current[leader] >= target_score
	if not reached and seconds_left != 0:
		return
	var winner := session().get_player(leader) if leader != 0 else null
	if winner == null:
		end_round(0, "Draw")
	else:
		end_round(leader, "%s wins" % winner.player_name)
