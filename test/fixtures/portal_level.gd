extends Level

## Sends the server to `target` when a body falls into the Portal area, as a level portal would.

@export var target: StringName = &"lobby"


func _ready() -> void:
	($Portal as Area3D).body_entered.connect(_on_portal_body_entered)


func _on_portal_body_entered(_body: Node3D) -> void:
	var session := GameSession.of(self)
	if session != null:
		session.change_level(target)
