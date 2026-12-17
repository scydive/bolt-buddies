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
## Building: a part can go anywhere on the vehicle, turned any way, as long as
## it doesn't overlap another part and touches one (or the bed): see
## can_place_part(). Each part has an id and a placement (a Transform3D in the
## vehicle's own space). Players ask the host to place or take a part; the host
## checks it and tells everyone (_rpc_add_part / _rpc_remove_part). Each part's collision shapes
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
## Parts may touch, and overlap by a hair (m): placing by hand isn't exact.
const OVERLAP_ALLOWANCE := 0.03
## How close a new part must come to another (or the bed) to hold on to it (m).
const ATTACH_REACH := 0.06
## ...and how much of its face must rest against it, from each edge (m).
const ATTACH_MARGIN := 0.1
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
## Who sits in the Seat parts: peer id -> part id. Decided by the host.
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
## id (int) -> {type, placement (Transform3D, vehicle space), chunks, visual,
## shapes, wheel, flame, trail}. The host hands out the ids.
var parts := {}
## Are the boosters firing? (Host: from the driver. Clients: from snapshots.)
var boosting := false
## Vehicle: the trailer coupled to us. Trailer: the vehicle we're coupled to.
## (Every machine; the host decides.)
var trailer: Vehicle = null
var towed_by: Vehicle = null
## Host: the ball joint to our trailer, and the hitch it's on.
var _joint: PinJoint3D = null
var _hitch_id := 0
## Host: the id the next new part gets.
var _next_part_id := 1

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
## Host: part id -> {direction, age}: the winches players are cranking.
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


## Vehicle: where the ball of the hitch part `id` is, in our own space.
func hitch_ball_local(id: int) -> Vector3:
	return parts[id].placement * Parts.HITCH_BALL


## Vehicle: the hitch whose ball is nearest `world_position` within `reach`
## (its part id), or null.
func hitch_near(world_position: Vector3, reach: float) -> Variant:
	var best: Variant = null
	var best_distance := reach
	for id: int in parts:
		if parts[id].type != Parts.Type.HITCH:
			continue
		var distance := (frame_transform * hitch_ball_local(id)).distance_to(world_position)
		if distance < best_distance:
			best_distance = distance
			best = id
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


## Vehicle: where a trailer coupled to the hitch `id` goes, straight behind
## us, if we stood at `at`.
func trailer_transform_behind(at: Transform3D, a_trailer: Vehicle, id: Variant) -> Transform3D:
	var ball := at * (hitch_ball_local(id) if id != null and parts.has(id) else Vector3(0, -0.32, -3.5))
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
	var id: Variant = vehicle.hitch_near(coupler, HITCH_SNAP)
	if id != null:
		vehicle._couple(self, id)


## Host: join `a_trailer` to the hitch part `id`: slide its coupler onto the
## ball, then a ball joint holds them together.
func _couple(a_trailer: Vehicle, id: int) -> void:
	# The live transforms, not frame_transform: either body may have just been moved.
	var ball := global_transform * hitch_ball_local(id)
	var shift := ball - a_trailer.global_transform * a_trailer.coupler_point
	a_trailer._teleport(Transform3D(a_trailer.global_basis, a_trailer.global_position + shift))
	_hitch_id = id
	_make_joint(a_trailer)
	_rpc_coupled.rpc(str(a_trailer.get_path()))


func _make_joint(a_trailer: Vehicle) -> void:
	if _joint:
		_joint.free() # Right away: the old one would pull the trailer back to where it was.
	_joint = PinJoint3D.new()
	_joint.name = "Hitch"
	add_child(_joint)
	_joint.global_position = global_transform * hitch_ball_local(_hitch_id)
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
	trailer._teleport(trailer_transform_behind(global_transform, trailer, _hitch_id))
	_make_joint(trailer)


## Host: the hitch we tow with broke off or was taken off: let go of the trailer.
func _check_hitch() -> void:
	if trailer and multiplayer.is_server() \
			and (not parts.has(_hitch_id) or parts[_hitch_id].type != Parts.Type.HITCH):
		_uncouple()


# --- Seats (Seat parts: anyone can sit in one) --------------------------------

## Where a player in the seat part `id` goes: their feet, facing the way the
## seat faces (+Z of the result).
func seat_part_transform(id: int) -> Transform3D:
	if not parts.has(id):
		return frame_transform
	var placement: Transform3D = parts[id].placement
	return frame_transform * placement * Transform3D(Basis(), Parts.SEAT_POINT)


## The free seat nearest `position_` within SEAT_REACH (its part id), or null.
func free_seat_near(position_: Vector3) -> Variant:
	var taken := seated.values()
	var best: Variant = null
	var best_distance := SEAT_REACH
	for id: int in parts:
		if parts[id].type != Parts.Type.SEAT or id in taken:
			continue
		var distance := seat_part_transform(id).origin.distance_to(position_)
		if distance < best_distance:
			best = id
			best_distance = distance
	return best


## The seat `peer_id` sits in here, or null.
func seat_of(peer_id: int) -> Variant:
	return seated.get(peer_id)


func request_sit(id: int) -> void:
	if multiplayer.is_server():
		_try_sit(multiplayer.get_unique_id(), id)
	else:
		_rpc_request_sit.rpc_id(1, id)


func request_stand() -> void:
	if multiplayer.is_server():
		_try_stand(multiplayer.get_unique_id())
	else:
		_rpc_request_stand.rpc_id(1)


func _try_sit(peer_id: int, id: int) -> void:
	if not parts.has(id) or parts[id].type != Parts.Type.SEAT or id in seated.values():
		return
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if vehicle.driver_id == peer_id or vehicle.seated.has(peer_id):
			return # One place at a time.
	var players := get_tree().current_scene.get_node_or_null("Players")
	var player := players.get_node_or_null(str(peer_id)) as Node3D if players else null
	if player == null or player.global_position.distance_to(seat_part_transform(id).origin) > SEAT_REACH + 1.5:
		return
	seated[peer_id] = id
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
		var id: int = seated[peer_id]
		if not parts.has(id) or parts[id].type != Parts.Type.SEAT:
			seated.erase(peer_id)
			changed = true
	if changed:
		_rpc_seated.rpc(_seated_list())


func _seated_list() -> Array:
	var list := []
	for peer_id: int in seated:
		list.append([peer_id, seated[peer_id]])
	return list


## Everyone: who sits where now ([peer id, part id] pairs).
@rpc("authority", "call_local", "reliable")
func _rpc_seated(list: Array) -> void:
	seated.clear()
	var heard := {}
	for entry: Array in list:
		seated[entry[0]] = entry[1]
		heard[entry[0]] = entry[1]
		if _seats_heard.get(entry[0]) != entry[1]: # Someone just sat down.
			Sfx.play("squish", seat_part_transform(entry[1]).origin, -4.0)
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
	for id: int in parts:
		list.append([id, parts[id].type, parts[id].placement, Parts.FULL_CHUNKS[parts[id].type]])
	_rpc_all_parts(list) # It only goes to the others.
	_rpc_all_parts.rpc(list)


## Fix one part's dents (the wrench). Anyone may ask; the host checks.
func request_repair_part(id: int) -> void:
	if multiplayer.is_server():
		_try_repair_part(id, multiplayer.get_unique_id())
	else:
		_rpc_request_repair_part.rpc_id(1, id)


func is_part_damaged(id: int) -> bool:
	return parts.has(id) and parts[id].chunks != Parts.FULL_CHUNKS[parts[id].type]


## Where part `id` is in the world (as shown this frame).
func part_position(id: int) -> Vector3:
	return get_global_transform_interpolated() * parts[id].placement.origin if parts.has(id) \
			else global_position


func _try_repair_part(id: int, peer_id: int) -> void:
	if not is_part_damaged(id):
		return
	var players := get_tree().current_scene.get_node_or_null("Players")
	var player := players.get_node_or_null(str(peer_id)) as Node3D if players else null
	var at: Vector3 = frame_transform * parts[id].placement.origin
	if player == null or player.global_position.distance_to(at) > Tools.REACH + 2.0:
		return
	_rpc_part_repaired.rpc(id)


@rpc("authority", "call_local", "reliable")
func _rpc_part_repaired(id: int) -> void:
	if not parts.has(id):
		return
	var part: Dictionary = parts[id]
	_add_part(id, part.type, part.placement, Parts.FULL_CHUNKS[part.type])
	_on_parts_changed()
	Effects.confetti(part_position(id))
	Sfx.play("clunk", part_position(id), 0.0, 1.2)


## Host: put the vehicle back at respawn_transform (the last checkpoint).
func reset_to_checkpoint() -> void:
	_teleport(respawn_transform)


## The driver calls this every physics tick.
func send_input(throttle: float, steer: float, handbrake: bool, boost: bool) -> void:
	if multiplayer.is_server():
		_apply_input(multiplayer.get_unique_id(), throttle, steer, handbrake, boost)
	else:
		_rpc_driver_input.rpc_id(1, throttle, steer, handbrake, boost)


## A player standing at the winch part `id` calls this every physics tick while
## they crank it: `direction` 1 reels in, -1 lets out.
func send_crank(id: int, direction: int) -> void:
	if multiplayer.is_server():
		_try_crank(multiplayer.get_unique_id(), id, direction)
	else:
		_rpc_crank.rpc_id(1, id, direction)


## Where the drum of winch part `id` is, in our own space.
func winch_drum_local(id: int) -> Vector3:
	return parts[id].placement * Parts.WINCH_DRUM


## Where the drum of winch part `id` is, in the world (for prompts).
func winch_drum_position(id: int) -> Vector3:
	return get_global_transform_interpolated() * winch_drum_local(id) if parts.has(id) else global_position


## The winch nearest `position` within WINCH_REACH (its part id), or null.
func winch_near(position_: Vector3) -> Variant:
	var best: Variant = null
	var best_distance := WINCH_REACH
	for id: int in parts:
		if parts[id].type != Parts.Type.WINCH:
			continue
		var distance := (frame_transform * winch_drum_local(id)).distance_to(position_)
		if distance < best_distance:
			best_distance = distance
			best = id
	return best


## The winch whose drum is at `point` (vehicle space), or -1. (Ropes remember
## the drum by where it is.)
func _winch_at(point: Vector3) -> int:
	for id: int in parts:
		if parts[id].type == Parts.Type.WINCH and winch_drum_local(id).distance_to(point) < 0.05:
			return id
	return -1


## Turn the drum of the winch at `point` (vehicle space) by `rope_change` metres
## of rope, so you can see it work. Just for show, on every machine.
func spin_winch(point: Vector3, rope_change: float) -> void:
	var id := _winch_at(point)
	if id == -1:
		return
	var drum: Node3D = parts[id].visual.find_child("Drum", true, false)
	if drum:
		drum.rotate_object_local(Vector3.UP, rope_change / 0.2)
	# The ratchet clicks as the drum turns.
	_winch_turned += absf(rope_change)
	if _winch_turned > 0.12:
		_winch_turned = 0.0
		Sfx.play("tick", global_transform * point, -6.0)


# --- Building API (called by the local player) -------------------------------

## Can a part of `type` go at `placement` (vehicle space)? It must be inside
## the build area, must not overlap another part, the bed or the driver's spot,
## and must touch another part or the bed. (The host checks again before
## placing.) `ignore_id`: a part to leave out (one being moved).
func can_place_part(type: int, placement: Transform3D, ignore_id := -1) -> bool:
	if not Parts.NAMES.has(type):
		return false
	placement = Parts.clean_placement(type, placement)
	var cell := (placement.origin - Parts.GRID_ORIGIN) / Parts.CELL_SIZE
	var low := Vector3(build_min) - Vector3.ONE * 0.5
	var high := Vector3(build_max) + Vector3.ONE * 0.5
	if cell != cell.clamp(low, high):
		return false
	var solids := _boxes(placement, Parts.solids(type), -OVERLAP_ALLOWANCE)
	# What it holds on with: its mount (the space it takes on the grid) and its
	# solid bits, reaching a little further than they are. Face to face only:
	# each box reaches out along one axis and pulls in along the other two, so
	# just touching along an edge or a corner doesn't count.
	var holds := []
	for axis in 3:
		var grow := Vector3.ONE * -ATTACH_MARGIN
		grow[axis] = ATTACH_REACH
		holds.append_array(_boxes(placement, Parts.mounts(type) + Parts.solids(type), grow))
	var touching := false
	for fixed: Array in _fixed_boxes():
		if _any_overlap(solids, [[fixed[0], fixed[1] - Vector3.ONE * OVERLAP_ALLOWANCE]]):
			return false # In the bed, or in the driver's spot.
		if not touching and not fixed[2] and _any_overlap(holds, [fixed]):
			touching = true # Sits on the bed.
	for id: int in parts:
		if id == ignore_id:
			continue
		var part: Dictionary = parts[id]
		if _any_overlap(solids, _boxes(part.placement, Parts.solids(part.type), -OVERLAP_ALLOWANCE)):
			return false
		if not touching:
			touching = _any_overlap(holds,
					_boxes(part.placement, Parts.mounts(part.type) + Parts.solids(part.type), 0.0))
	return touching


## Can a part go in grid cell `cell` (turned `rotation_steps`)? (Building out
## in the field snaps to the grid.)
func can_place(cell: Vector3i, type := Parts.Type.BLOCK, rotation_steps := 0) -> bool:
	return can_place_part(type, Parts.cell_placement(cell, rotation_steps))


## Boxes [placement, half size] of `boxes` ([centre, size] in part space) of a
## part at `placement`, grown by `grow` on every side (negative shrinks; a
## Vector3 grows each axis by its own amount).
func _boxes(placement: Transform3D, boxes: Array, grow: Variant) -> Array:
	var result := []
	var basis_ := placement.basis.orthonormalized()
	var growth: Vector3 = grow if grow is Vector3 else Vector3.ONE * float(grow)
	for box: Array in boxes:
		var half: Vector3 = (box[1] * 0.5 + growth).max(Vector3.ONE * 0.01)
		result.append([Transform3D(basis_, placement * box[0]), half])
	return result


static func _any_overlap(a: Array, b: Array) -> bool:
	for box_a: Array in a:
		for box_b: Array in b:
			if Parts.boxes_overlap(box_a[0], box_a[1], box_b[0], box_b[1]):
				return true
	return false


## The bits of the vehicle that aren't parts: the bed (parts sit on it) and the
## driver's spot (kept free). Each [placement, half size, is_driver_spot].
func _fixed_boxes() -> Array:
	var bed_center := Parts.GRID_ORIGIN + Vector3(0, -Parts.CELL_SIZE, 0)
	var boxes := [[Transform3D(Basis(), bed_center),
			Vector3(1.5, 0.5, bed_half_length + 0.5) * Parts.CELL_SIZE, false]]
	if not is_trailer:
		for cell: Vector3i in RESERVED_CELLS:
			boxes.append([Transform3D(Basis(), Parts.cell_to_local(cell)), Vector3.ONE * 0.5, true])
	return boxes


## Where a part of `type` goes when placed against a surface: the point and
## normal where the aim hit (vehicle space), on part `against_id` (-1: the bed
## or the body). The new part's side touches that face. `turn` is how it's
## turned (vehicle space, or relative to the face's part if `relative`); along
## the face it snaps to `step` metres (0: no snapping) in that part's frame.
func placement_against(type: int, point: Vector3, normal: Vector3, against_id: int,
		turn: Basis, step := Parts.CELL_SIZE, relative := false) -> Transform3D:
	var frame := Transform3D(Basis(), Parts.GRID_ORIGIN)
	if parts.has(against_id):
		frame = parts[against_id].placement
		frame.basis = frame.basis.orthonormalized()
	# Which face of that part we hit: the one its normal is closest to.
	var local_normal := frame.basis.inverse() * normal
	var axis := 0
	for i in 3:
		if absf(local_normal[i]) > absf(local_normal[axis]):
			axis = i
	var face := Vector3.ZERO
	face[axis] = signf(local_normal[axis])
	var face_normal := frame.basis * face
	var on_face := frame.affine_inverse() * point
	if step > 0.0:
		for i in 3:
			if i != axis:
				on_face[i] = roundf(on_face[i] / step) * step
	var surface := frame * on_face
	var basis_ := frame.basis * turn if relative else turn
	basis_ = Parts.clean_placement(type, Transform3D(basis_, Vector3.ZERO)).basis
	var out := Parts.reach(type, basis_.inverse() * -face_normal)
	# Round off the last hair, so parts lined up on the grid stay exactly on it.
	return Transform3D(basis_, (surface + face_normal * out).snapped(Vector3.ONE * 0.001))


## The part whose collision shape is shape number `shape_index` of `body` (this
## vehicle, or its Walkable copy), or -1 for none (the bed, the body).
func part_of_shape(body: CollisionObject3D, shape_index: int) -> int:
	if shape_index < 0:
		return -1
	var owner_id := body.shape_find_owner(shape_index)
	var shape := body.shape_owner_get_owner(owner_id) as Node
	return int(shape.get_meta("part_id", -1)) if shape else -1


## The part whose mount (the space it holds on with) is at `point` (vehicle
## space), or -1.
func part_at_point(point: Vector3) -> int:
	for id: int in parts:
		var part: Dictionary = parts[id]
		for box: Array in _boxes(part.placement, Parts.mounts(part.type), 0.0):
			var inside: Vector3 = (box[0].affine_inverse() * point).abs()
			if inside.x <= box[1].x and inside.y <= box[1].y and inside.z <= box[1].z:
				return id
	return -1


## The part of `type` at `placement` (give or take a hair), or -1.
func part_matching(type: int, placement: Transform3D) -> int:
	placement = Parts.clean_placement(type, placement)
	for id: int in parts:
		var part: Dictionary = parts[id]
		if part.type == type and part.placement.origin.distance_to(placement.origin) < 0.02 \
				and _same_turn(part.placement.basis, placement.basis):
			return id
	return -1


static func _same_turn(a: Basis, b: Basis) -> bool:
	return a.x.dot(b.x) > 0.999 and a.y.dot(b.y) > 0.999 and a.z.dot(b.z) > 0.999


## The part in grid cell `cell`, or -1. (Parts that were placed on the grid.)
func part_at_cell(cell: Vector3i) -> int:
	var at := Parts.cell_to_local(cell)
	for id: int in parts:
		if parts[id].placement.origin.distance_to(at) < 0.05:
			return id
	return -1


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


## The type of part `id`, or -1 if there's none.
func part_type_at(id: int) -> int:
	return parts[id].type if parts.has(id) else -1


func request_place(type: Parts.Type, placement: Transform3D) -> void:
	if multiplayer.is_server():
		_try_place_part(type, placement)
	else:
		_rpc_request_place.rpc_id(1, type, placement)


func request_take(id: int) -> void:
	if multiplayer.is_server():
		_try_take(id)
	else:
		_rpc_request_take.rpc_id(1, id)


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
	for part: Dictionary in parts.values():
		if not Parts.is_thruster(part.type) or speed >= Parts.thrust_max_speed(part.type):
			continue
		var push: Vector3 = (part.placement.basis * Vector3.BACK).normalized()
		apply_force(global_basis * push * Parts.thrust(part.type),
				global_basis * part.placement.origin)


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
	for id: int in parts:
		var part: Dictionary = parts[id]
		for i in 8:
			if part.chunks & (1 << i):
				var where: Vector3 = part.placement.origin
				if Parts.has_chunk_shapes(part.type):
					where = part.placement * Parts.chunk_offset(i, part.type)
				chunks.append({id = id, bit = 1 << i, where = where})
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

	var left := {} # part id -> chunks it still has
	for i in mini(count, chunks.size()):
		var id: int = chunks[i].id
		left[id] = left.get(id, parts[id].chunks) & ~chunks[i].bit
	var damage := []
	for id: int in left:
		var type: int = parts[id].type
		# Mostly gone? Then the rest breaks off too.
		var remaining: int = left[id] if Parts.count_chunks(left[id]) >= Parts.MIN_CHUNKS[type] else 0
		damage.append([id, remaining])
	_rpc_damage.rpc(damage, velocity_before)


## Where the vehicle was hit, in its own space: its furthest point on that side
## (a part, or the bed if there's nothing further out).
func _impact_point(hit_side: Vector3) -> Vector3:
	var best := Vector3(hit_side.x * 1.5, hit_side.y * 0.3, hit_side.z * 2.5)
	for part: Dictionary in parts.values():
		var where: Vector3 = part.placement.origin + hit_side * 0.5
		if where.dot(hit_side) > best.dot(hit_side):
			best = where
	return best


## Every frame tick: wheels on the ground at speed kick up dust. Every machine
## checks for itself with a short ray under each wheel.
func _update_dust() -> void:
	for id: int in _dust.keys():
		var wheel: Variant = _dust[id][0] # May have been freed (a wheel taken off).
		if not is_instance_valid(wheel) or (wheel as Node).get_parent() != self:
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
	for id: int in parts:
		if parts[id].type != Parts.Type.WINCH:
			continue
		var drum := winch_drum_local(id)
		if drum.distance_to(point) < best_distance:
			best_distance = drum.distance_to(point)
			best = drum
	return best


## Is there (still) a winch with its drum at `point` (vehicle space)?
func has_winch_at(point: Vector3) -> bool:
	return _winch_at(point) != -1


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
func _try_crank(peer_id: int, id: int, direction: int) -> void:
	if not parts.has(id) or parts[id].type != Parts.Type.WINCH:
		return
	var players := get_tree().current_scene.get_node_or_null("Players")
	var player := players.get_node_or_null(str(peer_id)) as Node3D if players else null
	if player == null:
		return
	var drum := frame_transform * winch_drum_local(id)
	if drum.distance_to(player.global_position + Vector3.UP) > WINCH_REACH + 1.5: # Allowing for lag.
		return
	_cranks[id] = {direction = clampi(direction, -1, 1), age = 0.0}


## Host: reel the ropes of every winch someone is cranking.
func _turn_winches(delta: float) -> void:
	if _cranks.is_empty():
		return
	var ropes := Ropes.find(get_tree())
	for id: int in _cranks.keys():
		var crank: Dictionary = _cranks[id]
		crank.age += delta
		if crank.age > CRANK_TIMEOUT or not parts.has(id) or parts[id].type != Parts.Type.WINCH:
			_cranks.erase(id)
		elif ropes:
			ropes.reel(self, winch_drum_local(id), -crank.direction * WINCH_SPEED * delta)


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
	_rpc_all_parts.rpc_id(peer_id, _parts_list())


## Every part as [id, type, placement, chunks] (for _rpc_all_parts).
func _parts_list() -> Array:
	var list := []
	for id: int in parts:
		list.append([id, parts[id].type, parts[id].placement, parts[id].chunks])
	return list


## Host: put a part on if it fits (and the crew has one).
func _try_place_part(type: int, placement: Transform3D, peer_id := 1) -> void:
	if not Parts.NAMES.has(type) or not placement.is_finite():
		return
	placement = Parts.clean_placement(type, placement)
	if can_place_part(type, placement) and Progress.use_part(peer_id, type):
		var id := _next_part_id
		_next_part_id += 1
		_rpc_add_part.rpc(id, type, placement)


## Host: put a part in grid cell `cell`, turned `rotation_steps` quarter turns.
func _try_place(cell: Vector3i, type: int, rotation_steps: int, peer_id := 1) -> void:
	_try_place_part(type, Parts.cell_placement(cell, rotation_steps), peer_id)


func _try_take(id: int, peer_id := 1) -> void:
	if parts.has(id):
		Progress.grant_field_part(peer_id, parts[id].type) # Locked finds can go back on.
		_rpc_remove_part.rpc(id)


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
func _rpc_add_part(id: int, type: int, placement: Transform3D) -> void:
	if not Parts.NAMES.has(type):
		return
	_add_part(id, type, placement, Parts.FULL_CHUNKS[type])
	_on_parts_changed()
	Sfx.play("clunk", frame_transform * placement.origin)


## Adds (or rebuilds) part `id`, with the chunks it has left.
func _add_part(id: int, type: int, placement: Transform3D, chunks: int) -> void:
	if parts.has(id):
		_remove_part_nodes(id)
	placement = Parts.clean_placement(type, placement)
	var built := Parts.build(type, placement, chunks, id)
	for shape: CollisionShape3D in built.shapes:
		shape.set_meta("part_id", id)
	add_child(built.visual)
	for shape: CollisionShape3D in built.shapes:
		add_child(shape)
	if built.wheel:
		if is_trailer: # Trailer wheels just roll along.
			built.wheel.use_as_steering = false
			built.wheel.use_as_traction = false
		add_child(built.wheel)
	parts[id] = {type = type, placement = placement, chunks = chunks, visual = built.visual,
			shapes = built.shapes, wheel = built.wheel, flame = built.flame, trail = built.trail}
	_next_part_id = maxi(_next_part_id, id + 1)


@rpc("authority", "call_local", "reliable")
func _rpc_remove_part(id: int) -> void:
	if parts.has(id):
		var at: Vector3 = frame_transform * parts[id].placement.origin
		_remove_part_nodes(id)
		_on_parts_changed()
		Sfx.play("pop", at)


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


## A crash damaged some parts. Each entry is [part id, chunks it has left]; 0 means
## the part broke off. What came off flies away as loose debris (just for show).
@rpc("authority", "call_local", "reliable")
func _rpc_damage(damage: Array, velocity: Vector3) -> void:
	for entry: Array in damage:
		var id: int = entry[0]
		var remaining: int = entry[1]
		if not parts.has(id):
			continue
		var part: Dictionary = parts[id]
		var where: Transform3D = frame_transform * part.placement
		Effects.puff(where.origin, Parts.COLORS[part.type].lightened(0.3), 0.7)
		Sfx.play("crunch", where.origin, -2.0 if remaining == 0 else -6.0)
		if remaining == 0 and not Parts.has_chunk_shapes(part.type):
			_throw_debris(Parts.build_debris(part.type, where, velocity + _toss()))
		else:
			for i in 8:
				if part.chunks & ~remaining & (1 << i):
					_throw_debris(Parts.build_chunk_debris(part.type, i, where, velocity + _toss()))
		if remaining == 0:
			_remove_part_nodes(id)
		else:
			_add_part(id, part.type, part.placement, remaining)
	_on_parts_changed()


func _throw_debris(debris: RigidBody3D) -> void:
	get_tree().current_scene.add_child(debris)
	get_tree().create_timer(DEBRIS_LIFETIME).timeout.connect(debris.queue_free)


static func _toss() -> Vector3:
	return Vector3(randf_range(-3, 3), randf_range(3, 6), randf_range(-3, 3))


## Host -> a player who just joined: the whole vehicle as it is now.
@rpc("authority", "call_remote", "reliable")
func _rpc_all_parts(list: Array) -> void:
	for id: int in parts.keys():
		_remove_part_nodes(id)
	for entry: Array in list:
		if Parts.NAMES.has(entry[1]):
			_add_part(entry[0], entry[1], entry[2], entry[3])
	_on_parts_changed()


func _remove_part_nodes(id: int) -> void:
	var part: Dictionary = parts[id]
	parts.erase(id)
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
	for part: Dictionary in parts.values():
		# Chipped parts weigh less.
		total += Parts.MASS[part.type] * Parts.count_chunks(part.chunks) \
				/ Parts.count_chunks(Parts.FULL_CHUNKS[part.type])
		# Blocks on the grid melt together into one smooth shape. (Ones off the
		# grid draw themselves.)
		if Parts.is_blocky(part.type) and Parts.is_grid_aligned(part.placement, part.type):
			for i in Parts.chunk_count(part.type):
				if part.chunks & (1 << i):
					block_chunks[Parts.chunk_grid_cell(part.placement, i, part.type)] = true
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


## The parts, for saving: each [type, x, y, z, qx, qy, qz, qw] (where it is
## and how it's turned, in the vehicle's space).
func design() -> Array:
	var list := []
	var ids := parts.keys()
	ids.sort() # In the order they were built, so they load back the same.
	for id: int in ids:
		var placement: Transform3D = parts[id].placement
		var turn := placement.basis.get_rotation_quaternion()
		list.append([parts[id].type, _round(placement.origin.x), _round(placement.origin.y),
				_round(placement.origin.z), _round(turn.x), _round(turn.y), _round(turn.z), _round(turn.w)])
	return list


static func _round(value: float) -> float:
	return snappedf(value, 0.0001)


## Host: build the vehicle from a saved design (replacing what's on it).
## Anything that doesn't make sense (a part type that no longer exists, a
## part that doesn't fit) is skipped. Old saves ([x, y, z, type, rotation] on
## the grid) still load.
func apply_design(saved: Array) -> void:
	if not multiplayer.is_server():
		return
	for id: int in parts.keys():
		_remove_part_nodes(id)
	var list := []
	var next_id := 1
	for entry: Variant in saved:
		if not entry is Array:
			continue
		var type := -1
		var placement := Transform3D()
		if entry.size() == 5: # The old grid format.
			type = int(entry[3])
			placement = Parts.cell_placement(Vector3i(int(entry[0]), int(entry[1]), int(entry[2])),
					posmod(int(entry[4]), 4))
		elif entry.size() == 8:
			type = int(entry[0])
			var turn := Quaternion(float(entry[4]), float(entry[5]), float(entry[6]), float(entry[7]))
			if not turn.is_finite() or turn.length() < 0.5:
				continue
			placement = Transform3D(Basis(turn.normalized()),
					Vector3(float(entry[1]), float(entry[2]), float(entry[3])))
		else:
			continue
		if not Parts.NAMES.has(type) or not placement.is_finite():
			continue
		placement = Parts.clean_placement(type, placement)
		# Check each against the ones before it (in the order they were built).
		if not can_place_part(type, placement):
			continue
		_add_part(next_id, type, placement, Parts.FULL_CHUNKS[type])
		list.append([next_id, type, placement, Parts.FULL_CHUNKS[type]])
		next_id += 1
	_next_part_id = next_id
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
func _rpc_request_sit(id: int) -> void:
	_try_sit(multiplayer.get_remote_sender_id(), id)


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
func _rpc_crank(id: int, direction: int) -> void:
	_try_crank(multiplayer.get_remote_sender_id(), id, direction)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_place(type: int, placement: Transform3D) -> void:
	_try_place_part(type, placement, multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_repair_part(id: int) -> void:
	_try_repair_part(id, multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_take(id: int) -> void:
	_try_take(id, multiplayer.get_remote_sender_id())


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
