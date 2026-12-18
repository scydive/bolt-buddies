extends Node
## Autoload singleton "Settings": this player's own options (mouse, view,
## sound, window). Each player has their own; nothing here goes over the
## network.
##
## Saved in user://settings.cfg. On Windows that's
## %APPDATA%\Godot\app_userdata\Bolt Buddies\settings.cfg.
##
## Changing a value: set it, then call apply() (or save() to apply and keep it).

signal changed

const SAVE_PATH := "user://settings.cfg"
## Sound buses. "Master" always exists; the others are made at startup, so
## sounds can pick one (AudioStreamPlayer.bus = "SFX").
const BUSES := ["Music", "SFX"]

## Multiplies the mouse look speed. 1 = default.
var mouse_sensitivity := 1.0
var invert_y := false
## Field of view (degrees) when standing still. It widens a little at speed.
var fov := 70.0
## 0..1 each.
var master_volume := 0.8
var music_volume := 0.7
var sfx_volume := 0.8
var fullscreen := false
var vsync := true
## 0 = no limit.
var max_fps := 0
## Show the controls list in game (H toggles it).
var show_controls := true

## True while the pause menu is open: the player ignores game keys.
var menu_open := false
## True while in garage build mode (see BuildMode): the player's bean stands
## still and ignores game keys, the build camera takes the mouse.
var building := false


## Should the player's bean ignore game keys right now?
func input_blocked() -> bool:
	return menu_open or building


func _ready() -> void:
	for bus_name: String in BUSES:
		if AudioServer.get_bus_index(bus_name) == -1:
			var index := AudioServer.bus_count
			AudioServer.add_bus(index)
			AudioServer.set_bus_name(index, bus_name)
			AudioServer.set_bus_send(index, "Master")
	load_settings()


func load_settings() -> void:
	var file := ConfigFile.new()
	if file.load(SAVE_PATH) == OK:
		mouse_sensitivity = file.get_value("controls", "mouse_sensitivity", mouse_sensitivity)
		invert_y = file.get_value("controls", "invert_y", invert_y)
		fov = file.get_value("view", "fov", fov)
		master_volume = file.get_value("sound", "master", master_volume)
		music_volume = file.get_value("sound", "music", music_volume)
		sfx_volume = file.get_value("sound", "sfx", sfx_volume)
		fullscreen = file.get_value("window", "fullscreen", fullscreen)
		vsync = file.get_value("window", "vsync", vsync)
		max_fps = file.get_value("window", "max_fps", max_fps)
		show_controls = file.get_value("controls", "show_list", show_controls)
	apply()


func save() -> void:
	apply()
	var file := ConfigFile.new()
	file.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	file.set_value("controls", "invert_y", invert_y)
	file.set_value("view", "fov", fov)
	file.set_value("sound", "master", master_volume)
	file.set_value("sound", "music", music_volume)
	file.set_value("sound", "sfx", sfx_volume)
	file.set_value("window", "fullscreen", fullscreen)
	file.set_value("window", "vsync", vsync)
	file.set_value("window", "max_fps", max_fps)
	file.set_value("controls", "show_list", show_controls)
	file.save(SAVE_PATH)


func apply() -> void:
	_set_volume("Master", master_volume)
	_set_volume("Music", music_volume)
	_set_volume("SFX", sfx_volume)
	if DisplayServer.get_name() != "headless":
		var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen \
				else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != mode \
				and not (mode == DisplayServer.WINDOW_MODE_WINDOWED
					and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MAXIMIZED):
			DisplayServer.window_set_mode(mode)
		DisplayServer.window_set_vsync_mode(
				DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = max_fps
	changed.emit()


func _set_volume(bus_name: String, volume: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		return
	AudioServer.set_bus_mute(index, volume <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.001)))
