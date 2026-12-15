class_name Loot
extends RigidBody3D
## A valuable the crew can carry, load onto the vehicle and bring home.
##
## Loot is a real physics object, simulated by the host (like the vehicle):
## it slides around the bed, bounces out on bumps and falls off in crashes.
## Clients are frozen and play back the host's snapshots (sent by the
## LootManager), shown INTERP_DELAY in the past like the vehicle, so loot
## riding on the vehicle stays put on it on every screen.
##
## Carrying: a player asks the host to pick it up. While carried it has no
## collision and every machine shows it over the carrier's head. Dropping or
## throwing: the carrier tells the host where and how fast, relative to the
## vehicle they ride (if any), so it lands where they meant even at speed.
##
## Loot that falls off the map goes back to where it started.

enum Kind { GOLD_BAR, CRATE, GEM }

## size: the collision box; value: what it's worth at the finish.
const KINDS := {
	Kind.GOLD_BAR: {name = "Gold Bar", size = Vector3(0.5, 0.22, 0.28), mass = 12.0, value = 10,
			color = Color(1.0, 0.78, 0.2), metal = true},
	Kind.CRATE: {name = "Crate", size = Vector3(0.75, 0.75, 0.75), mass = 20.0, value = 25,
			color = Color(0.72, 0.5, 0.28), metal = false},
	Kind.GEM: {name = "Big Gem", size = Vector3(0.5, 0.6, 0.5), mass = 15.0, value = 50,
			color = Color(0.3, 0.9, 1.0), metal = false},
}
## Physics layer 5 "loot" (bit value 16). Loot hits the world, vehicles and other loot.
const LOOT_LAYER := 16
const LOOT_MASK := 1 | 8 | 16
## How close a player must be to pick it up (m).
const REACH := 2.0
const FALL_RESET_HEIGHT := -20.0
## Cargo grip: loot touching a vehicle (or loot on it) is pulled towards moving
## with it, at most this hard (m/s², on top of friction), while the vehicle has
## wheels on the ground. Speeding up, braking and turning then keep it on board,
## but jumps, crashes and hard bumps (much bigger than this) still throw it off.
const GRIP_MAX_ACCEL := 5.0
## How quickly the grip matches the vehicle's speed (1/s).
const GRIP_RATE := 12.0

@export var kind: Kind = Kind.GOLD_BAR

## Peer id of the player carrying it, or 0. Decided by the host.
var carrier_id := 0
## Our place in the LootManager's list (the same on every machine).
var index := -1

var _home: Transform3D
var _snapshots: Array[Dictionary] = []
var _shape: CollisionShape3D
var _prompt: Label3D


func _ready() -> void:
	add_to_group("loot")
	var info: Dictionary = KINDS[kind]
	mass = info.mass
	collision_layer = LOOT_LAYER
	collision_mask = LOOT_MASK
	# No continuous collision detection: with it, a wall of the vehicle pushing
	# into loot (hard acceleration) let it slip through. Loot is slow enough
	# without it (an 8 m/s throw moves 0.13 m per tick; a panel is 0.25 m thick).
	continuous_cd = false
	contact_monitor = true # For the cargo grip.
	max_contacts_reported = 4
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var material := PhysicsMaterial.new()
	# Grippy: normal driving (about 1 g of speeding up) shouldn't slide it off the
	# bed, but jumps, crashes and hard bumps will. Build walls!
	material.friction = 1.4
	material.rough = true # Use our friction, not the (lower) one of what we lie on.
	material.bounce = 0.15
	physics_material_override = material

	_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = info.size
	_shape.shape = box
	add_child(_shape)
	add_child(_build_look(info))

	_prompt = Label3D.new()
	_prompt.text = "[E] %s ($%d)" % [info.name, info.value]
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.no_depth_test = true
	_prompt.font_size = 36
	_prompt.outline_size = 10
	_prompt.modulate = Color(1, 0.95, 0.6)
	_prompt.position = Vector3.UP * 0.9
	_prompt.top_level = true # Stays upright while the loot tumbles.
	_prompt.visible = false
	add_child(_prompt)

	_home = global_transform


func value() -> int:
	return KINDS[kind].value


func display_name() -> String:
	return KINDS[kind].name


func show_prompt(visible_: bool) -> void:
	_prompt.visible = visible_ and carrier_id == 0
	if _prompt.visible:
		_prompt.global_position = global_position + Vector3.UP * 0.9


func can_pick_up(from: Vector3) -> bool:
	return carrier_id == 0 and from.distance_to(global_position) <= REACH


# --- Called by the local player ------------------------------------------------

func request_pick_up() -> void:
	if multiplayer.is_server():
		_try_pick_up(multiplayer.get_unique_id())
	else:
		_rpc_request_pick_up.rpc_id(1)


## Let go of it at `position` with `velocity` (world space). `frame` is the
## vehicle the carrier is riding, or null.
func request_release(position_: Vector3, velocity: Vector3, frame: Vehicle) -> void:
	var path := ""
	if frame:
		# Send it relative to the vehicle: the host's vehicle is a little ahead
		# of the one we see, so world positions would land behind it.
		path = str(frame.get_path())
		position_ = frame.frame_transform.affine_inverse() * position_
		velocity = frame.frame_transform.basis.inverse() * (velocity - frame.frame_velocity)
	if multiplayer.is_server():
		_try_release(multiplayer.get_unique_id(), path, position_, velocity)
	else:
		_rpc_request_release.rpc_id(1, path, position_, velocity)


## The grabber: yank this towards the player who asked.
func request_yank() -> void:
	if multiplayer.is_server():
		_try_yank(multiplayer.get_unique_id())
	else:
		_rpc_request_yank.rpc_id(1)


func _try_yank(peer_id: int) -> void:
	var player := _player(peer_id)
	if player == null or carrier_id != 0:
		return
	var to := player.global_position + Vector3.UP * 1.0 - global_position
	if to.length() > Tools.GRAB_REACH + 2.0:
		return
	# Up in an arc towards their chest: fast enough to arrive, not to knock them over.
	var flat := Vector3(to.x, 0.0, to.z)
	linear_velocity = flat.normalized() * clampf(flat.length() * 1.1, 3.0, 11.0) \
			+ Vector3.UP * (3.0 + maxf(to.y, 0.0) * 1.5)
	angular_velocity = Vector3(randf_range(-3, 3), randf_range(-3, 3), randf_range(-3, 3))
	sleeping = false


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_yank() -> void:
	_try_yank(multiplayer.get_remote_sender_id())


func _player(peer_id: int) -> Node3D:
	var players := get_tree().current_scene.get_node_or_null("Players")
	return players.get_node_or_null(str(peer_id)) as Node3D if players else null


# --- Every tick ------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	var simulating := not multiplayer.has_multiplayer_peer() or multiplayer.is_server()
	# Only the host simulates; clients (and anything carried) just get placed.
	var should_freeze := carrier_id != 0 or not simulating
	if freeze != should_freeze:
		freeze = should_freeze
	if carrier_id != 0:
		return
	if simulating:
		if global_position.y < FALL_RESET_HEIGHT:
			_reset_home()
		elif not freeze:
			_grip(delta)
	else:
		_play_back()


## Host: if we lie on a vehicle, help friction keep us moving with it.
func _grip(delta: float) -> void:
	var vehicle: Vehicle = null
	for body in get_colliding_bodies():
		if body is Vehicle:
			vehicle = body
		elif body is Loot and vehicle == null:
			vehicle = _vehicle_under(body)
		if vehicle:
			break
	if vehicle == null or not vehicle.is_grounded() or not vehicle.holds(global_position):
		return
	var offset := global_position - vehicle.global_position
	var target := vehicle.linear_velocity + vehicle.angular_velocity.cross(offset)
	var change := target - linear_velocity
	change.y = 0.0 # Sideways only: don't glue it down, so bumps still bounce it.
	var accel := (change * GRIP_RATE).limit_length(GRIP_MAX_ACCEL)
	linear_velocity += accel * delta


static func _vehicle_under(loot: Loot) -> Vehicle:
	for body in loot.get_colliding_bodies():
		if body is Vehicle:
			return body
	return null


func _process(_delta: float) -> void:
	if carrier_id == 0:
		return
	var carrier := _carrier()
	if carrier:
		# Over the carrier's head, upright (the holder is scaled for parts).
		var holder: Transform3D = carrier.held_part_holder.get_global_transform_interpolated()
		global_transform = Transform3D(holder.basis.orthonormalized(), holder.origin + Vector3.UP * 0.1)


func _carrier() -> Node:
	var players := get_tree().current_scene.get_node_or_null("Players")
	return players.get_node_or_null(str(carrier_id)) if players else null


## Back to where it started, put down if someone carried it (every machine).
func go_home() -> void:
	if carrier_id != 0:
		carrier_id = 0
		_shape.disabled = false
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	_snapshots.clear()
	if multiplayer.is_server():
		freeze = false
		sleeping = false
	_reset_home()


func _reset_home() -> void:
	global_transform = _home
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()


# --- Client: snapshots -------------------------------------------------------------

func add_snapshot(time: float, position_: Vector3, rotation_: Quaternion) -> void:
	if not _snapshots.is_empty() and time <= _snapshots[-1].t:
		return
	_snapshots.append({t = time, pos = position_, rot = rotation_})
	if _snapshots.size() > 30:
		_snapshots.pop_front()


func _play_back() -> void:
	if _snapshots.is_empty():
		return
	var render_time := Network.get_time() - Vehicle.INTERP_DELAY
	while _snapshots.size() >= 2 and _snapshots[1].t <= render_time:
		_snapshots.pop_front()
	var a: Dictionary = _snapshots[0]
	if _snapshots.size() == 1 or render_time <= a.t:
		global_transform = Transform3D(Basis(a.rot), a.pos)
		return
	var b: Dictionary = _snapshots[1]
	var f := clampf((render_time - a.t) / maxf(b.t - a.t, 0.0001), 0.0, 1.0)
	global_transform = Transform3D(Basis(a.rot.slerp(b.rot, f)), a.pos.lerp(b.pos, f))


# --- Host: picking up and letting go -------------------------------------------------

func _try_pick_up(peer_id: int) -> void:
	if carrier_id != 0:
		return
	for loot: Loot in get_tree().get_nodes_in_group("loot"):
		if loot.carrier_id == peer_id:
			return # Hands full.
	_rpc_set_carrier.rpc(peer_id)


func _try_release(peer_id: int, path: String, position_: Vector3, velocity: Vector3) -> void:
	if carrier_id != peer_id:
		return
	var frame := get_node_or_null(path) as Vehicle if path != "" else null
	if frame:
		position_ = frame.frame_transform * position_
		velocity = frame.frame_velocity + frame.frame_transform.basis * velocity
	_rpc_released.rpc(position_, velocity)


## Host: the carrier left the game; drop it where it is.
func drop_from(peer_id: int) -> void:
	if carrier_id == peer_id:
		_rpc_released.rpc(global_position, Vector3.ZERO)


@rpc("authority", "call_local", "reliable")
func _rpc_set_carrier(peer_id: int) -> void:
	carrier_id = peer_id
	_shape.disabled = true
	freeze = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # We place it every frame.
	_prompt.visible = false


@rpc("authority", "call_local", "reliable")
func _rpc_released(position_: Vector3, velocity: Vector3) -> void:
	carrier_id = 0
	_shape.disabled = false
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	global_position = position_
	reset_physics_interpolation()
	_snapshots.clear()
	if multiplayer.is_server():
		freeze = false
		linear_velocity = velocity
		angular_velocity = Vector3(randf_range(-2, 2), randf_range(-2, 2), randf_range(-2, 2))
		sleeping = false


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_pick_up() -> void:
	_try_pick_up(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_release(path: String, position_: Vector3, velocity: Vector3) -> void:
	_try_release(multiplayer.get_remote_sender_id(), path, position_, velocity)


# --- Looks ---------------------------------------------------------------------------

func _build_look(info: Dictionary) -> Node3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = info.color
	var mesh: Mesh
	match kind:
		Kind.GOLD_BAR:
			material.metallic = 0.9
			material.roughness = 0.25
			material.emission_enabled = true # A little shine so it catches the eye.
			material.emission = info.color
			material.emission_energy_multiplier = 0.25
			mesh = _box_with_top(info.size)
		Kind.CRATE:
			material.roughness = 0.9
			mesh = Parts.block_mesh_of_one()
		Kind.GEM:
			material.roughness = 0.05
			material.metallic = 0.3
			material.emission_enabled = true
			material.emission = info.color
			material.emission_energy_multiplier = 0.8
			var gem := SphereMesh.new() # Few segments: looks cut, like a gem.
			gem.radius = 0.3
			gem.height = 0.6
			gem.radial_segments = 6
			gem.rings = 2
			mesh = gem
	var look := MeshInstance3D.new()
	look.mesh = mesh
	look.material_override = material
	if kind == Kind.CRATE:
		look.scale = info.size # The rounded block mesh is 1 m.
	return look


## A gold bar: a box, slightly narrower on top.
static func _box_with_top(size: Vector3) -> Mesh:
	var half := size * 0.5
	var top := Vector3(half.x * 0.75, half.y, half.z * 0.7)
	var points := PackedVector3Array()
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			points.append(Vector3(x * half.x, -half.y, z * half.z))
			points.append(Vector3(x * top.x, top.y, z * top.z))
	return Parts.hull_mesh(points)
