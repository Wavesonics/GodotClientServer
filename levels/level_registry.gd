class_name LevelRegistry
extends Resource

## The levels a session can load. The first entry is the default.

@export var entries: Array[LevelEntry] = []


func find(id: StringName) -> LevelEntry:
	for entry: LevelEntry in entries:
		if entry.id == id:
			return entry
	return null


func selectable() -> Array[LevelEntry]:
	var result: Array[LevelEntry] = []
	for entry: LevelEntry in entries:
		if entry.selectable:
			result.append(entry)
	return result


func default_id() -> StringName:
	return entries[0].id if not entries.is_empty() else &""


## The registry at `path`, or an empty one, with an error, when there is none there.
static func load_from(path: String) -> LevelRegistry:
	var registry: LevelRegistry = null
	if ResourceLoader.exists(path):
		registry = load(path) as LevelRegistry
	if registry == null:
		push_error("No level registry at %s." % path)
		return LevelRegistry.new()
	return registry
