class_name Coin3D
extends Area3D

## A coin of the Collect round, shown while the round's synced taken_coins leaves it out. When this
## peer's own body touches it, it asks the server for it, and asks again every CLAIM_RETRY while the
## body stays on it and it is shown: the server measures from the last state it accepted, which can
## be a send interval behind the touch.

const CLAIM_RETRY := 0.2

## Unique within its level.
@export var coin_id: int = 0

var _collect: Collect = null
var _local_body: Node = null
var _since_claim: float = 0.0


func _ready() -> void:
	_collect = Collect.of(self)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	if _collect != null:
		_collect.taken_changed.connect(_refresh)
	_refresh()


func _physics_process(delta: float) -> void:
	if _local_body == null or not visible:
		return
	_since_claim += delta
	if _since_claim >= CLAIM_RETRY:
		_claim()


func _refresh() -> void:
	visible = _collect != null and not _collect.is_taken(coin_id)


func _claim() -> void:
	_since_claim = 0.0
	_collect.request_claim(coin_id)


func _on_body_entered(body: Node) -> void:
	var sync := PlayerSync.of(body)
	if _collect == null or sync == null or not sync.is_local():
		return
	_local_body = body
	if visible:
		_claim()


func _on_body_exited(body: Node) -> void:
	if body == _local_body:
		_local_body = null
