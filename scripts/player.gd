extends CharacterBody3D
## A networked player character.
##
## Who controls what:
## - The node's name is the peer id of the player who owns it ("1" = host).
## - The OWNER reads input, moves the character and runs physics.
## - Everyone else just shows it, smoothly following the owner's updates.
##
## Riding things (the key trick for a vehicle game):
## When standing on a vehicle (its Walkable body), the player moves in the
## VEHICLE'S OWN SPACE: every tick we first move along with the vehicle
## exactly, then walk relative to it. The owner also sends its position
## relative to the vehicle, and other players place it relative to their own
## copy of the vehicle. Riders stay glued to it on every screen.
##
## Driving: the vehicle's host decides who sits in the driver seat
## (vehicle.driver_id). A player who sees their own id there is driving. They
## stand at the seat and send their WASD input to the vehicle.

const WALK_SPEED := 6.0
const JUMP_VELOCITY := 6.5
const GROUND_ACCEL := 45.0
const AIR_ACCEL := 12.0
const TURN_SPEED := 12.0
const MOUSE_SENSITIVITY := 0.0025
const MIN_PITCH := -1.2
const MAX_PITCH := 0.5
const CAMERA_HEIGHT := 1.5
const WALK_CAMERA_DISTANCE := 5.0
const DRIVE_CAMERA_DISTANCE := 9.0
const FALL_RESPAWN_HEIGHT := -25.0
## Physics layers 1 "world" + 3 "walkable" (bit values 1 + 4): what we stand on.
const STAND_MASK := 1 | 4
## Physics layer 3 "walkable" (bit value 4): vehicles' walkable bodies.
const WALKABLE_MASK := 4
## While in the air, we keep riding a vehicle as long as it's this close below us.
const AIR_RIDE_DISTANCE := 4.0
## Size of the player's collision capsule (see player.tscn).
const PLAYER_RADIUS := 0.4
const PLAYER_HEIGHT := 1.8
## Getting hit by a vehicle faster than this (m/s) launches you.
const KNOCKBACK_MIN_SPEED := 3.0
const KNOCKBACK_LIFT := 3.0
## Launch speed compared to the vehicle's speed, and extra sideways speed (m/s).
const KNOCKBACK_SPEED_FACTOR := 1.3
const KNOCKBACK_SIDEWAYS := 3.0
## After a launch, how long you can't steer (seconds).
const KNOCKBACK_STUN := 0.6
## How quickly other players' characters catch up to new network data.
const REMOTE_SMOOTHING := 18.0

# --- Replicated state (written by the owner, read by everyone else) ---------
# These are listed in the MultiplayerSynchronizer's replication config.
## Node path of what we're riding, or "" for the world.
var sync_frame := ""
## Position in the ridden object's local space (or world space if not riding).
var sync_position := Vector3.ZERO
## Facing, relative to the ridden object's facing.
var sync_yaw := 0.0
var display_name := "":
	set(value):
		display_name = value
		if is_node_ready():
			name_label.text = value

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

# Owner-side state
var _camera_yaw := 0.0
var _camera_pitch := -0.35
var _driving: Vehicle = null
## The vehicle we're standing on (or jumping above), or null.
var _riding: Vehicle = null
## The vehicle's pose last tick, to work out how far it moved since.
var _ride_frame := Transform3D.IDENTITY
## How fast the vehicle carried us last tick (world space). Kept when we leave.
var _ride_velocity := Vector3.ZERO
## Seconds left of being stunned after getting hit by a vehicle.
var _stun_left := 0.0

# Remote-side state (what we're currently showing)
var _has_received_state := false
var _shown_frame := ""
var _shown_local := Vector3.ZERO
var _shown_yaw := 0.0

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var model: Node3D = $Model
@onready var body_mesh: MeshInstance3D = $Model/Body
@onready var name_label: Label3D = $NameLabel
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var synchronizer: MultiplayerSynchronizer = $MultiplayerSynchronizer


func _enter_tree() -> void:
	# Must happen before _ready, on every machine, so everyone agrees who owns us.
	set_multiplayer_authority(name.to_int())


func _ready() -> void:
	_apply_player_color()
	name_label.text = display_name

	if is_multiplayer_authority():
		_setup_local_player()
	else:
		_setup_remote_player()


# --- Setup ------------------------------------------------------------------

func _setup_local_player() -> void:
	camera.current = true
	spring_arm.add_excluded_object(get_rid())
	spring_arm.spring_length = WALK_CAMERA_DISTANCE
	# We carry ourselves along with vehicles (see _carry_with_vehicle), so tell
	# Godot not to also do it for the walkable layer.
	platform_floor_layers = 0xFFFFFFFF ^ WALKABLE_MASK
	display_name = Network.player_name
	_respawn()
	_capture_mouse(true)


func _setup_remote_player() -> void:
	# Remote characters are positioned by network data in _process, not by
	# physics, so physics interpolation must leave them alone.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	set_physics_process(false)
	collision_shape.disabled = true
	camera_pivot.queue_free()
	# Hidden until the first update arrives, so they don't flash at (0, 0, 0).
	visible = false
	synchronizer.synchronized.connect(_on_first_state_received, CONNECT_ONE_SHOT)


func _apply_player_color() -> void:
	# A stable colour per player, picked from the peer id.
	var hue := fmod(absf(name.to_int()) * 0.618034, 1.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.from_hsv(hue, 0.65, 0.95)
	body_mesh.material_override = mat


func _respawn() -> void:
	var points := get_tree().get_nodes_in_group("spawn_points")
	var spawn := Vector3(0, 1, 8)
	if not points.is_empty():
		var point: Node3D = points[absi(name.to_int()) % points.size()]
		spawn = point.global_position
	spawn += Vector3(randf_range(-0.75, 0.75), 0.0, randf_range(-0.75, 0.75))
	_teleport(spawn)


func _teleport(target: Vector3) -> void:
	global_position = target
	velocity = Vector3.ZERO
	_riding = null
	reset_physics_interpolation()


# --- Owner: input & movement ------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return

	if event.is_action_pressed("ui_cancel"):
		_capture_mouse(false)
	elif event is InputEventMouseButton and event.pressed:
		_capture_mouse(true)
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_camera_yaw -= event.relative.x * MOUSE_SENSITIVITY
		_camera_pitch = clampf(_camera_pitch - event.relative.y * MOUSE_SENSITIVITY,
				MIN_PITCH, MAX_PITCH)


func _physics_process(delta: float) -> void:
	# Only runs for the owner (disabled for remote players in _ready).
	_update_driving_state()
	_handle_vehicle_keys()

	if _driving:
		_drive(delta)
	else:
		_walk(delta)

	_write_sync_state()


func _walk(delta: float) -> void:
	if _riding:
		_carry_with_vehicle(delta)
	_push_out_of_vehicles()
	_stun_left = maxf(_stun_left - delta, 0.0)

	if not is_on_floor():
		velocity.y -= gravity * delta

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	# Movement is relative to where the camera looks.
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if _stun_left > 0.0:
		input = Vector2.ZERO
	var direction := Basis(Vector3.UP, _camera_yaw) * Vector3(input.x, 0.0, input.y)
	var target := direction * WALK_SPEED
	var accel := GROUND_ACCEL if is_on_floor() else AIR_ACCEL
	if _stun_left > 0.0 and not is_on_floor():
		accel = 0.0 # Flying through the air after a hit: no air control.
	var horizontal := Vector2(velocity.x, velocity.z).move_toward(
			Vector2(target.x, target.z), accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.y

	# On a vehicle, this is our walking relative to it (we were carried above).
	move_and_slide()

	if direction.length_squared() > 0.01:
		var facing := atan2(-direction.x, -direction.z)
		model.rotation.y = lerp_angle(model.rotation.y, facing, TURN_SPEED * delta)

	if global_position.y < FALL_RESPAWN_HEIGHT:
		_respawn()

	_update_riding()


func _drive(delta: float) -> void:
	if _riding != _driving:
		_start_riding(_driving)
	_carry_with_vehicle(delta) # Turns the camera with the vehicle.

	# Stand at the driver seat, facing forward (vehicles face +Z).
	global_position = _driving.seat_transform().origin
	velocity = Vector3.ZERO
	model.rotation.y = _yaw_of(_driving.frame_transform) + PI

	var throttle := Input.get_axis("move_back", "move_forward")
	var steer := Input.get_axis("move_left", "move_right")
	_driving.send_input(throttle, steer, Input.is_action_pressed("jump"))


## Are we in a driver seat? The host decides; we just follow what it says.
func _update_driving_state() -> void:
	var my_id := name.to_int()
	var now_driving: Vehicle = null
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if vehicle.driver_id == my_id:
			now_driving = vehicle
			break
	if now_driving == _driving:
		return

	if _driving: # Just got out: step off to the side, keeping the vehicle's speed.
		var carried := _ride_velocity
		collision_shape.disabled = false
		spring_arm.spring_length = WALK_CAMERA_DISTANCE
		_teleport(_driving.exit_transform().origin)
		velocity = carried
	_driving = now_driving
	if _driving: # Just got in.
		collision_shape.disabled = true
		spring_arm.spring_length = DRIVE_CAMERA_DISTANCE
		_start_riding(_driving)
		_camera_yaw = _yaw_of(_driving.frame_transform) + PI # Camera behind the vehicle.
		reset_physics_interpolation()


func _handle_vehicle_keys() -> void:
	var nearby := _nearest_free_vehicle()
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		vehicle.show_seat_prompt(vehicle == nearby)

	if Input.is_action_just_pressed("interact"):
		if _driving:
			_driving.request_exit()
		elif nearby:
			nearby.request_enter()

	if Input.is_action_just_pressed("reset_vehicle"):
		var target: Vehicle = _driving if _driving else _nearest_vehicle()
		if target:
			target.request_reset()


func _nearest_free_vehicle() -> Vehicle:
	if _driving:
		return null
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if vehicle.can_reach_seat(global_position):
			return vehicle
	return null


func _nearest_vehicle() -> Vehicle:
	var best: Vehicle = null
	var best_distance := INF
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		var distance := global_position.distance_to(vehicle.global_position)
		if distance < best_distance:
			best = vehicle
			best_distance = distance
	return best


# --- Riding vehicles ----------------------------------------------------------

## Move with the vehicle exactly as far as it moved (and turned) since last tick.
func _carry_with_vehicle(delta: float) -> void:
	if not is_instance_valid(_riding) or not _riding.is_inside_tree():
		_riding = null
		return
	var new_frame := _riding.frame_transform
	var motion := new_frame * _ride_frame.affine_inverse()
	var old_position := global_position
	global_position = motion * global_position
	_ride_velocity = (global_position - old_position) / delta

	var spin := wrapf(_yaw_of(new_frame) - _yaw_of(_ride_frame), -PI, PI)
	_camera_yaw += spin
	model.rotation.y += spin
	velocity = velocity.rotated(Vector3.UP, spin)
	_ride_frame = new_frame


## Vehicles don't push players physically (so players can't push them back).
## Instead, if a vehicle we aren't riding drove into us this tick, we step out
## of its way ourselves, and get launched if it hit us hard.
func _push_out_of_vehicles() -> void:
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if vehicle == _riding:
			continue
		var push := vehicle.push_out_of(global_position, vehicle.frame_transform,
				PLAYER_RADIUS, PLAYER_HEIGHT)
		if push == Vector3.ZERO:
			continue
		global_position += push
		var push_dir := push.normalized()

		var hit_speed := vehicle.frame_velocity.dot(push_dir)
		if hit_speed > KNOCKBACK_MIN_SPEED:
			# Launched! Faster than the vehicle (so it doesn't run us over again),
			# a bit off to the side we were pushed, and up into the air.
			var sideways := (push_dir - push_dir.project(vehicle.frame_velocity.normalized()))
			velocity = vehicle.frame_velocity * KNOCKBACK_SPEED_FACTOR \
					+ sideways.normalized() * KNOCKBACK_SIDEWAYS \
					+ Vector3.UP * (KNOCKBACK_LIFT + hit_speed * 0.3)
			_stun_left = KNOCKBACK_STUN
		else:
			# A gentle nudge: don't keep walking into it, and move along with it.
			var into := velocity.dot(-push_dir)
			if into > 0.0:
				velocity += push_dir * into
			velocity += push_dir * maxf(hit_speed, 0.0)


## Other players' positions arrive a little late, so a vehicle can look like
## it's driving through them before their own "I got hit" update arrives.
## Draw them pushed out of the way meanwhile. (Only changes what we draw.)
func _push_shown_out_of_vehicles() -> void:
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if str(vehicle.get_path()) == sync_frame:
			continue # Riding this one.
		global_position += vehicle.push_out_of(global_position,
				vehicle.get_global_transform_interpolated(), PLAYER_RADIUS, PLAYER_HEIGHT)


func _start_riding(vehicle: Vehicle) -> void:
	if vehicle == _riding:
		return
	if _riding:
		_stop_riding()
	_riding = vehicle
	_ride_frame = vehicle.frame_transform
	_ride_velocity = Vector3.ZERO


func _stop_riding() -> void:
	# Keep the vehicle's momentum, like jumping off a moving truck.
	velocity += _ride_velocity
	_ride_velocity = Vector3.ZERO
	_riding = null


## Decide whether we're on a vehicle, based on what's below us.
func _update_riding() -> void:
	if is_on_floor():
		# Look straight down. (Godot's slide collisions can skip the floor on
		# ticks where we're walking, so we don't rely on them.)
		var hit := _ray_down(0.5, STAND_MASK)
		if hit.is_empty():
			return # On an edge with nothing right below: keep what we had.
		var vehicle := _vehicle_of(hit.collider)
		if vehicle:
			_start_riding(vehicle)
		elif _riding:
			_stop_riding()
	elif _riding:
		# In the air: keep riding while the vehicle is still below us, so jumping
		# around on a moving vehicle works. Fell off the side? Let go.
		var hit := _ray_down(AIR_RIDE_DISTANCE, WALKABLE_MASK)
		if hit.is_empty() or _vehicle_of(hit.collider) != _riding:
			_stop_riding()


func _ray_down(length: float, mask: int) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(
			global_position + Vector3.UP * 0.5,
			global_position + Vector3.DOWN * length,
			mask, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query)


func _vehicle_of(collider: Object) -> Vehicle:
	# A vehicle's Walkable body points at its vehicle ("ride_frame").
	if collider is Node and collider.is_in_group("rideable"):
		return collider.get_meta("ride_frame", null) as Vehicle
	return null


func _write_sync_state() -> void:
	if is_instance_valid(_riding) and _riding.is_inside_tree():
		# frame_transform is where the vehicle is THIS tick. (A physics body's
		# global_transform still says where it was at the end of the last tick.)
		var frame := _riding.frame_transform
		sync_frame = str(_riding.get_path())
		sync_position = frame.affine_inverse() * global_position
		sync_yaw = model.rotation.y - _yaw_of(frame)
	else:
		_riding = null
		sync_frame = ""
		sync_position = global_position
		sync_yaw = model.rotation.y


func _capture_mouse(captured: bool) -> void:
	if captured and get_viewport().gui_get_focus_owner() != null:
		return # Don't steal the mouse while a menu text box is focused.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


# --- Every frame ------------------------------------------------------------

func _process(delta: float) -> void:
	if is_multiplayer_authority():
		_update_camera()
	else:
		_update_remote(delta)


func _update_camera() -> void:
	# The camera rig is top-level with physics interpolation off: we place it
	# every rendered frame at the character's smoothed (interpolated) position,
	# so mouse look stays instant and movement looks smooth at any refresh rate.
	camera_pivot.global_position = get_global_transform_interpolated().origin \
			+ Vector3.UP * CAMERA_HEIGHT
	camera_pivot.global_rotation = Vector3(0.0, _camera_yaw, 0.0)
	spring_arm.rotation.x = _camera_pitch


# --- Remote: display --------------------------------------------------------

func _on_first_state_received() -> void:
	_shown_frame = sync_frame
	_shown_local = sync_position
	_shown_yaw = sync_yaw
	_has_received_state = true
	visible = true


func _update_remote(delta: float) -> void:
	if not _has_received_state:
		return

	var frame := _frame_transform(sync_frame)

	# The owner switched what they're standing on (e.g. jumped onto the vehicle).
	# Re-express what we're showing in the new frame, so there's no visible pop.
	if sync_frame != _shown_frame:
		var old_frame := _frame_transform(_shown_frame)
		var shown_global := old_frame * _shown_local
		_shown_local = frame.affine_inverse() * shown_global
		_shown_yaw += _yaw_of(old_frame) - _yaw_of(frame)
		_shown_frame = sync_frame

	var t := 1.0 - exp(-REMOTE_SMOOTHING * delta)
	_shown_local = _shown_local.lerp(sync_position, t)
	_shown_yaw = lerp_angle(_shown_yaw, sync_yaw, t)

	global_position = frame * _shown_local
	model.rotation.y = _yaw_of(frame) + _shown_yaw
	_push_shown_out_of_vehicles()


## Where a ridden object is drawn this frame (smoothed between physics ticks).
func _frame_transform(frame_path: String) -> Transform3D:
	if frame_path.is_empty():
		return Transform3D.IDENTITY
	var node := get_node_or_null(frame_path) as Node3D
	return node.get_global_transform_interpolated() if node else Transform3D.IDENTITY


static func _yaw_of(t: Transform3D) -> float:
	return t.basis.get_euler().y
