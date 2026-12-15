class_name ChallengeArea
extends Node3D
## One challenge area: drive across the start line, get to the finish pad
## with the whole crew on board, and the area is cleared.
##
## The host decides everything (when a run starts, when it's cleared) and tells
## everyone. Clients only use what they are told, plus who is on board, which
## every machine already knows from the player sync.
##
## A run starts when the vehicle crosses StartLine going forward (-Z), and stops
## if it goes back over the line. Falling off the map puts the vehicle back at
## Checkpoint (behind the line), so every attempt gets a fresh timer.
##
## Children this script expects:
##   StartLine   Node3D, the line across the track. Forward is its -Z.
##   Checkpoint  Node3D, where the vehicle goes back to when it falls.
##   Finish      Node3D, the centre of the finish zone (finish_size big).

## Shown on screen when the area is cleared, and to late joiners.
signal announced(text: String)

@export var area_number := 1
@export var area_name := "The Gap"
## Size of the finish zone around Finish (metres).
@export var finish_size := Vector3(12, 8, 12)
## Shown after the crew's first fall, until the area is cleared.
@export var hint := "Too slow to make it? Put a Booster on the back and hold Shift while driving."
## Below this height the vehicle has fallen (it's put back a bit lower down).
const FELL_HEIGHT := -10.0

## Is a run going on right now?
var running := false
## When the current run started (Network.get_time()).
var run_started_at := 0.0
var cleared := false
## Fastest run so far, in seconds, or -1 if not cleared yet.
var best_time := -1.0

## How many times the crew has fallen this session.
var falls := 0

var _was_past_line := false
var _was_falling := false

@onready var start_line: Node3D = $StartLine
@onready var checkpoint: Node3D = $Checkpoint
@onready var finish: Node3D = $Finish


func _ready() -> void:
	add_to_group("challenge_areas")
	Network.player_joined.connect(_on_player_joined)
	# Wait for the vehicle to be ready, then tell it where to go when it falls.
	_place_checkpoint.call_deferred()


func _place_checkpoint() -> void:
	var vehicle := _vehicle()
	if vehicle:
		vehicle.respawn_transform = checkpoint.global_transform
		_was_past_line = _past_line(vehicle.frame_transform.origin)


func _physics_process(_delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	var vehicle := _vehicle()
	if vehicle == null:
		return
	var position_ := vehicle.frame_transform.origin
	var falling := position_.y < FELL_HEIGHT
	if falling and not _was_falling:
		_rpc_fell.rpc()
	_was_falling = falling
	var past_line := _past_line(position_)
	if past_line != _was_past_line:
		_was_past_line = past_line
		if past_line:
			_rpc_run_started.rpc(Network.get_time())
		elif running:
			_rpc_run_stopped.rpc()

	if running and in_finish(position_) and missing_players().is_empty():
		var time := Network.get_time() - run_started_at
		var best := time if best_time < 0.0 else minf(best_time, time)
		_rpc_cleared.rpc(time, best, _loot_on_board(vehicle))


# --- Used by the HUD (every machine) ------------------------------------------

## The line of text shown at the top of the screen.
func status_text() -> String:
	var text := "AREA %d: %s" % [area_number, area_name.to_upper()]
	if running:
		text += "   %s" % format_time(Network.get_time() - run_started_at)
		var vehicle := _vehicle()
		var missing := missing_players()
		if vehicle and in_finish(vehicle.frame_transform.origin) and not missing.is_empty():
			text += "   Everyone on board! Waiting for: %s" % ", ".join(missing)
	elif not cleared:
		text += "   Get the whole crew to the finish on the far side!"
	var vehicle_ := _vehicle()
	if vehicle_:
		text += "   Loot on board: $%d" % _loot_on_board(vehicle_)
	if cleared:
		text += "   CLEARED   Best %s" % format_time(best_time)
	elif falls > 0:
		text += "\nSplash! x%d   %s" % [falls, hint]
	return text


## Names of the players who aren't on (or driving) the vehicle.
func missing_players() -> Array[String]:
	var missing: Array[String] = []
	var vehicle := _vehicle()
	if vehicle == null:
		return missing
	var vehicle_path := str(vehicle.get_path())
	for player in get_tree().get_nodes_in_group("players"):
		if player.sync_frame != vehicle_path:
			missing.append(player.display_name)
	return missing


func in_finish(world_position: Vector3) -> bool:
	var local := finish.global_transform.affine_inverse() * world_position
	return absf(local.x) <= finish_size.x * 0.5 and absf(local.y) <= finish_size.y * 0.5 \
			and absf(local.z) <= finish_size.z * 0.5


static func format_time(seconds: float) -> String:
	seconds = maxf(seconds, 0.0)
	return "%d:%04.1f" % [int(seconds / 60.0), fmod(seconds, 60.0)]


# --- Helpers -----------------------------------------------------------------

func _loot_on_board(vehicle: Vehicle) -> int:
	var manager := get_tree().current_scene.get_node_or_null("Loot") as LootManager
	return manager.value_on_board(vehicle) if manager else 0


func _vehicle() -> Vehicle:
	return get_tree().get_first_node_in_group("vehicles") as Vehicle


func _past_line(world_position: Vector3) -> bool:
	return (start_line.global_transform.affine_inverse() * world_position).z < 0.0


## Host: tell someone who just joined how things stand.
func _on_player_joined(peer_id: int) -> void:
	_rpc_sync.rpc_id(peer_id, running, run_started_at, cleared, best_time, falls)


@rpc("authority", "call_local", "reliable")
func _rpc_run_started(at: float) -> void:
	running = true
	run_started_at = at


@rpc("authority", "call_local", "reliable")
func _rpc_fell() -> void:
	falls += 1
	var vehicle := _vehicle()
	var water := get_node_or_null("Water") as Node3D
	if vehicle and water:
		var at := vehicle.frame_transform.origin
		Effects.splash(Vector3(at.x, water.global_position.y, at.z))


@rpc("authority", "call_local", "reliable")
func _rpc_run_stopped() -> void:
	running = false


@rpc("authority", "call_local", "reliable")
func _rpc_cleared(time: float, best: float, loot := 0) -> void:
	running = false
	cleared = true
	best_time = best
	for side: float in [-6.5, 6.5]:
		Effects.confetti(finish.global_transform * Vector3(side, 0.5, 6.0))
	var text := "AREA %d CLEARED!\n%s   Loot: $%d" % [area_number, format_time(time), loot]
	if is_equal_approx(time, best):
		text += "  (best!)"
	announced.emit(text)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync(running_: bool, started_at: float, cleared_: bool, best: float, falls_: int) -> void:
	falls = falls_
	running = running_
	run_started_at = started_at
	cleared = cleared_
	best_time = best
