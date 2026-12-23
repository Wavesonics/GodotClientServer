class_name SpawnSlots
extends RefCounted


## The lowest spawn index not in `used`, so a new body never lands where a living one started while
## free points remain.
static func pick(used: Array[int]) -> int:
	var index := 0
	while index in used:
		index += 1
	return index
