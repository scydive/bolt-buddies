class_name Level
extends Node3D
## A level: a route from the start line, through checkpoints, to the finish.
## Get the whole crew onto the finish pad with the vehicle (and as much loot as
## you can) and the level is done. There's no failing: falling off puts the
## vehicle back at the last checkpoint and the clock keeps running.
##
## The host decides everything (when a run starts, which checkpoint was
## reached, when the level is finished) and tells everyone. Clients only use
## what they are told, plus who is on board, which every machine already knows
## from the player sync.
##
## A run starts when the vehicle crosses StartLine going forward (-Z). Before
## the first checkpoint, falling or driving back over the line ends the run,
## so every attempt from the start gets a fresh timer.
##
## Children this script expects:
##   StartLine    Node3D, the line across the track. Forward is its -Z.
##   StartSpot    Node3D, where the vehicle starts (and goes back to before
##                the first checkpoint). The vehicle's front is its +Z.
##   Checkpoints  Node3D whose children (Node3D, in route order) are gates.
##                Forward through a gate is its -Z. The gate posts are made
##                here, so a gate in the scene is just a position.
##   Finish       Node3D, the centre of the finish zone (finish_size big).

## A short message for the middle of the screen (checkpoint reached, ...).
signal announced(text: String, seconds: float)
## The level was finished. Every machine gets the same results (see _results()).
signal finished(results: Dictionary)
## The host started the level over.
signal restarted

@export var level_name := "Test Route"
## Size of the finish zone around Finish (metres).
@export var finish_size := Vector3(12, 8, 12)
## A gate counts when the vehicle passes it within this far to either side (m).
@export var gate_reach := 30.0
## Shown after the crew's first fall, until the level is finished.
@export var hint := "Too slow to make the jump? Put a Booster on the back and hold Shift while driving."
## Where splashes go when the vehicle falls (the water's height).
@export var water_height := -14.0
## The sky, haze and sunlight while this level is loaded (the garage shares them).
## The defaults are the meadow's.
@export_group("Look")
@export var sky_top := Color(0.25, 0.47, 0.88)
@export var sky_horizon := Color(0.72, 0.83, 0.96)
## Below the horizon, past the edge of the map.
@export var sky_ground := Color(0.3, 0.45, 0.32)
@export var fog_color := Color(0.72, 0.82, 0.95)
@export var fog_density := 0.0015
@export var sun_color := Color(1, 0.96, 0.88)
@export var sun_energy := 1.3
## How much bright things bloom. Bright, sandy levels want less, or far-away
## shiny loot gets big halos.
@export var glow_intensity := 0.7
@export_group("")
## Below this height the vehicle has fallen (it's put back a bit lower down).
const FELL_HEIGHT := -10.0
const GATE_WIDTH := 14.0
const GATE_COLOR := Color(0.25, 0.6, 1.0)
const GATE_DONE_COLOR := Color(0.3, 0.95, 0.4)

## Is the clock running?
var running := false
## When the current run started (Network.get_time()).
var run_started_at := 0.0
## How many gates the crew has passed this run (0 = none yet).
var checkpoint := 0
## The level was finished and nobody started it over yet.
var done := false
## Fastest finish so far, in seconds, or -1.
var best_time := -1.0
## Falls this run, and all session (for the hint).
var run_falls := 0
var falls := 0
## The results of the last finish (see _results()), or empty.
var last_results := {}
## Which mission this is (Main.LEVELS id), for the saved records (Progress.missions).
var mission_id := ""
## Where the crew's garage is (main.gd sets it). The vehicle starts there, and
## the results screen's "Back to garage" puts it there: until the next run
## starts, falling or regrouping goes back there too, not to the start line.
var garage_spot := Transform3D(Basis(), Vector3(0, 1, -4))
var at_garage := true

var _was_past_line := false
var _was_falling := false
var _gate_materials: Array[StandardMaterial3D] = []

@onready var start_line: Node3D = $StartLine
@onready var start_spot: Node3D = $StartSpot
@onready var finish: Node3D = $Finish
@onready var gates: Array[Node3D] = _find_gates()


func _ready() -> void:
	add_to_group("levels")
	_apply_look()
	for i in gates.size():
		_build_gate(gates[i], i + 1)
	Network.player_joined.connect(_on_player_joined)
	# Wait for the vehicle to be ready, then tell it where to go when it falls.
	_update_respawn.call_deferred()


func _physics_process(_delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server() or done:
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
		if past_line and not running:
			_rpc_run_started.rpc(Network.get_time())
		elif not past_line and running and checkpoint == 0:
			_rpc_run_stopped.rpc()
	if not running:
		return

	for i in range(checkpoint, gates.size()):
		if _passed_gate(gates[i], position_):
			_rpc_checkpoint.rpc(i + 1)
			break

	if in_finish(position_) and missing_players().is_empty():
		var results := _results(vehicle)
		Progress.deposit(results.banked)
		results.bank = Progress.bank
		results.coins = ShopCatalog.coins_for_run(results.banked) # Each, for the wardrobe.
		Progress.record_mission(mission_id, results)
		_rpc_finished.rpc(results)


## Paint the sky, haze and sun for this level.
func _apply_look() -> void:
	var main := get_tree().current_scene
	if main == null:
		return
	var world := main.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world and world.environment:
		var environment := world.environment
		environment.fog_light_color = fog_color
		environment.fog_density = fog_density
		environment.glow_intensity = glow_intensity
		var sky_material := environment.sky.sky_material as ProceduralSkyMaterial \
				if environment.sky else null
		if sky_material:
			sky_material.sky_top_color = sky_top
			sky_material.sky_horizon_color = sky_horizon
			sky_material.ground_horizon_color = sky_horizon
			sky_material.ground_bottom_color = sky_ground
	var sun := main.get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		sun.light_color = sun_color
		sun.light_energy = sun_energy


# --- Used by the HUD and the players (every machine) ----------------------------

## The line of text shown at the top of the screen.
func status_text() -> String:
	var text := level_name.to_upper()
	if done:
		text += "   FINISHED in %s   [Tab] results" % format_time(last_results.get("time", 0.0))
	elif running:
		text += "   %s" % format_time(Network.get_time() - run_started_at)
		if not gates.is_empty():
			text += "   Checkpoint %d/%d" % [checkpoint, gates.size()]
		var vehicle := _vehicle()
		var missing := missing_players()
		if vehicle and in_finish(vehicle.frame_transform.origin) and not missing.is_empty():
			text += "   Everyone on board! Waiting for: %s" % ", ".join(missing)
	else:
		text += "   Drive over the start line, then get the whole crew to the finish!"
	var vehicle_ := _vehicle()
	if vehicle_ and not done:
		text += "   Loot on board: $%d" % _loot_manager_value(vehicle_)
	if best_time >= 0.0:
		text += "   Best %s" % format_time(best_time)
	if falls > 0 and not done:
		text += "\nSplash! x%d   %s   [T] regroup at the checkpoint" % [falls, hint]
	return text


## Names of the players who aren't on (or driving) the vehicle.
func missing_players() -> Array[String]:
	var missing: Array[String] = []
	var vehicle := _vehicle()
	if vehicle == null:
		return missing
	var on_board := [str(vehicle.get_path())]
	if vehicle.trailer: # Riding the trailer counts too.
		on_board.append(str(vehicle.trailer.get_path()))
	for player in get_tree().get_nodes_in_group("players"):
		if not player.sync_frame in on_board:
			missing.append(player.display_name)
	return missing


func in_finish(world_position: Vector3) -> bool:
	var local := finish.global_transform.affine_inverse() * world_position
	return absf(local.x) <= finish_size.x * 0.5 and absf(local.y) <= finish_size.y * 0.5 \
			and absf(local.z) <= finish_size.z * 0.5


## Where the vehicle goes back to: the last gate passed, or the start.
func respawn_transform() -> Transform3D:
	if checkpoint == 0:
		return garage_spot if at_garage else start_spot.global_transform
	var gate := gates[checkpoint - 1].global_transform
	# Just past the gate, facing on along the route (the vehicle's front is +Z).
	return Transform3D(gate.basis.rotated(gate.basis.y, PI).orthonormalized(),
			gate * Vector3(0, 1, -4))


## Anyone: send the vehicle (and everyone not riding it) back to the last checkpoint.
func request_regroup() -> void:
	if multiplayer.is_server():
		_regroup()
	else:
		_rpc_request_regroup.rpc_id(1)


## Host: start the level over: at the start line (the results screen's "Drive
## again"), or back in the garage (`to_garage`).
func restart(to_garage := false) -> void:
	if not multiplayer.is_server():
		return
	var manager := _loot_manager()
	if manager:
		manager.reset_all()
	var ropes := Ropes.find(get_tree())
	if ropes:
		ropes.clear_all()
	_rpc_restarted.rpc(to_garage)
	_was_past_line = false
	_was_falling = false
	_regroup(false)


static func format_time(seconds: float) -> String:
	seconds = maxf(seconds, 0.0)
	return "%d:%04.1f" % [int(seconds / 60.0), fmod(seconds, 60.0)]


# --- Helpers -----------------------------------------------------------------

func _find_gates() -> Array[Node3D]:
	var found: Array[Node3D] = []
	var holder := get_node_or_null("Checkpoints")
	if holder:
		for child in holder.get_children():
			if child is Node3D:
				found.append(child)
	return found


## Did the vehicle just go through this gate? (Past its line, not far to the side.)
func _passed_gate(gate: Node3D, world_position: Vector3) -> bool:
	var local := gate.global_transform.affine_inverse() * world_position
	return local.z < 0.0 and local.z > -15.0 and absf(local.x) < gate_reach \
			and local.y > -5.0 and local.y < 15.0


## What gets shown on the results screen. Made by the host, sent to everyone.
func _results(vehicle: Vehicle) -> Dictionary:
	var time := Network.get_time() - run_started_at
	var kinds := PackedInt32Array()
	var total := 0
	var manager := _loot_manager()
	if manager:
		for loot in manager.on_board(vehicle):
			kinds.append(loot.kind)
			total += loot.value()
	var best := best_time
	var saved: float = Progress.missions.get(mission_id, {}).get("best_time", -1.0)
	if saved > 0.0:
		best = saved if best < 0.0 else minf(best, saved)
	return {
		time = time,
		best = time if best < 0.0 else minf(best, time),
		falls = run_falls,
		checkpoints = checkpoint,
		checkpoint_count = gates.size(),
		loot = kinds,
		banked = total, # Goes into the crew's bank (see Progress).
		bank = 0, # The bank after that (filled in by the host).
	}


func _loot_manager() -> LootManager:
	return LootManager.find(get_tree())


func _loot_manager_value(vehicle: Vehicle) -> int:
	var manager := _loot_manager()
	return manager.value_on_board(vehicle) if manager else 0


func _vehicle() -> Vehicle:
	return Vehicle.main(get_tree())


func _past_line(world_position: Vector3) -> bool:
	return (start_line.global_transform.affine_inverse() * world_position).z < 0.0


func _update_respawn() -> void:
	var vehicle := _vehicle()
	if vehicle:
		vehicle.respawn_transform = respawn_transform()
		_was_past_line = _past_line(vehicle.frame_transform.origin)


## Host: everyone back to the last checkpoint.
func _regroup(take_loot := true) -> void:
	var vehicle := _vehicle()
	if vehicle:
		vehicle.respawn_transform = respawn_transform()
		var manager := _loot_manager()
		var trailer := vehicle.trailer
		var trailer_from := trailer.global_transform if trailer else Transform3D()
		var trailer_loot: Array[Loot] = []
		if manager and trailer:
			trailer_loot = manager.on_board(trailer, false)
		if manager and take_loot:
			manager.move_with_vehicle(vehicle, vehicle.global_transform, vehicle.respawn_transform)
		vehicle.reset_to_checkpoint() # A coupled trailer comes along...
		if trailer and take_loot: # ...and the loot on it.
			manager.move_loot(trailer_loot, trailer_from, trailer.global_transform)
	_rpc_regrouped.rpc()


func _build_gate(gate: Node3D, number: int) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = GATE_COLOR
	material.emission_enabled = true
	material.emission = GATE_COLOR
	material.emission_energy_multiplier = 0.3
	_gate_materials.append(material)
	for side: float in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var post_mesh := CylinderMesh.new()
		post_mesh.top_radius = 0.25
		post_mesh.bottom_radius = 0.3
		post_mesh.height = 5.0
		post.mesh = post_mesh
		post.material_override = material
		post.position = Vector3(side * GATE_WIDTH * 0.5, 2.5, 0)
		gate.add_child(post)
		var flag := MeshInstance3D.new()
		var flag_mesh := PrismMesh.new()
		flag_mesh.size = Vector3(1.2, 0.8, 0.05)
		flag.mesh = flag_mesh
		flag.material_override = material
		flag.position = Vector3(side * GATE_WIDTH * 0.5 + side * 0.6, 4.6, 0)
		flag.rotation_degrees = Vector3(0, 0, -90 * side)
		gate.add_child(flag)
	var bar := MeshInstance3D.new()
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(GATE_WIDTH, 0.35, 0.35)
	bar.mesh = bar_mesh
	bar.material_override = material
	bar.position = Vector3(0, 5.0, 0)
	gate.add_child(bar)
	var label := Label3D.new()
	label.text = "CHECKPOINT %d" % number
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.012
	label.font_size = 120
	label.outline_size = 24
	label.modulate = Color(0.85, 0.95, 1.0)
	label.position = Vector3(0, 6.6, 0)
	gate.add_child(label)


func _color_gates() -> void:
	for i in _gate_materials.size():
		var color := GATE_DONE_COLOR if i < checkpoint else GATE_COLOR
		_gate_materials[i].albedo_color = color
		_gate_materials[i].emission = color


## Host: tell someone who just joined how things stand.
func _on_player_joined(peer_id: int) -> void:
	_rpc_sync.rpc_id(peer_id, running, run_started_at, checkpoint, done, best_time, run_falls,
			falls, last_results, at_garage)


# --- Messages ------------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_run_started(at: float) -> void:
	running = true
	at_garage = false # Out on the route now: falling goes back to the start line.
	run_started_at = at
	run_falls = 0


@rpc("authority", "call_local", "reliable")
func _rpc_run_stopped() -> void:
	running = false


@rpc("authority", "call_local", "reliable")
func _rpc_fell() -> void:
	falls += 1
	run_falls += 1
	var vehicle := _vehicle()
	if vehicle:
		var at := vehicle.frame_transform.origin
		Effects.splash(Vector3(at.x, water_height, at.z))
		Sfx.play("splash", Vector3(at.x, water_height, at.z), 2.0)


@rpc("authority", "call_local", "reliable")
func _rpc_checkpoint(number: int) -> void:
	checkpoint = number
	_color_gates()
	_update_respawn()
	var gate := gates[number - 1]
	for side: float in [-1.0, 1.0]:
		Effects.confetti(gate.global_transform * Vector3(side * GATE_WIDTH * 0.5, 5.0, 0))
	announced.emit("CHECKPOINT %d/%d" % [number, gates.size()], 2.0)
	Sfx.play_ui("chime", -3.0)


@rpc("authority", "call_local", "reliable")
func _rpc_finished(results: Dictionary) -> void:
	running = false
	done = true
	best_time = results.best
	last_results = results
	Wardrobe.earn(int(results.get("coins", 0)))
	for side: float in [-6.5, 6.5]:
		Effects.confetti(finish.global_transform * Vector3(side, 0.5, 6.0))
	Sfx.play_ui("fanfare", -2.0)
	finished.emit(results)


@rpc("authority", "call_local", "reliable")
func _rpc_restarted(to_garage: bool) -> void:
	at_garage = to_garage
	running = false
	done = false
	checkpoint = 0
	run_falls = 0
	last_results = {}
	_color_gates()
	_update_respawn()
	restarted.emit()


## Everyone: the vehicle went back to the checkpoint; if we're not riding it, follow.
@rpc("authority", "call_local", "reliable")
func _rpc_regrouped() -> void:
	_update_respawn()
	Sfx.play_ui("whoop", -6.0)
	for player in get_tree().get_nodes_in_group("players"):
		if player.is_multiplayer_authority() and player.has_method("respawn_at_checkpoint"):
			player.respawn_at_checkpoint()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_regroup() -> void:
	_regroup()


@rpc("authority", "call_remote", "reliable")
func _rpc_sync(running_: bool, started_at: float, checkpoint_: int, done_: bool, best: float,
		run_falls_: int, falls_: int, results: Dictionary, at_garage_: bool) -> void:
	at_garage = at_garage_
	running = running_
	run_started_at = started_at
	checkpoint = checkpoint_
	done = done_
	best_time = best
	run_falls = run_falls_
	falls = falls_
	last_results = results
	_color_gates()
	_update_respawn()
	if done:
		finished.emit(results)
