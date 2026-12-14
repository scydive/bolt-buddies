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
## Forward is +Z (Godot's VehicleBody3D convention).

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

## Peer id of the driver, or 0 when the seat is free. Decided by the host.
var driver_id := 0
## Where the vehicle is this tick: what players stand on and are placed relative to.
var frame_transform := Transform3D.IDENTITY
## The invisible body players stand on. In the "rideable" group.
var walkable: AnimatableBody3D
## One box per part (each collision shape and wheel), in the vehicle's own space.
## Players use these to get out of the way when the vehicle drives into them.
var part_boxes: Array[AABB] = []
## How fast the vehicle moved this tick (world space). Same on every machine.
var frame_velocity := Vector3.ZERO

var _throttle := 0.0
var _steer := 0.0
var _handbrake := false
var _input_age := 0.0
var _snapshots: Array[Dictionary] = []
var _start_transform: Transform3D
var _simulating := true

@onready var driver_seat: Marker3D = $DriverSeat
@onready var exit_point: Marker3D = $ExitPoint
@onready var seat_prompt: Label3D = $DriverSeat/Prompt


func _ready() -> void:
	add_to_group("vehicles")
	_start_transform = global_transform
	frame_transform = global_transform
	_build_walkable()
	part_boxes = _compute_part_boxes()
	seat_prompt.visible = false
	Network.player_left.connect(_on_player_left)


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
	# Capped, so a teleport (reset/respawn) doesn't count as a 1000 km/h hit.
	frame_velocity = ((frame_transform.origin - previous_frame.origin) / delta).limit_length(40.0)


# --- Driver seat API (called by the local player) ---------------------------

func seat_transform() -> Transform3D:
	return frame_transform * driver_seat.transform


func exit_transform() -> Transform3D:
	return frame_transform * exit_point.transform


func can_reach_seat(position_: Vector3) -> bool:
	return driver_id == 0 and position_.distance_to(seat_transform().origin) < SEAT_REACH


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


## The driver calls this every physics tick.
func send_input(throttle: float, steer: float, handbrake: bool) -> void:
	if multiplayer.is_server():
		_apply_input(multiplayer.get_unique_id(), throttle, steer, handbrake)
	else:
		_rpc_driver_input.rpc_id(1, throttle, steer, handbrake)


# --- Host: simulation -------------------------------------------------------

func _simulate(delta: float) -> void:
	_input_age += delta
	if driver_id == 0 or _input_age > INPUT_TIMEOUT:
		_throttle = 0.0
		_steer = 0.0
		_handbrake = false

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

	if global_position.y < FALL_RESET_HEIGHT:
		_teleport(_start_transform)


func _predict_transform(delta: float) -> Transform3D:
	var basis_ := global_basis
	var spin := angular_velocity * delta
	if spin.length_squared() > 1e-10:
		basis_ = Basis(spin.normalized(), spin.length()) * basis_
	return Transform3D(basis_.orthonormalized(), global_position + linear_velocity * delta)


func _apply_input(sender: int, throttle: float, steer: float, handbrake: bool) -> void:
	if sender != driver_id:
		return
	_throttle = clampf(throttle, -1.0, 1.0)
	_steer = clampf(steer, -1.0, 1.0)
	_handbrake = handbrake
	_input_age = 0.0


func _try_enter(peer_id: int) -> void:
	if driver_id == 0:
		driver_id = peer_id
		_input_age = 0.0


func _try_exit(peer_id: int) -> void:
	if driver_id == peer_id:
		driver_id = 0


func _reset_upright() -> void:
	var forward := global_basis.z
	var yaw := atan2(forward.x, forward.z)
	_teleport(Transform3D(Basis(Vector3.UP, yaw), global_position + Vector3.UP * 1.5))


func _teleport(target: Transform3D) -> void:
	global_transform = target
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()


func _on_player_left(peer_id: int) -> void:
	_try_exit(peer_id)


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
			linear_velocity, steering, driver_id)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_state(time: float, pos: Vector3, rot: Quaternion, vel: Vector3,
		steer: float, driver: int) -> void:
	_snapshots.append({t = time, pos = pos, rot = rot, vel = vel, steer = steer})
	if _snapshots.size() > 60:
		_snapshots.pop_front()
	driver_id = driver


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
func _rpc_request_enter() -> void:
	_try_enter(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_exit() -> void:
	_try_exit(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_reset() -> void:
	_reset_upright()


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_driver_input(throttle: float, steer: float, handbrake: bool) -> void:
	_apply_input(multiplayer.get_remote_sender_id(), throttle, steer, handbrake)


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
	for child in get_children():
		if child is CollisionShape3D:
			walkable.add_child(child.duplicate())
	add_child(walkable)
	walkable.global_transform = global_transform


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
