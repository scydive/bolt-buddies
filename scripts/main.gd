class_name Main
extends Node3D
## The main scene: the garage, the menu, loading the level, and player spawning.
##
## The garage (part bins, the vehicle, where everyone spawns) is always here:
## it's the crew's hub. The level is a separate scene (see LEVELS), picked at
## the mission board in the garage (MissionBoard); hosting starts with the
## first mission the crew hasn't done yet.
## It's added as "Level", with its far end pointing away from the garage
## (-Z): every level's start connects to the garage's edge at z = LEVEL_OFFSET.
## Joining players load whatever the host is playing.
##
## The host spawns one Player node per connected peer under $Players.
## The MultiplayerSpawner copies those nodes to every other machine
## automatically (and removes them when the host removes them).
##
## Command-line shortcuts for testing (after "--" when launching Godot):
##   --host             host right away
##   --join <address>   join right away (e.g. --join 127.0.0.1)
##   --name <name>      player name
##   --level <id>       which level to host (see LEVELS), e.g. --level test
##   --link-id <n>      play over the local UDP test link (stands in for
##                      Steam) as account <n>, together with one of:
##   --link-host        host on the test link
##   --link-join <n>    join the test-link host with account <n>
##   --link-loss <0..1> drop this share of unreliable test-link packets
##   --no-steam         don't start Steam even if the addon is installed

const PLAYER_SCENE := preload("res://scenes/player.tscn")
## The levels, in menu order. The first one is the default.
## Each unlocks when the one before it is done (see mission_unlocked).
const LEVELS: Array[Dictionary] = [
	{id = "meadow", name = "Level 1: Meadow Run", scene = "res://scenes/level_1.tscn",
			blurb = "Rolling green hills, a lake and a few jumps. Learn the ropes and bring the loot home."},
	{id = "canyon", name = "Level 2: Dusty Canyon", scene = "res://scenes/level_2.tscn",
			blurb = "Soft sand, rocky ledges and tall mesas. Big wheels help; so does a winch."},
	{id = "test", name = "Test Route", scene = "res://scenes/test_route.tscn",
			blurb = "A short practice track with one jump. Always open."},
]
## The shop counters, in the yard's market (HubYard.MARKET_SPOTS, in this order).
const SHOP_ORDER := [ShopStand.Kind.PARTS, ShopStand.Kind.ITEMS, ShopStand.Kind.WARDROBE]
## Where levels are put, so their start (local z = 0) is at the garage's edge.
const LEVEL_OFFSET := Vector3(0, 0, -70)

## Which of LEVELS is loaded, or -1.
var level_index := -1

@onready var players: Node3D = $Players
@onready var menu: Control = $UI/Menu
@onready var hud_label: Label = $UI/HUD
@onready var area_label: Label = $UI/AreaLabel
@onready var banner: Label = $UI/Banner

var _banner_left := 0.0
var _menu_time := 0.0
var _controls: ControlsPanel
## Keeps the UDP test link alive while it's in use.
var _test_link: UdpLink
var _results: ResultsScreen
var _pause: PauseMenu
var _build: BuildMode
var _board: MissionBoard
var _missions: MissionScreen
var _shop: ShopScreen
## Where the vehicle stands in the garage (as placed in the scene).
var _garage_spot := Transform3D()
## Which mission to host with (from the command line), or -1 for the default.
var _start_mission := -1


func _ready() -> void:
	menu.host_pressed.connect(_host)
	menu.join_pressed.connect(_join)
	menu.steam_host_pressed.connect(_host_steam)
	SteamLink.lobby_ready.connect(_on_lobby_ready)
	SteamLink.lobby_failed.connect(_on_lobby_failed)
	SteamLink.invite_accepted.connect(_on_invite_accepted)
	_garage_spot = ($Vehicle as Node3D).global_transform
	var yard := HubYard.new()
	yard.name = "Yard"
	add_child(yard)
	$MenuCamera.look_at_from_position(HubYard.MENU_VIEW_FROM, HubYard.MENU_VIEW_AT)
	_board = MissionBoard.new()
	_board.name = "MissionBoard"
	_board.position = HubYard.BOARD_SPOT
	add_child(_board)
	_board.look_at(HubYard.BOARD_FACES, Vector3.UP, true) # Its face (+Z) that way.
	var stands: Array[ShopStand] = []
	for i in SHOP_ORDER.size():
		var stand := ShopStand.new()
		stand.kind = SHOP_ORDER[i]
		stand.name = "Shop" + ShopStand.TITLES[stand.kind].capitalize()
		var spot: Vector3 = HubYard.MARKET_SPOTS[i]
		stand.position = spot
		add_child(stand)
		stand.look_at(Vector3(0, 0, spot.z), Vector3.UP, true) # Facing the shed.
		stands.append(stand)
	# First: tell a joining player which level to load, before anything in the
	# level sends them messages.
	Network.player_joined.connect(_send_level)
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
	_results.drive_again_pressed.connect(func() -> void:
		if _level():
			_level().restart())
	_build = BuildMode.new()
	$UI.add_child(_build)
	_missions = MissionScreen.new()
	$UI.add_child(_missions)
	_missions.mission_picked.connect(request_mission)
	_board.opened.connect(_missions.open_screen)
	_shop = ShopScreen.new()
	$UI.add_child(_shop)
	for stand in stands:
		stand.opened.connect(_shop.open_screen.bind(stand.kind))
	Progress.item_bought.connect(func(id: String) -> void:
		_show_banner("The crew bought %s!" % ShopCatalog.ITEMS[id].name, 3.0)
		Sfx.play_ui("chime", -2.0))
	_controls = ControlsPanel.new()
	$UI.add_child(_controls)
	_controls.hide()
	_pause = PauseMenu.new()
	$UI.add_child(_pause) # On top of everything.
	_pause.leave_pressed.connect(_leave_game)
	_pause.closed.connect(func() -> void:
		if _results.visible or _build.active:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE) # Still clicking buttons there.
	Settings.menu_open = false
	_results.next_level_pressed.connect(func() -> void: _go_to_level(_next_level_index()))
	_results.garage_pressed.connect(_back_to_garage)
	_handle_command_line()
	# Started by Steam to join a friend, or accepted an invite mid-game.
	var lobby := SteamLink.take_launch_lobby()
	if Network.pending_lobby != 0:
		lobby = Network.pending_lobby
		Network.pending_lobby = 0
	if lobby != 0:
		_join_lobby(lobby)


func _process(delta: float) -> void:
	if menu.visible: # The menu's camera drifts slowly around the yard.
		_menu_time += delta
		var drift := Vector3(sin(_menu_time * 0.07) * 6.0, sin(_menu_time * 0.11) * 0.8, cos(_menu_time * 0.07) * 1.5 - 1.5)
		$MenuCamera.look_at_from_position(HubYard.MENU_VIEW_FROM + drift, HubYard.MENU_VIEW_AT)
	_banner_left -= minf(delta, 0.1) # A loading hitch shouldn't eat the whole banner.
	banner.visible = _banner_left > 0.0
	if area_label.visible:
		var level := _level()
		area_label.text = level.status_text() if level else ""
	hud_label.visible = not menu.visible and not _build.active
	area_label.visible = hud_label.visible
	_controls.visible = hud_label.visible and Settings.show_controls and not Settings.input_blocked() \
			and not _results.visible
	if hud_label.visible:
		var role := "Host" if multiplayer.is_server() else "Client"
		var invite := "  |  F1 invite friends" if Network.is_steam_game() else ""
		hud_label.text = "%s  |  Players: %d  |  Bank: $%d  |  Coins: %d%s%s%s" \
				% [role, players.get_child_count(), Progress.bank, Wardrobe.coins, invite,
				"  |  B build mode" if _build_target() else "",
				"" if Settings.show_controls else "  |  H controls"]


func _host(port: int) -> void:
	var err := Network.host_game(port)
	if err != OK:
		menu.set_status("Could not host on port %d: %s" % [port, error_string(err)])
		return
	_start_hosting()
	var found := Network.join_addresses()
	if not found.is_empty():
		_show_banner("You're hosting!\nJoin address: %s\n(Esc to copy)" % found[0].address, 8.0)


func _start_hosting() -> void:
	# The crew's vehicle and trailer, as they were last time.
	for vehicle_name: String in ["Vehicle", "Trailer"]:
		var vehicle := get_node_or_null(vehicle_name) as Vehicle
		if vehicle and Progress.designs.has(vehicle_name):
			vehicle.apply_design(Progress.designs[vehicle_name])
	_load_level(_start_mission if _start_mission >= 0 else _default_mission())
	_enter_game()
	_spawn_player(multiplayer.get_unique_id())


# --- Steam --------------------------------------------------------------------

func _host_steam() -> void:
	menu.set_status("Creating a Steam lobby ...")
	menu.set_busy(true)
	SteamLink.create_lobby()


func _join_lobby(lobby_id: int) -> void:
	menu.set_status("Joining your friend's Steam lobby ...")
	menu.set_busy(true)
	SteamLink.join_lobby(lobby_id)


func _on_lobby_ready(_lobby_id: int, is_owner: bool) -> void:
	if is_owner:
		var err := Network.host_on_link(SteamLink)
		if err != OK:
			_on_lobby_failed("Could not start hosting: %s" % error_string(err))
			return
		_start_hosting()
		SteamLink.invite_friends() # Most likely the next thing they want.
		return
	var host := SteamLink.lobby_owner()
	var err := Network.join_on_link(SteamLink, host)
	if err != OK:
		_on_lobby_failed("Could not connect: %s" % error_string(err))
		return
	menu.set_status("Connecting to %s ..." % SteamLink.name_of(host))


func _on_lobby_failed(reason: String) -> void:
	SteamLink.leave_lobby()
	menu.set_status(reason)
	menu.set_busy(false)


## A friend's invite, accepted from the Steam overlay or friends list.
func _on_invite_accepted(lobby_id: int) -> void:
	if menu.visible and not Network.is_online():
		_join_lobby(lobby_id)
		return
	# Already playing: leave, then join from a fresh scene.
	Network.leave_game()
	Network.pending_lobby = lobby_id
	get_tree().reload_current_scene()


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


func _leave_game() -> void:
	Network.leave_game()
	Settings.menu_open = false
	Network.last_message = "You left the game."
	get_tree().reload_current_scene()


func _enter_game() -> void:
	menu.hide()
	hud_label.show()
	area_label.show()


func _input(event: InputEvent) -> void:
	# B: garage build mode (it closes itself on B or Esc).
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_B and not _build.active and not Settings.menu_open \
			and not menu.visible and get_viewport().gui_get_focus_owner() == null:
		var target := _build_target()
		if target:
			_build.open(target)
			get_viewport().set_input_as_handled()
			return
	# Esc: the pause menu (it closes itself on the next Esc).
	if event.is_action_pressed("ui_cancel") and not menu.visible and not _pause.visible \
			and not _build.active and not _missions.visible and not _shop.visible:
		_pause.open()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_F1 and Network.is_steam_game():
		SteamLink.invite_friends()
		get_viewport().set_input_as_handled()
		return
	# H: show or hide the controls list.
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_H and not menu.visible and not Settings.input_blocked() \
			and get_viewport().gui_get_focus_owner() == null:
		Settings.show_controls = not Settings.show_controls
		Settings.save()
		get_viewport().set_input_as_handled()
		return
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


## The vehicle the local player could start building on now, or null.
func _build_target() -> Vehicle:
	var me := players.get_node_or_null(str(multiplayer.get_unique_id())) as Player
	return me.build_mode_target() if me and multiplayer.has_multiplayer_peer() else null


func _level() -> Level:
	return get_tree().get_first_node_in_group("levels") as Level


func _load_level(index: int) -> void:
	if index == level_index or index < 0 or index >= LEVELS.size():
		return
	var old := get_node_or_null("Level")
	if old:
		remove_child(old)
		old.queue_free()
	var ropes := Ropes.find(get_tree())
	if ropes and multiplayer.is_server():
		ropes.clear_all() # They were tied to things in the old level.
	var level := (load(LEVELS[index].scene) as PackedScene).instantiate() as Level
	level.name = "Level" # Same path on every machine, for messages.
	level.mission_id = LEVELS[index].id
	level.garage_spot = _garage_spot
	level.position = LEVEL_OFFSET
	# The level's landscape goes around the yard; without one (the test route),
	# the plain outskirts are the ground.
	var terrain := level.get_node_or_null("Terrain") as RouteTerrain
	if terrain:
		terrain.garage_area = Rect2(HubYard.AREA.position - Vector2(LEVEL_OFFSET.x, LEVEL_OFFSET.z),
				HubYard.AREA.size)
	_show_outskirts(terrain == null)
	add_child(level)
	level_index = index
	level.announced.connect(_show_banner)
	level.finished.connect(_on_level_finished)
	level.restarted.connect(_results.hide)
	_board.refresh()
	print("[%s] loaded %s" % ["host" if multiplayer.is_server() else "client", LEVELS[index].name])


## The flat ground around the yard: only while no level brings its own landscape.
func _show_outskirts(on: bool) -> void:
	var outskirts := $Outskirts as StaticBody3D
	outskirts.visible = on
	(outskirts.get_node("CollisionShape3D") as CollisionShape3D).disabled = not on


## The level after this one in LEVELS (not the test route), or -1.
func _next_level_index() -> int:
	var next := level_index + 1
	if next <= 0 or next >= LEVELS.size() or LEVELS[next].id == "test":
		return -1
	return next


## Can the crew play mission `index` yet? The first one and the test route
## always; any other once the one before it is done.
static func mission_unlocked(index: int) -> bool:
	if index < 0 or index >= LEVELS.size():
		return false
	if index == 0 or LEVELS[index].id == "test":
		return true
	return Progress.is_mission_done(LEVELS[index - 1].id)


## The first mission the crew hasn't done yet (or the last one, if all are).
func _default_mission() -> int:
	var last := 0
	for i in LEVELS.size():
		if LEVELS[i].id == "test" or not mission_unlocked(i):
			continue
		last = i
		if not Progress.is_mission_done(LEVELS[i].id):
			return i
	return last


## Anyone (the mission board): go on mission `index`. The crew stays in the
## garage and drives out to it. Picking the one we're on starts it over.
func request_mission(index: int) -> void:
	if multiplayer.is_server():
		_pick_mission(index, multiplayer.get_unique_id())
	else:
		_rpc_request_mission.rpc_id(1, index)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_mission(index: int) -> void:
	_pick_mission(index, multiplayer.get_remote_sender_id())


func _pick_mission(index: int, peer_id: int) -> void:
	if not multiplayer.is_server() or not mission_unlocked(index):
		return
	if index == level_index:
		_level().restart(true)
	else:
		_go_to_level(index, true)
	var who := players.get_node_or_null(str(peer_id)) as Player
	_rpc_mission_picked.rpc(index, who.display_name if who else "")


@rpc("authority", "call_local", "reliable")
func _rpc_mission_picked(index: int, who: String) -> void:
	_show_banner("%s%s\nDrive out of the garage to start!" % [
			"%s picked: " % who if who != "" else "", LEVELS[index].name], 5.0)
	Sfx.play_ui("chime", -4.0)


## Host (results screen): everyone back to the garage, the level reset.
func _back_to_garage() -> void:
	if multiplayer.is_server() and _level():
		_level().restart(true)
		_results.hide()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Host: everyone moves on to another level. The crew keeps its vehicle, parts
## and bank, and starts at the new level's start line (or, `to_garage`, in the
## garage).
func _go_to_level(index: int, to_garage := false) -> void:
	if not multiplayer.is_server() or index < 0 or index == level_index:
		return
	Network.peers_with_level.clear() # Until each of them has loaded it.
	_load_level(index)
	_rpc_load_level.rpc(index)
	_results.hide()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Once it's set up: fresh loot, and the vehicle and crew to the start.
	_level().restart.call_deferred(to_garage)


## Host: a player joined; tell them which level we're playing.
func _send_level(peer_id: int) -> void:
	if multiplayer.is_server() and peer_id != multiplayer.get_unique_id():
		_rpc_load_level.rpc_id(peer_id, level_index)


@rpc("authority", "call_remote", "reliable")
func _rpc_load_level(index: int) -> void:
	_load_level(index)
	_results.hide()
	_rpc_level_loaded.rpc_id(1)


## Host: this player has the level now, so it may get the level's fast updates.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_level_loaded() -> void:
	Network.peers_with_level[multiplayer.get_remote_sender_id()] = true


func _show_banner(text: String, seconds: float) -> void:
	banner.text = text
	_banner_left = seconds


func _on_level_finished(results: Dictionary) -> void:
	if menu.visible:
		return
	var next := _next_level_index()
	_results.show_results(_level().level_name, results, multiplayer.is_server(),
			LEVELS[next].name if next >= 0 else "")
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
	var level_arg := args.find("--level")
	if level_arg != -1 and level_arg + 1 < args.size():
		for i in LEVELS.size():
			if LEVELS[i].id == args[level_arg + 1]:
				_start_mission = i
	var link_id := args.find("--link-id")
	if link_id != -1 and link_id + 1 < args.size():
		_start_test_link(args, args[link_id + 1].to_int())
		return
	if "--host" in args:
		_host(Network.DEFAULT_PORT)
	var join_index := args.find("--join")
	if join_index != -1:
		var address := args[join_index + 1] if join_index + 1 < args.size() else "127.0.0.1"
		_join(address, Network.DEFAULT_PORT)


## Play over the local UDP stand-in for Steam (see scripts/net/udp_link.gd).
func _start_test_link(args: PackedStringArray, account: int) -> void:
	var link := UdpLink.new()
	if link.open(account) != OK:
		menu.set_status("Test link: port %d is taken." % account)
		return
	var loss_at := args.find("--link-loss")
	if loss_at != -1 and loss_at + 1 < args.size():
		link.loss = args[loss_at + 1].to_float()
	_test_link = link
	if "--link-host" in args:
		Network.host_on_link(link)
		_start_hosting()
	var join_at := args.find("--link-join")
	if join_at != -1 and join_at + 1 < args.size():
		Network.join_on_link(link, args[join_at + 1].to_int())
		menu.set_status("Connecting over the test link ...")
		menu.set_busy(true)
