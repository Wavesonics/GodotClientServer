class_name GameList
extends VBoxContainer

## The games the menu offers to join, one row each with a Join button: those heard on the LAN
## (LanBrowser) and, when config.repository_url is set, those on the public list, fetched every
## public_refresh_seconds (see ServerList for the order). Each row shows the game's name, where it
## was found ("LAN" or "Public"), its players and, when it cannot be joined, why; its button is
## disabled then, and while a join is pending. It listens and fetches only while shown, and the LAN
## search only when the session advertises on the LAN.
##
## Public entries are untrusted: each needs a literal IP address, so a Join never looks up a name
## the repository chose, that is not loopback, unspecified or broadcast (ServerInfo.may_list_publicly),
## and goes through ServerInfo.parse; the invalid ones are dropped. The public rows are kept through
## one failed fetch and emptied by a second.

const LOOKING_TEXT := "Looking for games on your network"
## Shown in place of LOOKING_TEXT once the list has listened for NOTHING_FOUND_SECONDS with no game
## shown: a network that filters broadcasts never shows one, and joining by address works.
const NOTHING_FOUND_TEXT := "No LAN games found. Join by address."
const NOTHING_FOUND_SECONDS := 5.0
const LAN_OFF_TEXT := "LAN search is off"
const PUBLIC_LOOKING_TEXT := "Looking for public games"
const PORT_IN_USE_TEXT := "Another game on this computer is already listening"
const FULL_TEXT := "Full"
const LAN_TEXT := "LAN"
const PUBLIC_TEXT := "Public"
const OTHER_VERSION_TEXT := "Other version"
const PUBLIC_DETAIL_COLOR := Color(1.0, 0.8, 0.45)
const PUBLIC_REFRESH_SECONDS := 10.0
## The longest textual IPv6 address; a longer public ip is dropped before it is parsed.
const MAX_PUBLIC_IP_LENGTH := 45
## Public entries past this many in one answer are not parsed.
const MAX_PUBLIC_ENTRIES := 200

var public_refresh_seconds: float = PUBLIC_REFRESH_SECONDS
var nothing_found_seconds: float = NOTHING_FOUND_SECONDS

var _session: GameSession = null
var _servers: ServerList = ServerList.new()
var _browser: LanBrowser = null
var _repository: ServerRepositoryClient = null
var _all: Array[ServerInfo] = []
var _rows: Array[HBoxContainer] = []
## Clock.now() of the last public fetch.
var _fetched_at: float = 0.0
## Public fetches failed in a row.
var _public_failures: int = 0
## Clock.now() when the browser last started listening, or -1 while it is not.
var _looking_since: float = -1.0
## Clock.now() when the last game left the list, or -1 if none ever showed.
var _empty_since: float = -1.0
var _status: Label = null
var _rows_box: VBoxContainer = null


func _init() -> void:
	_status = Label.new()
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.custom_minimum_size = Vector2(0, 240)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_rows_box = VBoxContainer.new()
	_rows_box.name = "Rows"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows_box)
	visibility_changed.connect(_sync_listening)


func setup(session: GameSession) -> void:
	_session = session
	session.connecting_changed.connect(_show_rows.unbind(1))
	_sync_listening()
	_show_rows()


func _process(_delta: float) -> void:
	if _repository != null and Clock.now() - _fetched_at >= public_refresh_seconds:
		_fetch_public()
	if _browser != null and not _browser.is_listening():
		_looking_since = -1.0
	elif _browser != null and _looking_since < 0.0:
		_looking_since = Clock.now()
	if _all.is_empty() and _status.text != _idle_text():
		_status.text = _idle_text()


func status_text() -> String:
	return _status.text


## The names shown, top to bottom.
func shown_names() -> Array[String]:
	var names: Array[String] = []
	for row: HBoxContainer in _rows:
		names.append((row.get_node("Name") as Label).text)
	return names


## The players and, when it cannot be joined, why, on row `index`.
func row_detail(index: int) -> String:
	return (_rows[index].get_node("Detail") as Label).text


func row_button(index: int) -> Button:
	return _rows[index].get_node("Join") as Button


## Why `info` cannot be joined, or "" when it can.
func refusal(info: ServerInfo) -> String:
	if not ServerList.compatible(info, _own_protocol()):
		return OTHER_VERSION_TEXT
	if ServerList.is_full(info):
		return FULL_TEXT
	return ""


func _own_protocol() -> int:
	return _session.config.protocol_version if _session != null else GameConfig.new().protocol_version


## Starts or stops the LAN search and the public fetches to match whether the list is shown.
func _sync_listening() -> void:
	if _session == null:
		return
	var shown := is_visible_in_tree()
	if shown and _browser == null and _session.advertise_lan:
		_browser = LanBrowser.new()
		_browser.name = "LanBrowser"
		_browser.listen_port = _session.lan_port
		_browser.changed.connect(_on_lan_changed)
		add_child(_browser)
	elif not shown and _browser != null:
		_browser.free()
		_browser = null
		_looking_since = -1.0
		_servers.set_lan([] as Array[ServerInfo])
	if shown and _repository == null and ServerRepositoryClient.is_usable_url(_session.config.repository_url):
		_repository = ServerRepositoryClient.new()
		_repository.name = "RepositoryClient"
		_repository.url = _session.config.repository_url
		_repository.servers_received.connect(_on_public_received)
		_repository.failed.connect(_on_public_failed.unbind(1))
		add_child(_repository)
		_fetch_public()
	elif not shown and _repository != null:
		_repository.free()
		_repository = null
		_public_failures = 0
		_servers.set_public([] as Array[ServerInfo])
	if not shown:
		_all.clear()
		_show_rows()
	set_process(shown)


func _show_rows() -> void:
	if _session == null:
		return
	var rows := _servers.rows(_own_protocol())
	if rows.is_empty() and not _all.is_empty():
		_empty_since = Clock.now()
	_all = rows
	for row: HBoxContainer in _rows:
		_rows_box.remove_child(row)
		row.queue_free()
	_rows.clear()
	for info: ServerInfo in _all:
		_make_row(info)
	if _all.is_empty():
		_status.text = _idle_text()
	else:
		_status.text = "%d %s found." % [_all.size(), "game" if _all.size() == 1 else "games"]


func _make_row(info: ServerInfo) -> void:
	var row := HBoxContainer.new()
	row.name = "Row%d" % _rows.size()
	var name_label := Label.new()
	name_label.name = "Name"
	name_label.text = Handshake.sanitize_name(info.name.left(ServerInfo.MAX_NAME * 4), ServerInfo.MAX_NAME)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	row.add_child(name_label)
	var why := refusal(info)
	var detail := Label.new()
	detail.name = "Detail"
	detail.text = "%s  %d/%d" % [PUBLIC_TEXT if info.is_public else LAN_TEXT, info.players, info.max_players] \
			+ ("  " + why if not why.is_empty() else "")
	if info.is_public:
		detail.modulate = PUBLIC_DETAIL_COLOR
	row.add_child(detail)
	var join := Button.new()
	join.name = "Join"
	join.text = "Join"
	join.disabled = not why.is_empty() or _session.is_connecting()
	join.pressed.connect(_on_join_pressed.bind(info.key()))
	row.add_child(join)
	_rows_box.add_child(row)
	_rows.append(row)


## What the status line says with no games to show.
func _idle_text() -> String:
	if _browser == null:
		return PUBLIC_LOOKING_TEXT if _repository != null else LAN_OFF_TEXT
	if not _browser.is_listening():
		return PORT_IN_USE_TEXT
	var since := maxf(_looking_since, _empty_since)
	var heard_nothing := _looking_since >= 0.0 and Clock.now() - since >= nothing_found_seconds
	return NOTHING_FOUND_TEXT if heard_nothing else LOOKING_TEXT


## Joins the game `key` names, if it is still listed and joinable.
func _on_join_pressed(key: String) -> void:
	if _session.is_connecting():
		return
	for info: ServerInfo in _all:
		if info.key() == key:
			if refusal(info).is_empty():
				_session.settings.remember_address(info.address_text())
				_session.settings.save()
				_session.switch_to_join(info.ip, info.port, _session.chosen_name())
			return


func _on_lan_changed() -> void:
	_servers.set_lan(_browser.servers())
	_show_rows()


func _fetch_public() -> void:
	_fetched_at = Clock.now()
	_repository.fetch()


func _on_public_received(servers: Array) -> void:
	var infos: Array[ServerInfo] = []
	for raw: Variant in servers.slice(0, MAX_PUBLIC_ENTRIES):
		var ip: Variant = (raw as Dictionary).get("ip") if raw is Dictionary else null
		if not ip is String or (ip as String).length() > MAX_PUBLIC_IP_LENGTH or not ServerInfo.may_list_publicly(ip):
			continue
		var info := ServerInfo.parse(raw, ip)
		if info != null:
			info.is_public = true
			infos.append(info)
	_public_failures = 0
	_servers.set_public(infos)
	_show_rows()


func _on_public_failed() -> void:
	_public_failures += 1
	if _public_failures < 2:
		return
	_servers.set_public([] as Array[ServerInfo])
	_show_rows()
