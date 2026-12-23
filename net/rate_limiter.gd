class_name RateLimiter
extends RefCounted

## A token bucket per key. A new key starts with a full bucket.

var _per_second: float
var _burst: int
var _tokens: Dictionary[int, float] = {}
var _last: Dictionary[int, float] = {}


func _init(per_second: float, burst: int) -> void:
	_per_second = per_second
	_burst = burst


func allow(key: int, now: float) -> bool:
	var tokens: float = _tokens.get(key, float(_burst))
	var last: float = _last.get(key, now)
	# A clock that goes backwards refills nothing.
	if now > last:
		tokens = minf(float(_burst), tokens + (now - last) * _per_second)
		last = now
	_last[key] = last
	if tokens < 1.0:
		_tokens[key] = tokens
		return false
	_tokens[key] = tokens - 1.0
	return true


func forget(key: int) -> void:
	_tokens.erase(key)
	_last.erase(key)
