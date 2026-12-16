extends Node
## Autoload singleton "Sfx": plays the sound effects in sounds/.
##
##   Sfx.play("clunk", where)           # a one-off sound at a place in the world
##   Sfx.play_ui("chime")               # a sound that isn't anywhere (menus, banners)
##   var hum := Sfx.make_loop("engine_loop", self)   # a looping sound on a node
##
## The sounds are made by tools/gen_sounds.py. To use a better sound, replace
## its .wav file (same name). Every machine plays its own sounds: they're
## triggered where the game already does something on every screen (the same
## places that make sparks, puffs and confetti), so they cost no network.
##
## Sounds that loop (engine_loop, booster_loop) are set to loop in their import
## settings: select the .wav in the editor and look at the Import tab.

const SOUND_DIR := "res://sounds/"
## How many sounds can play in the world at once.
const VOICES := 24
## The same sound won't start again sooner than this (seconds).
const MIN_GAP := 0.04
## Sounds fade out with distance; past this (m) they're silent.
const MAX_DISTANCE := 70.0

var _streams := {}
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice := 0
var _ui: AudioStreamPlayer
var _last_played := {}
## "--sfx-log" on the command line prints every sound as it plays (for testing).
var _log := "--sfx-log" in OS.get_cmdline_user_args()


func _ready() -> void:
	for file: String in ResourceLoader.list_directory(SOUND_DIR):
		if file.ends_with(".wav"):
			var stream := load(SOUND_DIR + file) as AudioStreamWAV
			_streams[file.get_basename()] = stream
	for i in VOICES:
		var voice := AudioStreamPlayer3D.new()
		voice.bus = "SFX"
		voice.max_distance = MAX_DISTANCE
		voice.unit_size = 6.0
		voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(voice)
		_voices.append(voice)
	_ui = AudioStreamPlayer.new()
	_ui.bus = "SFX"
	_ui.max_polyphony = 4
	add_child(_ui)
	# Every button in the game clicks.
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is BaseButton:
			(node as BaseButton).pressed.connect(play_ui.bind("click", -8.0)))


## A one-off sound at a place in the world. `pitch_jitter` varies it a little
## each time, so repeats don't sound like a machine.
func play(sound: String, at: Vector3, volume_db := 0.0, pitch := 1.0, pitch_jitter := 0.08) -> void:
	if not _ready_to_play(sound):
		return
	var voice := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	voice.stream = _streams[sound]
	voice.global_position = at
	voice.volume_db = volume_db
	voice.pitch_scale = maxf(pitch * (1.0 + randf_range(-pitch_jitter, pitch_jitter)), 0.05)
	voice.play()


## A sound with no place: heard the same everywhere.
func play_ui(sound: String, volume_db := 0.0) -> void:
	if not _ready_to_play(sound):
		return
	_ui.stream = _streams[sound]
	_ui.volume_db = volume_db
	_ui.play()


## A looping sound that follows `owner_node`. Start it with play(); change its
## pitch_scale and volume_db as you like.
func make_loop(sound: String, owner_node: Node3D) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.name = sound.to_pascal_case()
	player.stream = _streams.get(sound)
	player.bus = "SFX"
	player.max_distance = MAX_DISTANCE
	player.unit_size = 6.0
	owner_node.add_child(player)
	return player


func has_sound(sound: String) -> bool:
	return _streams.has(sound)


func _ready_to_play(sound: String) -> bool:
	if not _streams.has(sound):
		push_warning("[sfx] no sound called '%s'" % sound)
		return false
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last_played.get(sound, -1.0)) < MIN_GAP:
		return false
	_last_played[sound] = now
	if _log:
		print("[sfx] %s" % sound)
	return true

