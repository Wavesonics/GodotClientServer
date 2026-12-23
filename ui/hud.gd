class_name Hud
extends Control

## Shown during a session: the level, the roster with each player's score and the host marked, Leave,
## and for the host a list of the selectable levels with Start. The Round area at the top holds a
## round's clock and result.
##
## Chat sits at the bottom left: the chat action (Enter) opens the input, Enter again sends, Escape
## cancels. Messages are shown as plain text.
##
## Only the buttons take clicks, so a click anywhere else reaches the game. They never take focus,
## or the jump key would press whichever was clicked last.

const HOST_MARK := " (host)"
const CHAT_LINES := 8

var _session: GameSession = null
var _chat_lines: PackedStringArray = []

@onready var _level_name: Label = %LevelName
@onready var _roster: Label = %Roster
@onready var _host_controls: Control = %HostControls
@onready var _level_picker: OptionButton = %LevelPicker
@onready var _start_button: Button = %StartButton
@onready var _leave_button: Button = %LeaveButton
@onready var _clock: Label = %Clock
@onready var _result: Label = %Result
@onready var _chat_log: Label = %ChatLog
@onready var _chat_input: LineEdit = %ChatInput


func _ready() -> void:
	_start_button.pressed.connect(_on_start_pressed)
	_leave_button.pressed.connect(_on_leave_pressed)
	_chat_input.text_submitted.connect(_on_chat_submitted)
	_chat_input.gui_input.connect(_on_chat_input_event)


func setup(session: GameSession) -> void:
	_session = session
	(session.get_node("Chat") as Chat).received.connect(_on_chat_received)
	session.session_ended.connect(_on_session_ended.unbind(1))
	_level_picker.clear()
	for entry: LevelEntry in session.level_registry.selectable():
		_level_picker.add_item(_display_name(entry))
		_level_picker.set_item_metadata(_level_picker.item_count - 1, entry.id)


## Names, host, scores and the round's clock and result change through sync with no signal, so they
## are read every frame.
func _process(_delta: float) -> void:
	if not visible or _session == null or not _session.is_active():
		return
	var level_text := ""
	var entry := _session.level_registry.find(_session.current_level_id())
	if entry != null:
		level_text = _display_name(entry)
	_set_text(_level_name, level_text)
	_set_text(_roster, roster_text(_session.get_players()))
	var level := _session.get_level()
	var mode := level.game_mode() if level != null else null
	_set_text(_clock, clock_text(mode.seconds_left) if mode != null and mode.has_clock() else "")
	_set_text(_result, mode.result_text if mode != null and mode.state == GameMode.State.ENDED else "")
	_host_controls.visible = (_level_picker.item_count > 0
			and _session.host_peer_id() == _session.multiplayer.get_unique_id())


func _unhandled_input(event: InputEvent) -> void:
	if visible and _session != null and _session.is_active() and event.is_action_pressed(&"chat"):
		_chat_input.show()
		_chat_input.grab_focus()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().set_input_as_handled()


## One line per player: name, the host mark, score.
static func roster_text(players: Array[PlayerInfo]) -> String:
	var lines: PackedStringArray = []
	for info: PlayerInfo in players:
		lines.append("%s%s   %d" % [info.player_name, HOST_MARK if info.is_host else "", info.score])
	return "\n".join(lines)


## Whole seconds as m:ss.
static func clock_text(seconds: int) -> String:
	return "%d:%02d" % [floori(seconds / 60.0), seconds % 60]


static func _display_name(entry: LevelEntry) -> String:
	return entry.display_name if not entry.display_name.is_empty() else String(entry.id)


static func _set_text(label: Label, text: String) -> void:
	if label.text != text:
		label.text = text


func _on_start_pressed() -> void:
	var index := _level_picker.selected
	if index >= 0:
		_session.request_level(_level_picker.get_item_metadata(index))


func _on_leave_pressed() -> void:
	_session.leave()


func _on_chat_received(_peer_id: int, player_name: String, text: String) -> void:
	_chat_lines.append("%s: %s" % [player_name, text])
	if _chat_lines.size() > CHAT_LINES:
		_chat_lines.remove_at(0)
	_chat_log.text = "\n".join(_chat_lines)


func _on_chat_submitted(text: String) -> void:
	(_session.get_node("Chat") as Chat).send(text)
	_close_chat()


func _on_chat_input_event(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_close_chat()
		get_viewport().set_input_as_handled()


## The next session's chat starts empty.
func _on_session_ended() -> void:
	_chat_lines.clear()
	_chat_log.text = ""
	_close_chat()


func _close_chat() -> void:
	_chat_input.clear()
	_chat_input.release_focus()
	_chat_input.hide()
