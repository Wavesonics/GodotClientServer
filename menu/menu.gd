class_name Menu
extends Control

## Shown while no session runs: a name, a server address typed or picked from the recent ones, Host
## and Join, and a status line. While a join connects the menu stays up with what it is doing and a
## Cancel; a failed or refused join, or a session that ended, shows why. The name is saved whenever it
## is submitted, loses focus, or a game is hosted or joined. A name given at launch (--player) is the
## one every game uses, so the field then shows it, read-only. Games found on the LAN, and on
## the public list when one is set, are listed with a Join button each (see GameList).

const BAD_ADDRESS_TEXT := "That address does not look right."
const LAUNCH_NAME_TEXT := "Set at launch with --player"

var _session: GameSession = null
## Hosted on, and joined when an address names no port.
var _port: int = 0
var _recent: Array[Button] = []
var _launch_name: String = ""

@onready var _title: Label = %Title
@onready var _name_field: LineEdit = %NameField
@onready var _name_note: Label = %NameNote
@onready var _host_button: Button = %HostButton
@onready var _address_field: LineEdit = %AddressField
@onready var _join_button: Button = %JoinButton
@onready var _recent_list: VBoxContainer = %Recent
@onready var _status: Label = %Status
@onready var _cancel_button: Button = %CancelButton
@onready var _quit_button: Button = %QuitButton
@onready var _game_list: GameList = %GameList


func _ready() -> void:
	_name_field.max_length = Handshake.MAX_NAME_LENGTH
	_address_field.max_length = Address.MAX_LENGTH
	_name_field.text_submitted.connect(_on_name_submitted.unbind(1))
	_name_field.focus_exited.connect(_save_name)
	_address_field.text_submitted.connect(_on_join_pressed.unbind(1))
	_host_button.pressed.connect(_on_host_pressed)
	_join_button.pressed.connect(_on_join_pressed)
	_cancel_button.pressed.connect(_on_cancel_pressed)
	_quit_button.pressed.connect(get_tree().quit)
	for i: int in UserSettings.MAX_RECENT:
		var button := Button.new()
		button.name = "Recent%d" % i
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.flat = true
		button.pressed.connect(_on_recent_pressed.bind(i))
		_recent_list.add_child(button)
		_recent.append(button)


## `port` is hosted on, and joined when an address names none.
func setup(session: GameSession, port: int) -> void:
	_session = session
	_port = port
	_title.text = session.config.game_name
	_launch_name = "" if session.local_player_name.strip_edges().is_empty() else Handshake.sanitize_name(
			session.local_player_name)
	var locked := not _launch_name.is_empty()
	_name_field.text = _launch_name if locked else session.settings.player_name
	_name_field.editable = not locked
	_name_field.focus_mode = Control.FOCUS_NONE if locked else Control.FOCUS_ALL
	_name_note.text = LAUNCH_NAME_TEXT
	_name_note.visible = locked
	if not session.settings.recent_addresses.is_empty():
		_address_field.text = session.settings.recent_addresses[0]
	session.connecting_changed.connect(_show_state.unbind(1))
	session.session_started.connect(_show_state)
	session.session_ended.connect(_show_state.unbind(1))
	_game_list.setup(session)
	_refresh_recent()
	_show_state()


## Shows the menu with why the last session ended, if it did.
func open() -> void:
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_show_state()


func status_text() -> String:
	return _status.text


## A pending join, else nothing while a session runs, else why the last one ended. Host and Join
## wait for both to end: an admitted join is active before session_started hides the menu.
func _show_state() -> void:
	var connecting := _session.is_connecting()
	var busy := connecting or _session.is_active()
	_cancel_button.visible = connecting
	_host_button.disabled = busy
	_join_button.disabled = busy
	if connecting:
		_status.text = _session.connecting_text()
	elif _session.is_active():
		_status.text = ""
	else:
		_status.text = _session.last_end_reason


func _refresh_recent() -> void:
	var addresses := _session.settings.recent_addresses
	for i: int in _recent.size():
		var shown := i < addresses.size()
		_recent[i].visible = shown
		_recent[i].text = addresses[i] if shown else ""


func _on_host_pressed() -> void:
	_save_name()
	_status.text = ""
	_session.switch_to_host(_port)


func _on_join_pressed() -> void:
	if _session.is_connecting():
		return
	var text := _address_field.text.strip_edges()
	var address := Address.parse(text)
	if address == null:
		_status.text = BAD_ADDRESS_TEXT
		return
	_apply_name()
	_address_field.text = text
	_session.settings.remember_address(text)
	_session.settings.save()
	_refresh_recent()
	_session.switch_to_join(address.host, address.port if address.port != 0 else _port, _session.chosen_name())


## A cancelled join leaves no reason to show: the player never left the menu.
func _on_cancel_pressed() -> void:
	_session.leave()
	_status.text = ""


func _on_recent_pressed(index: int) -> void:
	var addresses := _session.settings.recent_addresses
	if index < addresses.size():
		_address_field.text = addresses[index]
		_address_field.caret_column = _address_field.text.length()
		_address_field.grab_focus()


func _on_name_submitted() -> void:
	_save_name()
	_address_field.grab_focus()


func _save_name() -> void:
	if _apply_name():
		_session.settings.save()


## Puts the cleaned name in the settings and the field; true when the settings changed. Never with a
## launch name.
func _apply_name() -> bool:
	if not _launch_name.is_empty() or _session == null:
		return false
	var cleaned := UserSettings.clean_name(_name_field.text)
	if _name_field.text != cleaned:
		_name_field.text = cleaned
	if cleaned == _session.settings.player_name:
		return false
	_session.settings.player_name = cleaned
	return true
