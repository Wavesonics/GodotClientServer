class_name TextFocus
extends RefCounted
## Whether a text field has keyboard focus, so game input can stand down while the player types.


static func active(viewport: Viewport) -> bool:
	var focus := viewport.gui_get_focus_owner() if viewport != null else null
	return focus is LineEdit or focus is TextEdit
