class_name Vehicle
extends VehicleBody3D
## The crew's vehicle.
##
## Who does what:
## - HOST: runs the real physics simulation (this VehicleBody3D), using the
##   driver's input, and sends a snapshot of the result every physics tick.
## - CLIENTS: the body is frozen. Every tick it is placed where the host's
##   snapshots say it was a moment ago (INTERP_DELAY). Showing the recent past
##   lets us smoothly blend between two real snapshots instead of guessing.
##
## Players never touch the physics body itself. They stand on "Walkable", an
## invisible copy of the vehicle's collision shapes that is moved to
## frame_transform every tick. That way riders can't shove the car around, and
## riding works the same on every machine (see player.gd: "Riding vehicles").
##
## Building: parts snap onto a grid in the vehicle's own space (see parts.gd).
## Players ask the host to place or take a part; the host checks it and tells
## everyone (_rpc_add_part / _rpc_remove_part). Each part's collision shapes
## become shapes of this body, so the whole vehicle stays one physics body.
## Hard crashes knock chunks off the side that hit (see "Chunks" in parts.gd);
## they fly off as debris. A part that's mostly gone falls off whole.
##
## Forward is +Z (Godot's VehicleBody3D convention).
##
## Trailer: the same script with is_trailer on (scenes/trailer.tscn). It has no
## driver seat and no engine; you build on it like on the vehicle. Back the
## vehicle's Tow Hitch up to its coupler and press E there: the host joins the
## two bodies with a ball joint (_couple()). A coupled trailer comes along when
## the vehicle is put somewhere else (checkpoint, regroup, flip), its riders and
## loot count as on board, and its boosters fire with the vehicle's.

const MAX_ENGINE_FORCE := 1100.0
## The engine stops pushing above this speed (m/s).
const MAX_SPEED := 16.0
const REVERSE_FACTOR := 0.5
## Braking when you press the opposite direction to the way you're rolling.
const BRAKE_FORCE := 12.0
const HANDBRAKE_FORCE := 25.0
## A little drag when nobody is pressing the throttle, so it rolls to a stop.
const IDLE_BRAKE := 1.5
const MAX_STEER := 0.5
const STEER_SPEED := 3.0
## How much steering is left at top speed (makes it less twitchy when fast).
const HIGH_SPEED_STEER := 0.45
## How far in the past clients show the vehicle (seconds).
const INTERP_DELAY := 0.1
## If snapshots stop arriving, keep moving the vehicle forward this long at most.
const MAX_EXTRAPOLATION := 0.25
## The host stops the car if the driver's input stops arriving.
const INPUT_TIMEOUT := 0.5
const FALL_RESET_HEIGHT := -20.0
## Physics layer 3 "walkable" (bit value 4). Players stand on this layer.
const WALKABLE_LAYER := 4
## How close a player must be to the driver seat to take it.
const SEAT_REACH := 2.5
## Mass of the vehicle with no parts on it (kg).
const BASE_MASS := 400.0
## Cells kept free for building: where the driver stands, and the dashboard.
const RESERVED_CELLS: Array[Vector3i] = [
	Vector3i(0, 0, 1), Vector3i(0, 1, 1),
	Vector3i(-1, 0, 2), Vector3i(0, 0, 2), Vector3i(1, 0, 2), Vector3i(0, 1, 2),
]
## How far out from the bed you can build (in cells).
const BUILD_MIN := Vector3i(-4, -2, -6)
const BUILD_MAX := Vector3i(4, 4, 6)
const NEIGHBOURS: Array[Vector3i] = [
	Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK,
]
## A speed change bigger than this in a single tick (m/s) is a crash that
## knocks chunks off. Landing a normal jump stays below it.
const CRASH_SPEED_CHANGE := 8.0
## How many chunks a crash knocks off: a few, plus more for harder hits.
const CRASH_MIN_CHUNKS := 2
const CRASH_MAX_CHUNKS := 16
## Each extra chunk needs this much more speed change (m/s).
const CRASH_SPEED_PER_CHUNK := 3.0
const CRASH_COOLDOWN := 0.5
const DEBRIS_LIFETIME := 6.0
## Smaller bumps than a crash (like a hard landing) only make dust and shake.
const BUMP_SPEED_CHANGE := 4.5
## Wheels kick up dust above this speed (m/s).
const DUST_SPEED := 3.0
## In the air (no wheel touching anything), the vehicle gently turns itself
## level and stops tumbling, so jumps land on the wheels. Arcade-style.
const AIR_LEVELING := 6.0
const AIR_SPIN_DAMPING := 3.0
## How fast a winch reels rope in or lets it out (m/s).
const WINCH_SPEED := 1.6
## A trailer's coupler hitches onto a ball at most this far away (m), and a
## player must be this close to the coupler to hitch or unhitch it.
const HITCH_SNAP := 1.2
const HITCH_REACH := 2.5
## An uncoupled trailer keeps its brakes on, so it doesn't roll away.
const PARKED_BRAKE := 4.0
## How close to a winch's drum a player must stand to crank it (m).
const WINCH_REACH := 2.2
## A crank stops if no word from the player for this long (s).
const CRANK_TIMEOUT := 0.25

## A trailer (see the top): no seat, no engine, a smaller bed.
@export var is_trailer := false
## Mass with no parts on it (kg).
@export var base_mass := BASE_MASS
## Trailer: where its coupler (the cup that goes on a hitch ball) is, in its own space.
@export var coupler_point := Vector3(0, -0.32, 2.75)
## How far out from the bed you can build (in cells), and how far the bed goes
## along Z from the middle (cells; it's 3 wide).
@export var build_min := BUILD_MIN
@export var build_max := BUILD_MAX
@export var bed_half_length := 2

## Peer id of the driver, or 0 when the seat is free. Decided by the host.
var driver_id := 0
## Who sits in the Seat parts: peer id -> cell. Decided by the host.
var seated := {}
## Where the vehicle is this tick: what players stand on and are placed relative to.
var frame_transform := Transform3D.IDENTITY
## The invisible body players stand on. In the "rideable" group.
var walkable: AnimatableBody3D
## One box per part (each collision shape and wheel), in the vehicle's own space.
## Players use these to get out of the way when the vehicle drives into them.
var part_boxes: Array[AABB] = []
## How fast the vehicle moved this tick (world space). Same on every machine.
var frame_velocity := Vector3.ZERO
## The parts built onto the vehicle.
## cell (Vector3i) -> {type, rot, chunks, visual, shapes, wheel, flame, trail}
var parts := {}
## Are the boosters firing? (Host: from the driver. Clients: from snapshots.)
var boosting := false
## Vehicle: the trailer coupled to us. Trailer: the vehicle we're coupled to.
## (Every machine; the host decides.)
var trailer: Vehicle = null
var towed_by: Vehicle = null
## Host: the ball joint to our trailer, and the hitch it's on.
var _joint: PinJoint3D = null
var _hitch_cell := Vector3i.ZERO

## Something hit hard (every machine; for camera shake). `strength` is about
## 0.5 for a bump and 1 or more for a crash. `at` is in world space.
signal crashed(strength: float, at: Vector3)
## Host: where the vehicle is put back when it falls off the map.
## The level moves this to its last checkpoint.
var respawn_transform: Transform3D

var _throttle := 0.0
var _steer := 0.0
var _handbrake := false
var _boost := false
## Host: cell -> {direction, age}: the winches players are cranking.
var _cranks := {}
var _input_age := 0.0
var _snapshots: Array[Dictionary] = []
var _simulating := true
var _last_velocity := Vector3.ZERO
var _crash_cooldown := 0.0
var _bump_cooldown := 0.0
## Dust emitter of each wheel (wheel instance id -> [wheel, emitter]).
var _dust := {}
## Draws every block chunk of the vehicle as one smooth mesh.
var _blocks_mesh: MeshInstance3D
# Sound: the engine hum and the booster roar follow the vehicle.
var _engine_sound: AudioStreamPlayer3D
var _booster_sound: AudioStreamPlayer3D
var _had_driver := false
var _winch_turned := 0.0
## Who sat where, as of the last seat list (the host changes `seated` early).
var _seats_heard := {}

@onready var driver_seat: Marker3D = $DriverSeat
@onready var exit_point: Marker3D = $ExitPoint
@onready var seat_prompt: Label3D = $DriverSeat/Prompt


func _ready() -> void:
	add_to_group("vehicles")
	respawn_transform = global_transform
	frame_transform = global_transform
	_build_walkable()
	part_boxes = _compute_part_boxes()
	_blocks_mesh = MeshInstance3D.new()
	_blocks_mesh.name = "Blocks"
	var material := StandardMaterial3D.new()
	material.albedo_color = Parts.COLORS[Parts.Type.BLOCK]
	material.roughness = 0.55
	_blocks_mesh.material_override = material
	add_child(_blocks_mesh)
	seat_prompt.visible = false
	mass = base_mass
	Network.player_left.connect(_on_player_left)
	Network.player_joined.connect(_on_player_joined)


func _physics_process(delta: float) -> void:
	var previous_frame := frame_transform
	var should_simulate := multiplayer.is_server()
	if should_simulate != _simulating:
		_set_simulating(should_simulate)

	if _simulating:
		_simulate(delta)
		# The physics step that runs after this moves the body one tick further.
		# Predict where it will end up, so Walkable (and riders) keep up with it.
		frame_transform = _predict_transform(delta)
		_broadcast_state()
	else:
		frame_transform = _sample_snapshots()
		global_transform = frame_transform

	walkable.global_transform = frame_transform
	for part: Dictionary in parts.values():
		if part.flame:
			part.flame.visible = boosting
			part.trail.emitting = boosting
	# Capped, so a teleport (reset/respawn) doesn't count as a 1000 km/h hit.
	frame_velocity = ((frame_transform.origin - previous_frame.origin) / delta).limit_length(40.0)
	_update_dust()
	_update_sounds(delta)


func _exit_tree() -> void:
	# Stop the loops, so the game quits cleanly while they're playing.
	for sound: AudioStreamPlayer3D in [_engine_sound, _booster_sound]:
		if sound:
			sound.stop()


## Every machine: the engine hums while someone drives, higher the faster we
## go; the boosters roar while they fire.
func _update_sounds(delta: float) -> void:
	if is_trailer:
		return
	if _engine_sound == null:
		_engine_sound = Sfx.make_loop("engine_loop", self)
		_booster_sound = Sfx.make_loop("booster_loop", self)
	var driven := driver_id != 0
	if driven and not _had_driver:
		Sfx.play("vroom", frame_transform.origin, -2.0)
	_had_driver = driven
	var speed := frame_velocity.length()
	_engine_sound.global_position = frame_transform.origin
	if driven:
		if not _engine_sound.playing:
			_engine_sound.play()
		var target_pitch := 0.75 + clampf(speed / 18.0, 0.0, 1.4)
		_engine_sound.pitch_scale = lerpf(_engine_sound.pitch_scale, target_pitch, 1.0 - exp(-4.0 * delta))
		_engine_sound.volume_db = lerpf(-14.0, -6.0, clampf(speed / 15.0, 0.0, 1.0))
	elif _engine_sound.playing:
		_engine_sound.stop()
	_booster_sound.global_position = frame_transform.origin
	if boosting and not _booster_sound.playing:
		_booster_sound.play()
		_booster_sound.volume_db = -6.0
	elif not boosting and _booster_sound.playing:
		_booster_sound.stop()


# --- Driver seat API (called by the local player) ---------------------------

func seat_transform() -> Transform3D:
	return frame_transform * driver_seat.transform


func exit_transform() -> Transform3D:
	return frame_transform * exit_point.transform


func can_reach_seat(position_: Vector3) -> bool:
	return not is_trailer and driver_id == 0 and position_.distance_to(seat_transform().origin) < SEAT_REACH


## The crew's vehicle (not the trailer), or null.
static func main(tree: SceneTree) -> Vehicle:
	for vehicle: Vehicle in tree.get_nodes_in_group("vehicles"):
		if not vehicle.is_trailer:
			return vehicle
	return null


## The crew's trailer, or null.
static func find_trailer(tree: SceneTree) -> Vehicle:
	for vehicle: Vehicle in tree.get_nodes_in_group("vehicles"):
		if vehicle.is_trailer:
			return vehicle
	return null


# --- Tow hitch and trailer ---------------------------------------------------

## Trailer: where the coupler is (world, as shown this frame).
func coupler_position() -> Vector3:
	return get_global_transform_interpolated() * coupler_point


## Vehicle: where the ball of the hitch in `cell` is, in our own space.
func hitch_ball_local(cell: Vector3i) -> Vector3:
	return Parts.cell_to_local(cell) + Parts.rotation_basis(parts[cell].rot) * Parts.HITCH_BALL


## Vehicle: the hitch whose ball is nearest `world_position` within `reach`
## (its cell), or null.
func hitch_near(world_position: Vector3, reach: float) -> Variant:
	var best: Variant = null
	var best_distance := reach
	for cell: Vector3i in parts:
		if parts[cell].type != Parts.Type.HITCH:
			continue
		var distance := (frame_transform * hitch_ball_local(cell)).distance_to(world_position)
		if distance < best_distance:
			best_distance = distance
			best = cell
	return best


## Trailer: hitch up (or unhitch, if coupled). Anyone standing by the coupler may ask.
func request_hitch() -> void:
	if multiplayer.is_server():
		_try_hitch(multiplayer.get_unique_id())
	else:
		_rpc_request_hitch.rpc_id(1)


## Trailer: is there a hitch ball close enough to couple to? (For the prompt.)
func can_hitch() -> bool:
	if towed_by:
		return true
	var vehicle := Vehicle.main(get_tree())
	return vehicle != null and vehicle.hitch_near(frame_transform * coupler_point, HITCH_SNAP) != null


## Vehicle: where a trailer coupled to the hitch in `cell` goes, straight behind
## us, if we stood at `at`.
func trailer_transform_behind(at: Transform3D, a_trailer: Vehicle, cell: Variant) -> Transform3D:
	var ball := at * (hitch_ball_local(cell) if cell != null and parts.has(cell) else Vector3(0, -0.32, -3.5))
	var facing := at.basis.orthonormalized()
	return Transform3D(facing, ball - facing * a_trailer.coupler_point + Vector3.UP * 0.05)


func _try_hitch(peer_id: int) -> void:
	if not is_trailer:
		return
	var players := get_tree().current_scene.get_node_or_null("Players")
	var player := players.get_node_or_null(str(peer_id)) as Node3D if players else null
	var coupler := frame_transform * coupler_point
	if player == null or player.global_position.distance_to(coupler) > HITCH_REACH + 1.5:
		return
	if towed_by:
		towed_by._uncouple()
		return
	var vehicle := Vehicle.main(get_tree())
	if vehicle == null:
		return
	var cell: Variant = vehicle.hitch_near(coupler, HITCH_SNAP)
	if cell != null:
		vehicle._couple(self, cell)


## Host: join `a_trailer` to the hitch in `cell`: slide its coupler onto the
## ball, then a ball joint holds them together.
func _couple(a_trailer: Vehicle, cell: Vector3i) -> void:
	# The live transforms, not frame_transform: either body may have just been moved.
	var ball := global_transform * hitch_ball_local(cell)
	var shift := ball - a_trailer.global_transform * a_trailer.coupler_point
	a_trailer._teleport(Transform3D(a_trailer.global_basis, a_trailer.global_position + shift))
	_hitch_cell = cell
	_make_joint(a_trailer)
	_rpc_coupled.rpc(str(a_trailer.get_path()))


func _make_joint(a_trailer: Vehicle) -> void:
	if _joint:
		_joint.free() # Right away: the old one would pull the trailer back to where it was.
	_joint = PinJoint3D.new()
	_joint.name = "Hitch"
	add_child(_joint)
	_joint.global_position = global_transform * hitch_ball_local(_hitch_cell)
	_joint.node_a = _joint.get_path_to(self)
	_joint.node_b = _joint.get_path_to(a_trailer)


func _uncouple() -> void:
	if _joint:
		_joint.free()
		_joint = null
	_rpc_coupled.rpc("")


## Everyone: which trailer is coupled to us ("" for none).
@rpc("authority", "call_local", "reliable")
func _rpc_coupled(trailer_path: String) -> void:
	var was := trailer
	if was:
		was.towed_by = null
	trailer = get_node_or_null(trailer_path) as Vehicle if trailer_path != "" else null
	if trailer:
		trailer.towed_by = self
		trailer._fold_stand(true)
	if was and was != trailer:
		was._fold_stand(false)
	var at := trailer.coupler_position() if trailer else (was.coupler_position() if was else Vector3.ZERO)
	if trailer or was:
		Effects.sparks(at, Vector3.UP, 0.4)
		Effects.puff(at, Color(0.8, 0.8, 0.8), 0.4)
		Sfx.play("clank", at, 0.0, 1.0 if trailer else 1.2)


## Trailer: fold the parking stand up while towed so it can't snag on logs and
## rocks; put it down again when parked.
func _fold_stand(folded: bool) -> void:
	var shape := get_node_or_null("StandShape") as CollisionShape3D
	if shape:
		shape.set_deferred("disabled", folded)
	for name_ in ["Stand", "Foot"]:
		var mesh := get_node_or_null(name_) as Node3D
		if mesh:
			mesh.visible = not folded
	if walkable:
		_rebuild_walkable.call_deferred() # After the shape's disabled flag has changed.


## Host: put the trailer coupled to us back behind us after we were moved.
func _bring_trailer() -> void:
	if trailer == null or not multiplayer.is_server():
		return
	trailer._teleport(trailer_transform_behind(global_transform, trailer, _hitch_cell))
	_make_joint(trailer)


## Host: the hitch we tow with broke off or was taken off: let go of the trailer.
func _check_hitch() -> void:
	if trailer and multiplayer.is_server() \
			and (not parts.has(_hitch_cell) or parts[_hitch_cell].type != Parts.Type.HITCH):
		_uncouple()


# --- Seats (Seat parts: anyone can sit in one) --------------------------------

## Where a player in the seat in `cell` goes: their feet, facing the way the
## seat faces (+Z of the result).
func seat_cell_transform(cell: Vector3i) -> Transform3D:
	var turn := Parts.rotation_basis(parts[cell].rot) if parts.has(cell) else Basis()
	return frame_transform * Transform3D(turn, Parts.cell_to_local(cell) + turn * Parts.SEAT_POINT)


## The free seat nearest `position_` within SEAT_REACH (its cell), or null.
func free_seat_near(position_: Vector3) -> Variant:
	var taken := seated.values()
	var best: Variant = null
	var best_distance := SEAT_REACH
	for cell: Vector3i in parts:
		if parts[cell].type != Parts.Type.SEAT or cell in taken:
			continue
		var distance := seat_cell_transform(cell).origin.distance_to(position_)
		if distance < best_distance:
			best = cell
			best_distance = distance
	return best


## The seat `peer_id` sits in here, or null.
func seat_of(peer_id: int) -> Variant:
	return seated.get(peer_id)


func request_sit(cell: Vector3i) -> void:
	if multiplayer.is_server():
		_try_sit(multiplayer.get_unique_id(), cell)
	else:
		_rpc_request_sit.rpc_id(1, cell)


func request_stand() -> void:
	if multiplayer.is_server():
		_try_stand(multiplayer.get_unique_id())
	else:
		_rpc_request_stand.rpc_id(1)


func _try_sit(peer_id: int, cell: Vector3i) -> void:
	if not parts.has(cell) or parts[cell].type != Parts.Type.SEAT or cell in seated.values():
		return
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if vehicle.driver_id == peer_id or vehicle.seated.has(peer_id):
			return # One place at a time.
	var players := get_tree().current_scene.get_node_or_null("Players")
	var player := players.get_node_or_null(str(peer_id)) as Node3D if players else null
	if player == null or player.global_position.distance_to(seat_cell_transform(cell).origin) > SEAT_REACH + 1.5:
		return
	seated[peer_id] = cell
	_rpc_seated.rpc(_seated_list())


func _try_stand(peer_id: int) -> void:
	if seated.erase(peer_id):
		_rpc_seated.rpc(_seated_list())


## Host: a seat broke off or was taken away: whoever sat in it is up again.
func _check_seats() -> void:
	if not multiplayer.is_server():
		return
	var changed := false
	for peer_id: int in seated.keys():
		var cell: Vector3i = seated[peer_id]
		if not parts.has(cell) or parts[cell].type != Parts.Type.SEAT:
			seated.erase(peer_id)
			changed = true
	if changed:
		_rpc_seated.rpc(_seated_list())


func _seated_list() -> Array:
	var list := []
	for peer_id: int in seated:
		list.append([peer_id, seated[peer_id]])
	return list


## Everyone: who sits where now ([peer id, cell] pairs).
@rpc("authority", "call_local", "reliable")
func _rpc_seated(list: Array) -> void:
	seated.clear()
	var heard := {}
	for entry: Array in list:
		seated[entry[0]] = entry[1]
		heard[entry[0]] = entry[1]
		if _seats_heard.get(entry[0]) != entry[1]: # Someone just sat down.
			Sfx.play("squish", seat_cell_transform(entry[1]).origin, -4.0)
	_seats_heard = heard


func show_seat_prompt(visible_: bool) -> void:
	seat_prompt.visible = visible_


func request_enter() -> void:
	if multiplayer.is_server():
		_try_enter(multiplayer.get_unique_id())
	else:
		_rpc_request_enter.rpc_id(1)


func request_exit() -> void:
	if multiplayer.is_server():
		_try_exit(multiplayer.get_unique_id())
	else:
		_rpc_request_exit.rpc_id(1)


func request_reset() -> void:
	if multiplayer.is_server():
		_reset_upright()
	else:
		_rpc_request_reset.rpc_id(1)


## Is any part missing chunks (or hit points)?
func is_damaged() -> bool:
	for part: Dictionary in parts.values():
		if part.chunks != Parts.FULL_CHUNKS[part.type]:
			return true
	return false


## Host: fix every dent (parts that broke off stay gone).
func repair() -> void:
	var list := []
	for cell: Vector3i in parts:
		list.append([cell, parts[cell].type, parts[cell].rot, Parts.FULL_CHUNKS[parts[cell].type]])
	_rpc_all_parts(list) # It only goes to the others.
	_rpc_all_parts.rpc(list)


## Fix one part's dents (the wrench). Anyone may ask; the host checks.
func request_repair_part(cell: Vector3i) -> void:
	if multiplayer.is_server():
		_try_repair_part(cell, multiplayer.get_unique_id())
	else:
		_rpc_request_repair_part.rpc_id(1, cell)


func is_part_damaged(cell: Vector3i) -> bool:
	return parts.has(cell) and parts[cell].chunks != Parts.FULL_CHUNKS[parts[cell].type]


func _try_repair_part(cell: Vector3i, peer_id: int) -> void:
	if not is_part_damaged(cell):
		return
	var players := get_tree().current_scene.get_node_or_null("Players")
	var player := players.get_node_or_null(str(peer_id)) as Node3D if players else null
	var at := frame_transform * Parts.cell_to_local(cell)
	if player == null or player.global_position.distance_to(at) > Tools.REACH + 2.0:
		return
	_rpc_part_repaired.rpc(cell)


@rpc("authority", "call_local", "reliable")
func _rpc_part_repaired(cell: Vector3i) -> void:
	if not parts.has(cell):
		return
	var part: Dictionary = parts[cell]
	_add_part(cell, part.type, part.rot, Parts.FULL_CHUNKS[part.type])
	_on_parts_changed()
	Effects.confetti(get_global_transform_interpolated() * Parts.cell_to_local(cell))
	Sfx.play("clunk", get_global_transform_interpolated() * Parts.cell_to_local(cell), 0.0, 1.2)


## Host: put the vehicle back at respawn_transform (the last checkpoint).
func reset_to_checkpoint() -> void:
	_teleport(respawn_transform)


## The driver calls this every physics tick.
func send_input(throttle: float, steer: float, handbrake: bool, boost: bool) -> void:
	if multiplayer.is_server():
		_apply_input(multiplayer.get_unique_id(), throttle, steer, handbrake, boost)
	else:
		_rpc_driver_input.rpc_id(1, throttle, steer, handbrake, boost)


## A player standing at the winch in `cell` calls this every physics tick while
## they crank it: `direction` 1 reels in, -1 lets out.
func send_crank(cell: Vector3i, direction: int) -> void:
	if multiplayer.is_server():
		_try_crank(multiplayer.get_unique_id(), cell, direction)
	else:
		_rpc_crank.rpc_id(1, cell, direction)


## Where the drum of the winch in `cell` is, in the world (for prompts).
func winch_drum_position(cell: Vector3i) -> Vector3:
	return get_global_transform_interpolated() * (Parts.cell_to_local(cell) + Parts.WINCH_DRUM)


## The winch nearest `position` within WINCH_REACH (its cell), or null.
func winch_near(position_: Vector3) -> Variant:
	var best: Variant = null
	var best_distance := WINCH_REACH
	for cell: Vector3i in parts:
		if parts[cell].type != Parts.Type.WINCH:
			continue
		var distance := (frame_transform * (Parts.cell_to_local(cell) + Parts.WINCH_DRUM)).distance_to(position_)
		if distance < best_distance:
			best_distance = distance
			best = cell
	return best


## Turn the drum of the winch at `point` (vehicle space) by `rope_change` metres
## of rope, so you can see it work. Just for show, on every machine.
func spin_winch(point: Vector3, rope_change: float) -> void:
	var cell := Parts.local_to_cell(point - Parts.WINCH_DRUM)
	if not parts.has(cell) or parts[cell].type != Parts.Type.WINCH:
		return
	var drum: Node3D = parts[cell].visual.find_child("Drum", true, false)
	if drum:
		drum.rotate_object_local(Vector3.UP, rope_change / 0.2)
	# The ratchet clicks as the drum turns.
	_winch_turned += absf(rope_change)
	if _winch_turned > 0.12:
		_winch_turned = 0.0
		Sfx.play("tick", global_transform * point, -6.0)


# --- Building API (called by the local player) -------------------------------

## Can a part go in this cell? It must be empty, inside the build area, and
## touching the bed or another part. (The host checks again before placing.)
func can_place(cell: Vector3i) -> bool:
	if parts.has(cell) or (cell in RESERVED_CELLS and not is_trailer) or _is_bed_cell(cell):
		return false
	if cell != cell.clamp(build_min, build_max):
		return false
	for offset in NEIGHBOURS:
		if parts.has(cell + offset) or _is_bed_cell(cell + offset):
			return true
	return false


## Is this world position on board: inside the space you can build in (or the
## bed)? Used for loot.
func holds(world_position: Vector3) -> bool:
	var local := frame_transform.affine_inverse() * world_position
	var cell := (local - Parts.GRID_ORIGIN) / Parts.CELL_SIZE
	var low := Vector3(build_min) - Vector3.ONE * 0.5
	var high := Vector3(build_max) + Vector3.ONE * 0.5
	# The bed's top is at cell height -0.5: lower than that is the ground around us.
	return cell.x >= low.x and cell.y >= -0.75 and cell.z >= low.z \
			and cell.x <= high.x and cell.y <= high.y and cell.z <= high.z


## The part type in a cell, or -1 if there's none.
func part_type_at(cell: Vector3i) -> int:
	return parts[cell].type if parts.has(cell) else -1


func request_place(cell: Vector3i, type: Parts.Type, rotation_steps: int) -> void:
	if multiplayer.is_server():
		_try_place(cell, type, rotation_steps)
	else:
		_rpc_request_place.rpc_id(1, cell, type, rotation_steps)


func request_take(cell: Vector3i) -> void:
	if multiplayer.is_server():
		_try_take(cell)
	else:
		_rpc_request_take.rpc_id(1, cell)


func _is_bed_cell(cell: Vector3i) -> bool:
	return cell.y == -1 and absi(cell.x) <= 1 and absi(cell.z) <= bed_half_length


# --- Host: simulation -------------------------------------------------------

func _simulate(delta: float) -> void:
	_drag_in_sand()
	if is_trailer:
		_simulate_trailer(delta)
		return
	_input_age += delta
	if driver_id == 0 or _input_age > INPUT_TIMEOUT:
		_throttle = 0.0
		_steer = 0.0
		_handbrake = false
		_boost = false

	var forward_speed := global_basis.z.dot(linear_velocity)
	var speed_factor := clampf(absf(forward_speed) / MAX_SPEED, 0.0, 1.0)

	# Positive steering turns left in Godot, so "steer right" is negative.
	var target_steer := -_steer * MAX_STEER * lerpf(1.0, HIGH_SPEED_STEER, speed_factor)
	steering = move_toward(steering, target_steer, STEER_SPEED * delta)

	engine_force = 0.0
	brake = 0.0
	if is_zero_approx(_throttle):
		brake = IDLE_BRAKE
	elif signf(_throttle) != signf(forward_speed) and absf(forward_speed) > 1.0:
		brake = BRAKE_FORCE * absf(_throttle) # Pressing against the motion: brake first.
	elif _throttle > 0.0 and forward_speed < MAX_SPEED:
		engine_force = _throttle * MAX_ENGINE_FORCE
	elif _throttle < 0.0 and forward_speed > -MAX_SPEED * REVERSE_FACTOR:
		engine_force = _throttle * MAX_ENGINE_FORCE * REVERSE_FACTOR
	if _handbrake:
		brake = HANDBRAKE_FORCE

	boosting = _boost and (_has_part(Parts.Type.BOOSTER) or _has_part(Parts.Type.TURBO)
			or (trailer != null and (trailer._has_part(Parts.Type.BOOSTER) or trailer._has_part(Parts.Type.TURBO))))
	if boosting:
		_fire_thrusters()

	_turn_winches(delta)

	_air_control(delta)
	_check_for_crash(delta)

	if global_position.y < FALL_RESET_HEIGHT:
		_teleport(respawn_transform)


## Host: every booster pushes (along its own +Z, from where it's mounted).
## Above its top speed a booster's flame still shows, but it stops pushing.
func _fire_thrusters() -> void:
	var speed := linear_velocity.length()
	for cell: Vector3i in parts:
		var part: Dictionary = parts[cell]
		if not Parts.is_thruster(part.type) or speed >= Parts.thrust_max_speed(part.type):
			continue
		var push := Parts.rotation_basis(part.rot) * Vector3.BACK
		apply_force(global_basis * push * Parts.thrust(part.type),
				global_basis * Parts.cell_to_local(cell))


## Host: a trailer rolls freely behind the vehicle, or stands with its brakes on.
func _simulate_trailer(delta: float) -> void:
	engine_force = 0.0
	steering = 0.0
	brake = 0.0 if towed_by else PARKED_BRAKE
	boosting = towed_by != null and towed_by.boosting
	if boosting:
		_fire_thrusters()
	_check_for_crash(delta)
	if global_position.y < FALL_RESET_HEIGHT:
		var vehicle := Vehicle.main(get_tree())
		if towed_by:
			towed_by._teleport(towed_by.respawn_transform) # The whole rig goes back.
		elif vehicle:
			_teleport(vehicle.trailer_transform_behind(vehicle.respawn_transform, self, null)
					* Transform3D(Basis(), Vector3(0, 0, -2)))


## Host: soft sand (RoutePiece SAND) holds the wheels back.
func _drag_in_sand() -> void:
	var zones := get_tree().get_nodes_in_group("soft_ground")
	if zones.is_empty() or not is_grounded():
		return
	var deepest := 0.0
	for zone: RoutePiece in zones:
		deepest = maxf(deepest, zone.sand_at(global_position))
	if deepest <= 0.0:
		return
	var flat := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	apply_central_force(-flat * mass * RoutePiece.SAND_DRAG * deepest)


## Host: is any wheel on the ground?
func is_grounded() -> bool:
	for child in get_children():
		if child is VehicleWheel3D and child.is_in_contact():
			return true
	return false


func _air_control(delta: float) -> void:
	if is_grounded():
		return
	# Turn towards upright, and slow down flipping and rolling (not turning).
	var tilt_axis := global_basis.y.cross(Vector3.UP) # Length is sin(tilt angle).
	var yaw_spin := Vector3.UP * angular_velocity.dot(Vector3.UP)
	var tumble := angular_velocity - yaw_spin
	angular_velocity += (tilt_axis * AIR_LEVELING - tumble * AIR_SPIN_DAMPING) * delta


func _check_for_crash(delta: float) -> void:
	_crash_cooldown = maxf(_crash_cooldown - delta, 0.0)
	_bump_cooldown = maxf(_bump_cooldown - delta, 0.0)
	var change := linear_velocity - _last_velocity
	var velocity_before := _last_velocity
	_last_velocity = linear_velocity
	if change.length() < BUMP_SPEED_CHANGE:
		return
	# A crash always counts, even right after a bump (say, a hard landing).
	var is_crash := change.length() >= CRASH_SPEED_CHANGE and _crash_cooldown <= 0.0
	if _bump_cooldown > 0.0 and not is_crash:
		return
	_bump_cooldown = CRASH_COOLDOWN
	# The side that hit is the one facing against the change in velocity.
	var hit_side := (global_basis.inverse() * -change).normalized()
	_rpc_crash_effects.rpc(frame_transform * _impact_point(hit_side),
			frame_transform.basis * hit_side, change.length() / CRASH_SPEED_CHANGE)
	if not is_crash or parts.is_empty():
		return
	_crash_cooldown = CRASH_COOLDOWN

	# Every chunk left (wheels and boosters: every hit point, all at the part).
	var chunks: Array[Dictionary] = []
	for cell: Vector3i in parts:
		var part: Dictionary = parts[cell]
		for i in 8:
			if part.chunks & (1 << i):
				var where := Parts.cell_to_local(cell)
				if Parts.has_chunk_shapes(part.type):
					where += Parts.rotation_basis(part.rot) * Parts.chunk_offset(i)
				chunks.append({cell = cell, bit = 1 << i, where = where})
	# The impact is at the chunk furthest out on that side. Knock off the chunks
	# closest to it: the furthest out first, and less the further off to the side.
	var impact: Vector3 = chunks[0].where
	for chunk in chunks:
		if chunk.where.dot(hit_side) > impact.dot(hit_side):
			impact = chunk.where
	for chunk in chunks:
		var offset: Vector3 = chunk.where - impact
		chunk.score = offset.dot(hit_side) - offset.slide(hit_side).length()
	chunks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	var count := clampi(CRASH_MIN_CHUNKS + int((change.length() - CRASH_SPEED_CHANGE) / CRASH_SPEED_PER_CHUNK),
			CRASH_MIN_CHUNKS, CRASH_MAX_CHUNKS)

	var left := {} # cell -> chunks it still has
	for i in mini(count, chunks.size()):
		var cell: Vector3i = chunks[i].cell
		left[cell] = left.get(cell, parts[cell].chunks) & ~chunks[i].bit
	var damage := []
	for cell: Vector3i in left:
		var type: int = parts[cell].type
		# Mostly gone? Then the rest breaks off too.
		var remaining: int = left[cell] if Parts.count_chunks(left[cell]) >= Parts.MIN_CHUNKS[type] else 0
		damage.append([cell, remaining])
	_rpc_damage.rpc(damage, velocity_before)


## Where the vehicle was hit, in its own space: its furthest point on that side
## (a part, or the bed if there's nothing further out).
func _impact_point(hit_side: Vector3) -> Vector3:
	var best := Vector3(hit_side.x * 1.5, hit_side.y * 0.3, hit_side.z * 2.5)
	for cell: Vector3i in parts:
		var where := Parts.cell_to_local(cell) + hit_side * 0.5
		if where.dot(hit_side) > best.dot(hit_side):
			best = where
	return best


## Every frame tick: wheels on the ground at speed kick up dust. Every machine
## checks for itself with a short ray under each wheel.
func _update_dust() -> void:
	for id: int in _dust.keys():
		var wheel: Node = _dust[id][0]
		if not is_instance_valid(wheel) or wheel.get_parent() != self:
			_dust[id][1].queue_free()
			_dust.erase(id)
	var fast := frame_velocity.length() > DUST_SPEED
	for child in get_children():
		if child is not VehicleWheel3D:
			continue
		var wheel := child as VehicleWheel3D
		var id := wheel.get_instance_id()
		var reach := wheel.wheel_rest_length + wheel.wheel_radius
		if not _dust.has(id):
			var emitter := Effects.wheel_dust()
			emitter.position = wheel.position + Vector3.DOWN * reach
			add_child(emitter)
			_dust[id] = [wheel, emitter]
		var on_ground := false
		if fast:
			var from := frame_transform * wheel.position
			var query := PhysicsRayQueryParameters3D.create(from,
					from + frame_transform.basis.y * -(reach + 0.25), 1)
			on_ground = not get_world_3d().direct_space_state.intersect_ray(query).is_empty()
		_dust[id][1].emitting = on_ground


## Where (in the vehicle's space) a rope tied near `point` goes: onto the drum
## of the nearest winch within `reach`, else null.
func winch_point_near(point: Vector3, reach: float) -> Variant:
	var best: Variant = null
	var best_distance := reach
	for cell: Vector3i in parts:
		if parts[cell].type != Parts.Type.WINCH:
			continue
		var drum := Parts.cell_to_local(cell) + Parts.WINCH_DRUM
		if drum.distance_to(point) < best_distance:
			best_distance = drum.distance_to(point)
			best = drum
	return best


## Is there (still) a winch with its drum at `point` (vehicle space)?
func has_winch_at(point: Vector3) -> bool:
	var cell := Parts.local_to_cell(point - Parts.WINCH_DRUM)
	return parts.has(cell) and parts[cell].type == Parts.Type.WINCH


func _has_part(type: Parts.Type) -> bool:
	for part: Dictionary in parts.values():
		if part.type == type:
			return true
	return false


func _predict_transform(delta: float) -> Transform3D:
	var basis_ := global_basis
	var spin := angular_velocity * delta
	if spin.length_squared() > 1e-10:
		basis_ = Basis(spin.normalized(), spin.length()) * basis_
	return Transform3D(basis_.orthonormalized(), global_position + linear_velocity * delta)


## Host: a player cranks a winch (if they stand close enough).
func _try_crank(peer_id: int, cell: Vector3i, direction: int) -> void:
	if not parts.has(cell) or parts[cell].type != Parts.Type.WINCH:
		return
	var players := get_tree().current_scene.get_node_or_null("Players")
	var player := players.get_node_or_null(str(peer_id)) as Node3D if players else null
	if player == null:
		return
	var drum := frame_transform * (Parts.cell_to_local(cell) + Parts.WINCH_DRUM)
	if drum.distance_to(player.global_position + Vector3.UP) > WINCH_REACH + 1.5: # Allowing for lag.
		return
	_cranks[cell] = {direction = clampi(direction, -1, 1), age = 0.0}


## Host: reel the ropes of every winch someone is cranking.
func _turn_winches(delta: float) -> void:
	if _cranks.is_empty():
		return
	var ropes := Ropes.find(get_tree())
	for cell: Vector3i in _cranks.keys():
		var crank: Dictionary = _cranks[cell]
		crank.age += delta
		if crank.age > CRANK_TIMEOUT or not parts.has(cell) or parts[cell].type != Parts.Type.WINCH:
			_cranks.erase(cell)
		elif ropes:
			ropes.reel(self, Parts.cell_to_local(cell) + Parts.WINCH_DRUM, -crank.direction * WINCH_SPEED * delta)


func _apply_input(sender: int, throttle: float, steer: float, handbrake: bool, boost: bool) -> void:
	if sender != driver_id:
		return
	_throttle = clampf(throttle, -1.0, 1.0)
	_steer = clampf(steer, -1.0, 1.0)
	_handbrake = handbrake
	_boost = boost
	_input_age = 0.0


func _try_enter(peer_id: int) -> void:
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if vehicle.seated.has(peer_id):
			return # Get up from the seat first.
	if driver_id == 0:
		driver_id = peer_id
		_input_age = 0.0


func _try_exit(peer_id: int) -> void:
	if driver_id == peer_id:
		driver_id = 0


func _reset_upright() -> void:
	if towed_by: # Flip the whole rig: the vehicle brings us along.
		towed_by._reset_upright()
		return
	var forward := global_basis.z
	var yaw := atan2(forward.x, forward.z)
	_teleport(Transform3D(Basis(Vector3.UP, yaw), global_position + Vector3.UP * 1.5))


func _teleport(target: Transform3D) -> void:
	global_transform = target
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_last_velocity = Vector3.ZERO
	_crash_cooldown = CRASH_COOLDOWN # A teleport isn't a crash.
	_bump_cooldown = CRASH_COOLDOWN
	reset_physics_interpolation()
	_bring_trailer()


func _on_player_left(peer_id: int) -> void:
	_try_exit(peer_id)
	_try_stand(peer_id)


## Host: someone joined, send them everything that's built so far.
func _on_player_joined(peer_id: int) -> void:
	if trailer and multiplayer.is_server():
		_rpc_coupled.rpc_id(peer_id, str(trailer.get_path()))
	if not seated.is_empty() and multiplayer.is_server():
		_rpc_seated.rpc_id(peer_id, _seated_list())
	var list := []
	for cell: Vector3i in parts:
		list.append([cell, parts[cell].type, parts[cell].rot, parts[cell].chunks])
	_rpc_all_parts.rpc_id(peer_id, list)


func _try_place(cell: Vector3i, type: int, rotation_steps: int, peer_id := 1) -> void:
	if can_place(cell) and Parts.NAMES.has(type) and Progress.use_part(peer_id, type):
		_rpc_add_part.rpc(cell, type, posmod(rotation_steps, 4))


func _try_take(cell: Vector3i, peer_id := 1) -> void:
	if parts.has(cell):
		Progress.grant_field_part(peer_id, parts[cell].type) # Locked finds can go back on.
		_rpc_remove_part.rpc(cell)


func _set_simulating(on: bool) -> void:
	_simulating = on
	freeze = not on # Clients: frozen, moved by code (freeze_mode is kinematic).
	_snapshots.clear()
	engine_force = 0.0
	brake = 0.0


# --- Network: host -> clients -----------------------------------------------

func _broadcast_state() -> void:
	if not Network.is_online():
		return
	_rpc_state.rpc(Network.get_time(), frame_transform.origin,
			frame_transform.basis.get_rotation_quaternion(),
			linear_velocity, steering, driver_id, boosting)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_state(time: float, pos: Vector3, rot: Quaternion, vel: Vector3,
		steer: float, driver: int, boost: bool) -> void:
	_snapshots.append({t = time, pos = pos, rot = rot, vel = vel, steer = steer})
	if _snapshots.size() > 60:
		_snapshots.pop_front()
	driver_id = driver
	boosting = boost


# --- Network: building (host -> everyone, including the host itself) ---------

@rpc("authority", "call_local", "reliable")
func _rpc_add_part(cell: Vector3i, type: int, rotation_steps: int) -> void:
	_add_part(cell, type, rotation_steps, Parts.FULL_CHUNKS[type])
	_on_parts_changed()
	Sfx.play("clunk", frame_transform * Parts.cell_to_local(cell))


## Adds (or rebuilds) the part in a cell, with the chunks it has left.
func _add_part(cell: Vector3i, type: int, rotation_steps: int, chunks: int) -> void:
	if parts.has(cell):
		_remove_part_nodes(cell)
	var built := Parts.build(type, cell, rotation_steps, chunks)
	add_child(built.visual)
	for shape: CollisionShape3D in built.shapes:
		add_child(shape)
	if built.wheel:
		if is_trailer: # Trailer wheels just roll along.
			built.wheel.use_as_steering = false
			built.wheel.use_as_traction = false
		add_child(built.wheel)
	parts[cell] = {type = type, rot = rotation_steps, chunks = chunks, visual = built.visual,
			shapes = built.shapes, wheel = built.wheel, flame = built.flame, trail = built.trail}


@rpc("authority", "call_local", "reliable")
func _rpc_remove_part(cell: Vector3i) -> void:
	if parts.has(cell):
		_remove_part_nodes(cell)
		_on_parts_changed()
		Sfx.play("pop", frame_transform * Parts.cell_to_local(cell))


## Every machine: sparks (or a dust puff for a landing) where something hit.
@rpc("authority", "call_local", "unreliable")
func _rpc_crash_effects(at: Vector3, hit_side: Vector3, strength: float) -> void:
	var landing := hit_side.dot(Vector3.DOWN) > 0.7
	if landing or strength < 1.0:
		Effects.puff(at, Effects.DUST_COLOR, clampf(strength, 0.6, 1.5))
	if not landing or strength >= 1.0:
		Effects.sparks(at, -hit_side + Vector3.UP * 0.5, clampf(strength, 0.6, 2.0))
	var loudness := clampf(-10.0 + strength * 6.0, -10.0, 3.0)
	if landing:
		Sfx.play("thud", at, loudness)
	else:
		Sfx.play("crash_big" if strength >= 1.5 else "crash_small", at, loudness)
	crashed.emit(strength, at)


## A crash damaged some parts. Each entry is [cell, chunks it has left]; 0 means
## the part broke off. What came off flies away as loose debris (just for show).
@rpc("authority", "call_local", "reliable")
func _rpc_damage(damage: Array, velocity: Vector3) -> void:
	for entry: Array in damage:
		var cell: Vector3i = entry[0]
		var remaining: int = entry[1]
		if not parts.has(cell):
			continue
		var part: Dictionary = parts[cell]
		var where := frame_transform * Transform3D(Parts.rotation_basis(part.rot), Parts.cell_to_local(cell))
		Effects.puff(where.origin, Parts.COLORS[part.type].lightened(0.3), 0.7)
		Sfx.play("crunch", where.origin, -2.0 if remaining == 0 else -6.0)
		if remaining == 0 and not Parts.has_chunk_shapes(part.type):
			_throw_debris(Parts.build_debris(part.type, where, velocity + _toss()))
		else:
			for i in 8:
				if part.chunks & ~remaining & (1 << i):
					_throw_debris(Parts.build_chunk_debris(part.type, i, where, velocity + _toss()))
		if remaining == 0:
			_remove_part_nodes(cell)
		else:
			_add_part(cell, part.type, part.rot, remaining)
	_on_parts_changed()


func _throw_debris(debris: RigidBody3D) -> void:
	get_tree().current_scene.add_child(debris)
	get_tree().create_timer(DEBRIS_LIFETIME).timeout.connect(debris.queue_free)


static func _toss() -> Vector3:
	return Vector3(randf_range(-3, 3), randf_range(3, 6), randf_range(-3, 3))


## Host -> a player who just joined: the whole vehicle as it is now.
@rpc("authority", "call_remote", "reliable")
func _rpc_all_parts(list: Array) -> void:
	for cell: Vector3i in parts.keys():
		_remove_part_nodes(cell)
	for entry: Array in list:
		_add_part(entry[0], entry[1], entry[2], entry[3])
	_on_parts_changed()


func _remove_part_nodes(cell: Vector3i) -> void:
	var part: Dictionary = parts[cell]
	parts.erase(cell)
	# Take them out of the tree right away, so the rebuild below doesn't see them.
	var nodes: Array = [part.visual] + part.shapes
	if part.wheel:
		nodes.append(part.wheel)
	for node: Node in nodes:
		remove_child(node)
		node.queue_free()


func _on_parts_changed() -> void:
	var total := base_mass
	var block_chunks := {}
	for cell: Vector3i in parts:
		var part: Dictionary = parts[cell]
		# Chipped parts weigh less.
		total += Parts.MASS[part.type] * Parts.count_chunks(part.chunks) \
				/ Parts.count_chunks(Parts.FULL_CHUNKS[part.type])
		if part.type == Parts.Type.BLOCK:
			for i in 8:
				if part.chunks & (1 << i):
					block_chunks[Parts.chunk_grid_cell(cell, part.rot, i)] = true
	mass = total
	_check_hitch()
	_check_seats()
	_blocks_mesh.mesh = Parts.build_block_mesh(block_chunks, Parts.GRID_ORIGIN) \
			if not block_chunks.is_empty() else null
	_rebuild_walkable()
	part_boxes = _compute_part_boxes()
	if multiplayer.is_server() and _saves_design():
		Progress.store_design(name, design())


## Is this one of the crew's own (the garage's vehicle or trailer), whose
## parts are saved?
func _saves_design() -> bool:
	var scene := get_tree().current_scene
	return scene != null and get_parent() == scene and name in ["Vehicle", "Trailer"]


## The parts, for saving: each [x, y, z, type, rotation].
func design() -> Array:
	var list := []
	for cell: Vector3i in parts:
		list.append([cell.x, cell.y, cell.z, parts[cell].type, parts[cell].rot])
	return list


## Host: build the vehicle from a saved design (replacing what's on it).
## Anything that doesn't make sense (a part type that no longer exists, a
## spot off the grid) is skipped.
func apply_design(saved: Array) -> void:
	if not multiplayer.is_server():
		return
	var list := []
	var taken := {}
	for entry: Variant in saved:
		if not entry is Array or entry.size() < 5:
			continue
		var cell := Vector3i(int(entry[0]), int(entry[1]), int(entry[2]))
		var type := int(entry[3])
		if not Parts.NAMES.has(type) or cell in taken or cell != cell.clamp(build_min, build_max) \
				or (cell in RESERVED_CELLS and not is_trailer) or _is_bed_cell(cell):
			continue
		taken[cell] = true
		list.append([cell, type, posmod(int(entry[4]), 4), Parts.FULL_CHUNKS[type]])
	_rpc_all_parts(list) # Here...
	_rpc_all_parts.rpc(list) # ...and anyone already connected.


## Client: where the vehicle was INTERP_DELAY seconds ago, blended from snapshots.
func _sample_snapshots() -> Transform3D:
	if _snapshots.is_empty():
		return global_transform

	var render_time := Network.get_time() - INTERP_DELAY
	# Drop snapshots we no longer need (keep the last one before render_time).
	while _snapshots.size() >= 2 and _snapshots[1].t <= render_time:
		_snapshots.pop_front()

	var a: Dictionary = _snapshots[0]
	if render_time <= a.t:
		steering = a.steer
		return Transform3D(Basis(a.rot), a.pos) # Just joined: nothing older to blend from.

	if _snapshots.size() >= 2:
		var b: Dictionary = _snapshots[1]
		var span: float = b.t - a.t
		var f := clampf((render_time - a.t) / span, 0.0, 1.0) if span > 0.0 else 1.0
		steering = lerpf(a.steer, b.steer, f)
		# Hermite curve: follows the velocities too, so turns stay round.
		var pos := _hermite(a.pos, a.vel * span, b.pos, b.vel * span, f)
		return Transform3D(Basis(a.rot.slerp(b.rot, f)), pos)

	# Snapshots are late: carry on in a straight line for a moment.
	var ahead := minf(render_time - a.t, MAX_EXTRAPOLATION)
	steering = a.steer
	return Transform3D(Basis(a.rot), a.pos + a.vel * ahead)


static func _hermite(p0: Vector3, m0: Vector3, p1: Vector3, m1: Vector3, f: float) -> Vector3:
	var f2 := f * f
	var f3 := f2 * f
	return (2.0 * f3 - 3.0 * f2 + 1.0) * p0 + (f3 - 2.0 * f2 + f) * m0 \
			+ (-2.0 * f3 + 3.0 * f2) * p1 + (f3 - f2) * m1


# --- Network: clients -> host -----------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_hitch() -> void:
	_try_hitch(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_enter() -> void:
	_try_enter(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_exit() -> void:
	_try_exit(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_sit(cell: Vector3i) -> void:
	_try_sit(multiplayer.get_remote_sender_id(), cell)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_stand() -> void:
	_try_stand(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_reset() -> void:
	_reset_upright()


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_driver_input(throttle: float, steer: float, handbrake: bool, boost: bool) -> void:
	_apply_input(multiplayer.get_remote_sender_id(), throttle, steer, handbrake, boost)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_crank(cell: Vector3i, direction: int) -> void:
	_try_crank(multiplayer.get_remote_sender_id(), cell, direction)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_place(cell: Vector3i, type: int, rotation_steps: int) -> void:
	_try_place(cell, type, rotation_steps, multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_repair_part(cell: Vector3i) -> void:
	_try_repair_part(cell, multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_take(cell: Vector3i) -> void:
	_try_take(cell, multiplayer.get_remote_sender_id())


# --- Setup ------------------------------------------------------------------

func _build_walkable() -> void:
	walkable = AnimatableBody3D.new()
	walkable.name = "Walkable"
	walkable.top_level = true
	walkable.collision_layer = WALKABLE_LAYER
	walkable.collision_mask = 0
	# Move instantly when we set its transform, so players stepping this tick
	# collide with where the vehicle is now (players carry themselves; see player.gd).
	walkable.sync_to_physics = false
	walkable.add_to_group("rideable")
	walkable.set_meta("ride_frame", self) # Riders are placed relative to the vehicle.
	add_child(walkable)
	walkable.global_transform = global_transform
	_rebuild_walkable()


## Copy the vehicle's current collision shapes onto Walkable.
func _rebuild_walkable() -> void:
	for old in walkable.get_children():
		walkable.remove_child(old)
		old.queue_free()
	for child in get_children():
		if child is CollisionShape3D:
			walkable.add_child(child.duplicate())


func _compute_part_boxes() -> Array[AABB]:
	var boxes: Array[AABB] = []
	for child in get_children():
		if child is CollisionShape3D and child.shape:
			boxes.append(child.transform * child.shape.get_debug_mesh().get_aabb())
		elif child is VehicleWheel3D:
			# The wheel hangs below its mount point by the suspension's rest length.
			var center: Vector3 = child.position + Vector3.DOWN * child.wheel_rest_length
			var r: float = child.wheel_radius
			boxes.append(AABB(center - Vector3(0.2, r, r), Vector3(0.4, r * 2.0, r * 2.0)))
	return boxes


## If a player capsule standing at `feet` overlaps any part of this vehicle
## when the vehicle is at `frame`, returns how far to move it to get out (for
## each part, the shortest way: a side, the front or back, or up on top).
## Otherwise returns zero.
func push_out_of(feet: Vector3, frame: Transform3D, radius: float, height: float) -> Vector3:
	var to_local := frame.affine_inverse()
	var center := to_local * (feet + Vector3.UP * height * 0.5)
	var start := center
	# Standing exactly on top of a part is fine, so allow a hair of overlap there.
	var half := Vector3(radius, height * 0.5 - 0.05, radius)
	for part in part_boxes:
		var box := AABB(part.position - half, part.size + half * 2.0)
		if not box.has_point(center):
			continue
		var exits := [
			[Vector3.LEFT, center.x - box.position.x],
			[Vector3.RIGHT, box.end.x - center.x],
			[Vector3.FORWARD, center.z - box.position.z],
			[Vector3.BACK, box.end.z - center.z],
			[Vector3.UP, box.end.y - center.y], # Never down into the ground.
		]
		var best: Array = exits[0]
		for exit: Array in exits:
			if exit[1] < best[1]:
				best = exit
		center += best[0] * (best[1] + 0.02)
	return frame.basis * (center - start)
