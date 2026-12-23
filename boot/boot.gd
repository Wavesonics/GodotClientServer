extends CanvasLayer

## Starts what the launch arguments ask for: a dedicated server for --server or in a build with the
## dedicated_server feature tag, a hosted or joined game for --host or --join, else the menu. A
## windowed player sees the menu while no session runs and the HUD while one does. A CanvasLayer, so
## a 2D level's camera never moves them.

@onready var _menu: Menu = $Menu
@onready var _hud: Hud = $Hud


func _ready() -> void:
	var args := LaunchArgs.parse(OS.get_cmdline_user_args(), OS.has_feature("dedicated_server"))
	var headless := DisplayServer.get_name() == "headless"
	# Never on a headless run, so tests and servers leave the player's file alone.
	if not headless:
		Session.settings = UserSettings.load_from(UserSettings.PATH)
	apply_args(Session, args)
	var port := port_for(Session, args)
	_menu.setup(Session, port)
	_hud.setup(Session)
	Session.menu_requested.connect(_show_menu)
	Session.session_started.connect(_on_session_started)
	Session.session_ended.connect(_on_session_ended.unbind(1))
	match args.mode:
		LaunchArgs.Mode.SERVER:
			_serve(port)
		LaunchArgs.Mode.HOST:
			_menu.show()
			if Session.switch_to_host(port) != OK:
				printerr("Could not host on port %d." % port)
		LaunchArgs.Mode.JOIN:
			_menu.show()
			var err := Session.switch_to_join(args.address, port, Session.chosen_name())
			if err != OK:
				printerr("Could not join %s:%d: %s" % [args.address, port, error_string(err)])
		LaunchArgs.Mode.MENU:
			if headless:
				push_warning("Nothing starts headless without --server, --host or --join=<address> after a -- "
						+ "separator, for example: godot --headless --path . -- --server.")
			_show_menu()


## The session values the launch arguments set; --player becomes the launch name chosen_name() prefers.
## A server has no menu to return to.
static func apply_args(session: GameSession, args: LaunchArgs) -> void:
	session.start_level = args.level
	session.local_player_name = args.player_name
	session.server_name = args.server_name
	session.advertise_lan = args.lan
	session.list_publicly = args.is_public
	session.returns_to_menu = args.mode != LaunchArgs.Mode.SERVER
	if args.max_players > 0:
		var config := session.config.duplicate() as GameConfig
		config.max_players = args.max_players
		session.config = config


## The port to host on, or to join when the address names none.
static func port_for(session: GameSession, args: LaunchArgs) -> int:
	return args.port if args.port > 0 else session.config.default_port


func _serve(port: int) -> void:
	var err := Session.host(port, true)
	if err != OK:
		printerr("Could not host on port %d: %s" % [port, error_string(err)])
		get_tree().quit(1)
		return
	print("Listening on port %d, level '%s'." % [port, Session.current_level_id()])
	Session.player_joined.connect(func(info: PlayerInfo) -> void: print("Player joined: %s (peer %d)." % [info.player_name, info.peer_id]))
	Session.player_left.connect(func(peer_id: int) -> void: print("Player left: peer %d." % peer_id))


func _show_menu() -> void:
	_hud.hide()
	_menu.open()


func _on_session_started() -> void:
	if Session.is_dedicated():
		return
	_menu.hide()
	_hud.show()


func _on_session_ended() -> void:
	_hud.hide()
