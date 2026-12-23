class_name LevelEntry
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export_file("*.tscn") var scene_path: String = ""
@export var preview: Texture2D
## Whether the host may pick it from the level list.
@export var selectable: bool = true
