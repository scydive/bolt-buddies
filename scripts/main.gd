extends Node3D
## The main scene: the test world, the menu, and player spawning.
##
## The host spawns one Player node per connected peer under $Players.
## The MultiplayerSpawner copies those nodes to every other machine
## automatically (and removes them when the host removes them).
##
## Command-line shortcuts for testing (after "--" when launching Godot):
##   --host             host right away
##   --join <address>   join right away (e.g. --join 127.0.0.1)
##   --name <name>      player name

const PLAYER_SCENE := preload("res://scenes/player.tscn")

@onready var players: Node3D = $Players
@onready var menu: Control = $UI/Menu
@onready var hud_label: Label = $UI/HUD
@onready var area_label: Label = $UI/AreaLabel
@onready var banner: Label = $UI/Banner

var _banner_left := 0.0
var _results: ResultsScreen


func _ready() -> void:
	menu.host_pressed.connect(_host)
	menu.join_pressed.connect(_join)
	Network.player_joined.connect(_spawn_player)
	Network.player_left.connect(_remove_player)
	Network.connection_succeeded.connect(_on_connection_succeeded)
	Network.connection_failed.connect(_on_connection_lost)
	Network.server_disconnected.connect(_on_connection_lost.bind("The host left the game."))

	menu.set_status(Network.last_message)
	Network.last_message = ""
	hud_label.hide()
	area_label.hide()
	banner.hide()
	_results = ResultsScreen.new()
	$UI.add_child(_results)
	$UI.move_child(_results, menu.get_index()) # Under the menu.
	var level := _level()
	if level:
		level.announced.connect(_show_banner)
		level.finished.connect(_on_level_finished)
		level.restarted.connect(_results.hide)
		_results.drive_again_pressed.connect(level.restart)
	_handle_command_line()


func _process(delta: float) -> void:
	_banner_left -= delta
	banner.visible = _banner_left > 0.0
	if area_label.visible:
		var level := _level()
		area_label.text = level.status_text() if level else ""
	if hud_label.visible:
		var role := "Host" if multiplayer.is_server() else "Client"
		hud_label.text = "%s  |  Players: %d  |  Bank: $%d  |  WASD move/drive  Space jump/brake  Shift boost  |  E grab/drive/buy  LMB place/throw  RMB take  Q rotate  |  R flip  T regroup" \
				% [role, players.get_child_count(), Progress.bank]


func _host(port: int) -> void:
	var err := Network.host_game(port)
	if err != OK:
		menu.set_status("Could not host on port %d: %s" % [port, error_string(err)])
		return
	_enter_game()
	_spawn_player(multiplayer.get_unique_id())


func _join(address: String, port: int) -> void:
	var err := Network.join_game(address, port)
	if err != OK:
		menu.set_status("Could not start connecting: %s" % error_string(err))
		return
	menu.set_status("Connecting to %s:%d ..." % [address, port])
	menu.set_busy(true)


func _on_connection_succeeded() -> void:
	_enter_game()


func _on_connection_lost(reason: String) -> void:
	# Simplest reliable cleanup: reload the whole scene and show the menu again.
	Network.last_message = reason
	get_tree().reload_current_scene()


func _enter_game() -> void:
	menu.hide()
	hud_label.show()
	area_label.show()


func _input(event: InputEvent) -> void:
	# Tab: show or hide the results again after finishing.
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_TAB:
		var level := _level()
		if level and level.done and not menu.visible:
			if _results.visible:
				_results.hide()
			else:
				_on_level_finished(level.last_results)
			get_viewport().set_input_as_handled()


func _level() -> Level:
	return get_tree().get_first_node_in_group("levels") as Level


func _show_banner(text: String, seconds: float) -> void:
	banner.text = text
	_banner_left = seconds


func _on_level_finished(results: Dictionary) -> void:
	if menu.visible:
		return
	_results.show_results(_level().level_name, results, multiplayer.is_server())
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE # To click the buttons.


# --- Host only --------------------------------------------------------------

func _spawn_player(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	var player := PLAYER_SCENE.instantiate()
	player.name = str(peer_id) # The name decides who controls it. See player.gd.
	players.add_child(player, true)
	print("[host] spawned player %d" % peer_id)


func _remove_player(peer_id: int) -> void:
	var player := players.get_node_or_null(str(peer_id))
	if player:
		player.queue_free()
		print("[host] removed player %d" % peer_id)


# --- Testing helpers --------------------------------------------------------

func _handle_command_line() -> void:
	var args := OS.get_cmdline_user_args()
	var name_index := args.find("--name")
	if name_index != -1 and name_index + 1 < args.size():
		Network.player_name = args[name_index + 1]
	if "--host" in args:
		_host(Network.DEFAULT_PORT)
	var join_index := args.find("--join")
	if join_index != -1:
		var address := args[join_index + 1] if join_index + 1 < args.size() else "127.0.0.1"
		_join(address, Network.DEFAULT_PORT)
