class_name Player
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
##
## Building: grab a part from a part bin (E), aim at the vehicle and click to
## place it. held_part is replicated, so everyone sees what you're carrying.

const WALK_SPEED := 6.0
const JUMP_VELOCITY := 6.5
## With the crew's Sneakers / Spring Boots (see ShopCatalog.ITEMS).
const SNEAKER_SPEED := 7.5
const SPRING_JUMP_VELOCITY := 8.0
const GROUND_ACCEL := 45.0
const AIR_ACCEL := 12.0
const TURN_SPEED := 12.0
const MOUSE_SENSITIVITY := 0.0025
const MIN_PITCH := -1.2
const MAX_PITCH := 0.5
const CAMERA_HEIGHT := 1.5
## The camera looks over the right shoulder, so the middle of the screen (where
## parts are aimed) isn't hidden behind our own body. Centred when driving.
const CAMERA_SHOULDER := 0.8
## How hard we throw loot (m/s), on top of how fast we're going.
const THROW_SPEED := 8.0
## The camera widens its view at speed (from Settings.fov), up to this much extra (degrees).
const SPEED_FOV := 12.0
## Speeds (m/s) between which the view widens.
const SPEED_FOV_FROM := 8.0
const SPEED_FOV_TO := 24.0
## Camera shake: how far it moves at full shake (m), and how fast it calms down.
const SHAKE_DISTANCE := 0.35
const SHAKE_DECAY := 1.8
## Crashes further away than this don't shake our camera (m).
const SHAKE_RANGE := 12.0
const WALK_CAMERA_DISTANCE := 5.0
const DRIVE_CAMERA_DISTANCE := 9.0
## First person (V): eyes this high and this far forward (m), looking further
## up and down than over the shoulder.
const EYE_HEIGHT := 1.5
const EYE_FORWARD := 0.2
const FIRST_PERSON_MIN_PITCH := -1.45
const FIRST_PERSON_MAX_PITCH := 1.35
## Where a held part is shown in first person: in front of the camera, low right.
const FIRST_PERSON_HELD := Vector3(0.45, -0.4, -1.0)
## Where a tool is held (in the bean's space, which faces -Z), and in first
## person (in front of the camera).
const TOOL_IN_HAND := Vector3(0.42, 0.95, -0.32)
const FIRST_PERSON_TOOL := Vector3(0.32, -0.3, -0.6)
## Yanked by a rope this hard (m/s in one tick) knocks us over.
const ROPE_KNOCK_SPEED := 8.0
## Where a held part is shown otherwise: over our head (as in player.tscn).
const HELD_ABOVE_HEAD := Transform3D(Vector3(0.5, 0, 0), Vector3(0, 0.5, 0), Vector3(0, 0, 0.5), Vector3(0, 2.1, 0))
## How quickly the camera moves between the views (higher is faster).
const VIEW_SWITCH_SPEED := 10.0
const FALL_RESPAWN_HEIGHT := -25.0
## Moving further than this in one tick counts as a teleport, not speed (m).
const TELEPORT_DISTANCE := 3.0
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
## After landing from a launch, how long you lie there (ragdolling) before
## getting back up (seconds).
const GETUP_DELAY := 1.4
## How far from you (m) you can place or take parts.
const BUILD_REACH := 6.0
## How close to the vehicle you must be to start garage build mode (m).
const BUILD_MODE_REACH := 9.0
const GHOST_OK_COLOR := Color(0.3, 1.0, 0.4, 0.45)
const GHOST_BAD_COLOR := Color(1.0, 0.25, 0.2, 0.45)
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
## For animation. Bit 1: on the floor. Bit 2: knocked down (ragdoll). Bit 4:
## swinging a lasso over our head.
var sync_flags := 1
var display_name := "":
	set(value):
		display_name = value
		if is_node_ready():
			name_label.text = value
## What we wear, "hat|color" (see Wardrobe.outfit). Set by the owner, synced.
var outfit := "|":
	set(value):
		outfit = value
		if is_node_ready():
			_apply_outfit()
## The part type we're carrying (a Parts.Type), or -1 for empty hands.
var held_part := -1:
	set(value):
		held_part = value
		if is_node_ready():
			_update_held_visuals()

## The hand tool we have out (a Tools.Tool), shown in our hand to everyone.
## It waits (hidden) while our hands are full of a part or loot.
var tool := Tools.Tool.NONE

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

## Looking through our own eyes (V) instead of over the shoulder. Static, so it
## stays as it was when the scene reloads (after leaving a game).
static var first_person := false

# Owner-side state
var _camera_yaw := 0.0
var _camera_pitch := -0.35
var _camera_shoulder := CAMERA_SHOULDER
## 0 = over the shoulder, 1 = first person; moves smoothly between them.
var _view_blend := 0.0
var _aim_dot: Control
var _tool_label: Label
## The tool shown in our hand, and what it's showing (to rebuild on change).
var _tool_holder: Node3D
var _tool_shown := Tools.Tool.NONE
var _wrench_progress := 0.0
var _wrench_part := -1
var _grab_cooldown := 0.0
## Holding the button down with the rope out: how long (s), or -1 if not.
var _lasso_charge := -1.0
## The winch we stand at and could crank: [vehicle, part id], or empty.
var _crank_target: Array = []
## The free seat E would sit us in: [vehicle, part id, distance], or empty.
var _seat_target: Array = []
var _crank_prompt: Label3D
var _swing_angle := 0.0
## 0 = calm, 1 = shaking as hard as it gets.
var _shake := 0.0
var _driving: Vehicle = null
## The vehicle whose Seat part we sit in (the host decides, see Vehicle.seated),
## and which seat part (its id).
var _seated: Vehicle = null
var _seat_id := 0
## The vehicle we're standing on (or jumping above), or null.
var _riding: Vehicle = null
## The vehicle we ride was just put somewhere else (see _carry_with_vehicle()).
var _ride_teleported := false
## The vehicle's pose last tick, to work out how far it moved since.
var _ride_frame := Transform3D.IDENTITY
## How fast the vehicle carried us last tick (world space). Kept when we leave.
var _ride_velocity := Vector3.ZERO
## Knocked down by a vehicle: ragdolling, and no control until we've landed
## and got back up.
var _knocked_down := false
var _getup_left := 0.0

# Building (owner only)
var _held_rotation := 0
var _aim_vehicle: Vehicle = null
## Where the part in our hands would go (vehicle space), and whether it fits.
var _aim_placement := Transform3D()
var _aim_fits := false
## The part we aim at (to take or fix), or -1.
var _aim_take_id := -1
var _ghost: Node3D = null
var _ghost_material: StandardMaterial3D
## The click that captured the mouse shouldn't also place a part.
var _ignore_next_click := false

# Remote-side state (what we're currently showing)
var _has_received_state := false
var _shown_frame := ""
var _shown_local := Vector3.ZERO
var _shown_yaw := 0.0
## How fast other players look like they're walking and moving (for animation).
var _remote_speed := 0.0
var _remote_velocity := Vector3.ZERO
# Sound: were we on the ground last frame, and how long have we been in the air.
var _was_on_floor := true
var _air_time := 0.0

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var model: BeanBody = $Model
@onready var name_label: Label3D = $NameLabel
@onready var held_part_holder: Node3D = $HeldPart
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var synchronizer: MultiplayerSynchronizer = $MultiplayerSynchronizer


func _enter_tree() -> void:
	# Must happen before _ready, on every machine, so everyone agrees who owns us.
	set_multiplayer_authority(name.to_int())


func _ready() -> void:
	add_to_group("players")
	_apply_outfit()
	_tool_holder = Node3D.new()
	_tool_holder.name = "Tool"
	_tool_holder.position = TOOL_IN_HAND
	model.add_child(_tool_holder)
	name_label.text = display_name
	model.stepped.connect(func() -> void:
		Sfx.play("step", global_position, -16.0 if is_multiplayer_authority() else -12.0, 1.0, 0.2))

	if is_multiplayer_authority():
		_setup_local_player()
		for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
			vehicle.crashed.connect(_on_vehicle_crashed.bind(vehicle))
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
	outfit = Wardrobe.outfit()
	Wardrobe.changed.connect(func() -> void: outfit = Wardrobe.outfit())
	_build_aim_dot()
	_view_blend = 1.0 if first_person else 0.0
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


func _apply_outfit() -> void:
	var hat_id := outfit.get_slice("|", 0)
	var color_id := outfit.get_slice("|", 1)
	model.set_hat(hat_id if ShopCatalog.HATS.has(hat_id) else "")
	model.rainbow = color_id == "rainbow"
	if ShopCatalog.COLORS.has(color_id) and color_id != "" and color_id != "rainbow":
		model.color = ShopCatalog.COLORS[color_id].color
	elif color_id != "rainbow":
		model.color = default_color(name.to_int())


## A stable colour per player, picked from the peer id (before they buy one).
static func default_color(peer_id: int) -> Color:
	var hue := fmod(absf(peer_id) * 0.618034, 1.0)
	return Color.from_hsv(hue, 0.65, 0.95)


## Fell off the map: come back next to the vehicle, so you're with the crew.
## If the vehicle is falling too, go to where it will be put back.
## Without a vehicle, use the spawn points.
func _respawn() -> void:
	var points := get_tree().get_nodes_in_group("spawn_points")
	var spawn := Vector3(0, 1, 8)
	var vehicle := Vehicle.main(get_tree())
	if vehicle and vehicle.frame_transform.origin.y > -1.0:
		spawn = vehicle.exit_transform().origin + Vector3.UP * 0.5
	elif vehicle:
		spawn = vehicle.respawn_transform * vehicle.exit_point.position + Vector3.UP * 0.5
	elif not points.is_empty():
		var point: Node3D = points[absi(name.to_int()) % points.size()]
		spawn = point.global_position
	spawn += Vector3(randf_range(-0.75, 0.75), 0.0, randf_range(-0.75, 0.75))
	_teleport(spawn)


## The crew regrouped at the last checkpoint (see Level): unless we're on the
## vehicle (we come along with it), go stand next to where it was put.
func respawn_at_checkpoint() -> void:
	if _driving or _riding:
		return
	var vehicle := Vehicle.main(get_tree())
	if vehicle == null:
		return
	var spawn := vehicle.respawn_transform * vehicle.exit_point.position + Vector3.UP * 0.5
	_teleport(spawn + Vector3(randf_range(-0.75, 0.75), 0.0, randf_range(-0.75, 0.75)))


func _teleport(target: Vector3) -> void:
	global_position = target
	velocity = Vector3.ZERO
	_riding = null
	_knocked_down = false
	reset_physics_interpolation()


# --- Owner: input & movement ------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return

	if Settings.input_blocked():
		return
	if event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			_ignore_next_click = true
		_capture_mouse(true)
	elif event.is_action_pressed("toggle_view"):
		first_person = not first_person
	elif event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_3:
		var picked: int = event.physical_keycode - KEY_1 + 1
		tool = Tools.Tool.NONE if tool == picked else picked # The same key again puts it away.
		_wrench_progress = 0.0
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var speed := MOUSE_SENSITIVITY * Settings.mouse_sensitivity
		var vertical: float = -event.relative.y if Settings.invert_y else event.relative.y
		_camera_yaw -= event.relative.x * speed
		var low := FIRST_PERSON_MIN_PITCH if first_person else MIN_PITCH
		var high := FIRST_PERSON_MAX_PITCH if first_person else MAX_PITCH
		_camera_pitch = clampf(_camera_pitch - vertical * speed, low, high)


func _physics_process(delta: float) -> void:
	# Only runs for the owner (disabled for remote players in _ready).
	_update_driving_state()
	_update_seated_state()
	_handle_vehicle_keys()
	_handle_building()

	if _driving:
		_drive(delta)
	elif _seated:
		_sit(delta)
	else:
		_walk(delta)

	_write_sync_state()


func _walk(delta: float) -> void:
	if _riding:
		_carry_with_vehicle(delta)
	_push_out_of_vehicles()
	if _knocked_down and is_on_floor():
		_getup_left -= delta
		if _getup_left <= 0.0:
			_knocked_down = false

	if not is_on_floor():
		velocity.y -= gravity * delta

	if Input.is_action_just_pressed("jump") and is_on_floor() and not _knocked_down \
			and not Settings.input_blocked():
		velocity.y = SPRING_JUMP_VELOCITY if Progress.has_item("spring_boots") else JUMP_VELOCITY

	# Movement is relative to where the camera looks.
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if _knocked_down or Settings.input_blocked():
		input = Vector2.ZERO
	var direction := Basis(Vector3.UP, _camera_yaw) * Vector3(input.x, 0.0, input.y)
	var target := direction * (SNEAKER_SPEED if Progress.has_item("sneakers") else WALK_SPEED)
	var accel := GROUND_ACCEL if is_on_floor() else AIR_ACCEL
	if _knocked_down and not is_on_floor():
		accel = 0.0 # Flying through the air after a hit: no air control.
	var horizontal := Vector2(velocity.x, velocity.z).move_toward(
			Vector2(target.x, target.z), accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.y

	_apply_rope_pull()

	# On a vehicle, this is our walking relative to it (we were carried above).
	move_and_slide()

	if _in_first_person():
		# Face where we look, so others can see where we're looking.
		model.rotation.y = lerp_angle(model.rotation.y, _camera_yaw, TURN_SPEED * delta)
	elif direction.length_squared() > 0.01:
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

	if Settings.input_blocked():
		_driving.send_input(0.0, 0.0, false, false) # Coast while in the menu.
		return
	var throttle := Input.get_axis("move_back", "move_forward")
	var steer := Input.get_axis("move_left", "move_right")
	_driving.send_input(throttle, steer, Input.is_action_pressed("jump"),
			Input.is_action_pressed("boost"))


## Sitting in a seat: we go wherever it goes. Look around and use tools all
## you like; crashes and ropes can't knock us out of it.
func _sit(delta: float) -> void:
	if _riding != _seated:
		_start_riding(_seated)
	_carry_with_vehicle(delta) # Turns the camera with the vehicle.
	var seat := _seated.seat_part_transform(_seat_id)
	global_position = seat.origin
	velocity = Vector3.ZERO
	model.rotation.y = _yaw_of(seat) + PI # The bean faces -Z, the seat +Z.


## Are we in a seat? The host decides, like for the driver seat.
func _update_seated_state() -> void:
	var my_id := name.to_int()
	var now_seated: Vehicle = null
	var seat_id := 0
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		var seat: Variant = vehicle.seat_of(my_id)
		if seat != null:
			now_seated = vehicle
			seat_id = seat
			break
	if now_seated == _seated and seat_id == _seat_id:
		return
	if _seated and now_seated == null: # Got up: stand up in front of the seat, still riding.
		var seat := _seated.seat_part_transform(_seat_id)
		collision_shape.disabled = false
		global_position = seat.origin + seat.basis.z.normalized() * 0.55 + Vector3.UP * 0.45
		velocity = Vector3.ZERO
		reset_physics_interpolation()
	_seated = now_seated
	_seat_id = seat_id
	if _seated: # Just sat down.
		collision_shape.disabled = true
		_lasso_charge = 0.0
		var carried := _carried_loot()
		if carried:
			_release_loot(carried, false)
		_start_riding(_seated)
		reset_physics_interpolation()


## The free seat we could sit in: [vehicle, part id, distance], or empty.
func _seat_in_reach() -> Array:
	if _driving or _seated or _knocked_down or _carried_loot():
		return []
	var best := []
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		var seat: Variant = vehicle.free_seat_near(global_position)
		if seat == null:
			continue
		var distance := vehicle.seat_part_transform(seat).origin.distance_to(global_position)
		if best.is_empty() or distance < best[2]:
			best = [vehicle, seat, distance]
	return best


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
		_teleport(_driving.exit_transform().origin)
		velocity = carried
	_driving = now_driving
	if _driving: # Just got in.
		collision_shape.disabled = true
		_start_riding(_driving)
		_camera_yaw = _yaw_of(_driving.frame_transform) + PI # Camera behind the vehicle.
		reset_physics_interpolation()


func _handle_vehicle_keys() -> void:
	var nearby := _nearest_free_vehicle()
	_seat_target = _seat_in_reach()
	if nearby and not _seat_target.is_empty():
		# Both in reach: whichever is closer.
		if nearby.seat_transform().origin.distance_to(global_position) <= _seat_target[2]:
			_seat_target = []
		else:
			nearby = null
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		vehicle.show_seat_prompt(vehicle == nearby)
	var carried := _carried_loot()
	var bin := _nearest_part_bin() if not nearby and _seat_target.is_empty() and not carried else null
	for part_bin: PartBin in get_tree().get_nodes_in_group("part_bins"):
		part_bin.show_prompt(part_bin == bin)
	var crate: PartCrate = null
	if not nearby and _seat_target.is_empty() and not bin and not carried and held_part < 0:
		crate = _nearest_part_crate()
	for part_crate: PartCrate in get_tree().get_nodes_in_group("part_crates"):
		part_crate.show_prompt(part_crate == crate)
	if crate and Input.is_action_just_pressed("rotate_part") and not Settings.input_blocked():
		crate.next_choice()
	var manager := _loot_manager()
	var loot: Loot = null
	if manager and not _driving and not _seated and not nearby and _seat_target.is_empty() \
			and not bin and not crate and not carried and held_part < 0:
		loot = manager.nearest(global_position)
	_crank_target = _winch_in_reach(nearby) if _seat_target.is_empty() else []
	var coupler := _trailer_coupler_in_reach() if _crank_target.is_empty() and _seat_target.is_empty() else null
	if not _crank_target.is_empty() or coupler:
		loot = null # E is for the winch, or the trailer's coupler.
		if nearby:
			nearby.show_seat_prompt(false)
	if manager:
		manager.show_prompts(loot)
	_update_crank_prompt(coupler)
	if Settings.input_blocked():
		return # Prompts still show; keys do nothing.

	if not _crank_target.is_empty():
		var direction := 0
		if Input.is_action_pressed("interact"):
			direction = 1
		elif Input.is_action_pressed("rotate_part"):
			direction = -1
		if direction != 0:
			_crank_target[0].send_crank(_crank_target[1], direction)
			# Face the winch while we crank it.
			var to_winch: Vector3 = _crank_target[0].winch_drum_position(_crank_target[1]) - global_position
			model.rotation.y = atan2(-to_winch.x, -to_winch.z)
	elif coupler and Input.is_action_just_pressed("interact"):
		if coupler.can_hitch():
			coupler.request_hitch()
	elif Input.is_action_just_pressed("interact"):
		if _driving:
			_driving.request_exit()
		elif _seated:
			_seated.request_stand()
		elif not _seat_target.is_empty():
			_seat_target[0].request_sit(_seat_target[1])
		elif carried:
			_release_loot(carried, false)
		elif nearby:
			nearby.request_enter()
		elif bin:
			if bin.use():
				held_part = bin.part_type
		elif crate:
			crate.use()
			_held_rotation = 0
		elif loot:
			loot.request_pick_up()

	if Input.is_action_just_pressed("reset_vehicle"):
		var target: Vehicle = _driving if _driving else _nearest_vehicle()
		if target:
			target.request_reset()

	if Input.is_action_just_pressed("regroup"):
		var level := get_tree().get_first_node_in_group("levels") as Level
		if level:
			level.request_regroup()


## The winch we stand at, if we could crank it: [vehicle, part id], or empty.
## Only with empty hands, and not if we're clearly closer to the driver seat.
func _winch_in_reach(seat_vehicle: Vehicle) -> Array:
	if _driving or _seated or _knocked_down or held_part >= 0 or _carried_loot():
		return []
	var chest := global_position + Vector3.UP
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		var winch: Variant = vehicle.winch_near(chest)
		if winch == null:
			continue
		if seat_vehicle and seat_vehicle.seat_transform().origin.distance_to(global_position) + 0.5 \
				< vehicle.winch_drum_position(winch).distance_to(chest):
			continue # Clearly closer to the seat: E takes the seat.
		return [vehicle, winch]
	return []


## The trailer whose coupler we stand by (empty hands, on foot), or null.
func _trailer_coupler_in_reach() -> Vehicle:
	if _driving or _seated or _knocked_down or held_part >= 0 or _carried_loot():
		return null
	var trailer := Vehicle.find_trailer(get_tree())
	if trailer and trailer.coupler_position().distance_to(global_position + Vector3.UP * 0.5) < Vehicle.HITCH_REACH:
		return trailer
	return null


## The prompt over the winch we could crank, or the trailer's coupler.
func _update_crank_prompt(coupler: Vehicle) -> void:
	if _crank_prompt == null:
		_crank_prompt = Label3D.new()
		_crank_prompt.text = "WINCH\n[Hold E] reel in   [Hold Q] let out"
		_crank_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_crank_prompt.no_depth_test = true
		_crank_prompt.font_size = 36
		_crank_prompt.outline_size = 10
		_crank_prompt.modulate = Color(1, 0.95, 0.6)
		_crank_prompt.top_level = true
		add_child(_crank_prompt)
	_crank_prompt.visible = not _crank_target.is_empty() or coupler != null or not _seat_target.is_empty()
	if not _seat_target.is_empty():
		_crank_prompt.text = "SEAT\n[E] Sit"
		_crank_prompt.global_position = _seat_target[0].seat_part_transform(_seat_target[1]).origin + Vector3.UP * 1.3
	elif not _crank_target.is_empty():
		_crank_prompt.text = "WINCH\n[Hold E] reel in   [Hold Q] let out"
		_crank_prompt.global_position = _crank_target[0].winch_drum_position(_crank_target[1]) + Vector3.UP * 0.8
	elif coupler:
		if coupler.towed_by:
			_crank_prompt.text = "TRAILER\n[E] Unhitch"
		elif coupler.can_hitch():
			_crank_prompt.text = "TRAILER\n[E] Hitch up"
		else:
			_crank_prompt.text = "TRAILER\nBack a Tow Hitch up to here, then [E] hitch up"
		_crank_prompt.global_position = coupler.coupler_position() + Vector3.UP * 1.2


func _loot_manager() -> LootManager:
	return LootManager.find(get_tree())


func _carried_loot() -> Loot:
	var manager := _loot_manager()
	return manager.carried_by(name.to_int()) if manager else null


## Put down (in front of us) or throw (where the camera looks) the loot we carry.
func _release_loot(loot: Loot, throw: bool) -> void:
	var world_velocity := velocity + (_ride_velocity if _riding else Vector3.ZERO)
	var facing := Basis(Vector3.UP, model.rotation.y) * Vector3.FORWARD
	var from := held_part_holder.global_position
	if throw:
		var aim := -camera.global_basis.z
		loot.request_release(from + aim * 0.4, world_velocity + aim * THROW_SPEED + Vector3.UP * 2.0, _riding)
	else:
		loot.request_release(from + facing * 0.6, world_velocity, _riding)


func _nearest_free_vehicle() -> Vehicle:
	if _driving or _seated:
		return null
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if vehicle.can_reach_seat(global_position):
			return vehicle
	return null


## A crate gave us this part (see PartCrate).
func take_part(type: int) -> void:
	if held_part < 0:
		held_part = type
		_held_rotation = 0


func _nearest_part_crate() -> PartCrate:
	if _driving or _seated:
		return null
	var best: PartCrate = null
	for crate: PartCrate in get_tree().get_nodes_in_group("part_crates"):
		if crate.can_reach(global_position) and (best == null
				or global_position.distance_to(crate.global_position)
				< global_position.distance_to(best.global_position)):
			best = crate
	return best


func _nearest_part_bin() -> PartBin:
	if _driving or _seated:
		return null
	var best: PartBin = null
	for part_bin: PartBin in get_tree().get_nodes_in_group("part_bins"):
		if part_bin.can_reach(global_position) and (best == null
				or global_position.distance_to(part_bin.global_position)
				< global_position.distance_to(best.global_position)):
			best = part_bin
	return best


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
	var moved := global_position - old_position
	# A jump this big in one tick is the vehicle being put back after a fall:
	# come along, but don't count it as speed (it would fling us away later).
	if moved.length() < TELEPORT_DISTANCE:
		_ride_velocity = moved / delta
	else:
		# The vehicle's collision only moves there next tick: don't look for
		# it under us until then, or we'd think we fell off.
		_ride_teleported = true

	var spin := wrapf(_yaw_of(new_frame) - _yaw_of(_ride_frame), -PI, PI)
	_camera_yaw += spin
	model.rotation.y += spin
	velocity = velocity.rotated(Vector3.UP, spin)
	_ride_frame = new_frame


# --- Building ------------------------------------------------------------------

func _handle_building() -> void:
	_update_build_aim()
	var clicked := Input.is_action_just_pressed("place_part") and _mouse_ready()
	var right_clicked := Input.is_action_just_pressed("secondary") and _mouse_ready()
	if _ignore_next_click:
		clicked = false
		right_clicked = false
		if not Input.is_action_pressed("place_part") and not Input.is_action_pressed("secondary"):
			_ignore_next_click = false

	var carried := _carried_loot()
	if carried:
		if clicked:
			_release_loot(carried, true) # Throw it.
		return # Hands full: no building.

	var active_tool := _active_tool()
	if active_tool != Tools.Tool.NONE:
		_use_tool(active_tool, clicked, right_clicked)
		return # The tool takes the clicks.

	if held_part >= 0 and Input.is_action_just_pressed("rotate_part") and not Settings.input_blocked():
		_held_rotation = (_held_rotation + 1) % 4

	if clicked and held_part >= 0 and _aim_vehicle and _aim_fits:
		_aim_vehicle.request_place(held_part, _aim_placement)
		held_part = -1
	elif right_clicked:
		if held_part >= 0:
			held_part = -1 # Put it away.
		elif _aim_vehicle and _aim_vehicle.part_type_at(_aim_take_id) >= 0:
			# Take it off the vehicle into our hands (turned the way it was).
			var facing: Vector3 = _aim_vehicle.parts[_aim_take_id].placement.basis.z
			_held_rotation = posmod(roundi(atan2(facing.x, facing.z) / (PI * 0.5)), 4)
			held_part = _aim_vehicle.part_type_at(_aim_take_id)
			_aim_vehicle.request_take(_aim_take_id)


## Which part of a vehicle are we looking at? Aims from the camera through the
## middle of the screen. A new part goes flat against the surface we hit,
## lined up with the part it sits on (1 m steps); the part we hit is the one
## we'd take.
func _update_build_aim() -> void:
	_aim_vehicle = null
	if _driving:
		return
	var from := camera.global_position
	var to := from - camera.global_basis.z * (spring_arm.spring_length + BUILD_REACH)
	var query := PhysicsRayQueryParameters3D.create(from, to, WALKABLE_MASK, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.position.distance_to(global_position) > BUILD_REACH:
		return
	var vehicle := _vehicle_of(hit.collider)
	if not vehicle:
		return
	var to_local := vehicle.frame_transform.affine_inverse()
	var local_point: Vector3 = to_local * hit.position
	var local_normal: Vector3 = (to_local.basis * hit.normal).normalized()
	_aim_vehicle = vehicle
	var against := vehicle.part_of_shape(hit.collider, hit.shape)
	# Wheels have no shape of their own: aiming at the side they hang from
	# takes the wheel there.
	_aim_take_id = against if against >= 0 else vehicle.part_at_point(local_point + local_normal * 0.3)
	_aim_fits = false
	if held_part >= 0:
		_aim_placement = vehicle.placement_against(held_part, local_point, local_normal, against,
				Parts.rotation_basis(_held_rotation))
		_aim_fits = vehicle.can_place_part(held_part, _aim_placement)


## Real windows need the mouse captured before clicks count. (Headless test
## runs have no mouse at all.)
func _mouse_ready() -> bool:
	if Settings.input_blocked():
		return false
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or DisplayServer.get_name() == "headless"


func _update_held_visuals() -> void:
	for child in held_part_holder.get_children():
		child.queue_free()
	if _ghost:
		_ghost.queue_free()
		_ghost = null
	if held_part < 0:
		return
	held_part_holder.add_child(Parts.build_preview(held_part))

	# The see-through preview of where the part will go (only we see it).
	if is_multiplayer_authority():
		_ghost = Parts.build_preview(held_part)
		_ghost.top_level = true
		_ghost.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_ghost.visible = false
		if not _ghost_material:
			_ghost_material = StandardMaterial3D.new()
			_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		for mesh: MeshInstance3D in _ghost.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = _ghost_material
		add_child(_ghost)


func _update_ghost() -> void:
	if not _ghost:
		return
	_ghost.visible = _aim_vehicle != null
	if not _aim_vehicle:
		return
	_ghost.global_transform = _aim_vehicle.get_global_transform_interpolated() \
			* _aim_placement * Transform3D(Basis(), -Parts.cell_to_local(Vector3i.ZERO))
	_ghost_material.albedo_color = GHOST_OK_COLOR if _aim_fits else GHOST_BAD_COLOR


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
			_knocked_down = true
			_getup_left = GETUP_DELAY
			add_shake(0.6)
			var carried := _carried_loot()
			if carried:
				carried.request_release(global_position + Vector3.UP * 1.5, velocity, null) # Whoops.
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
	if _ride_teleported:
		_ride_teleported = false
		return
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


## Are our hands (or seat) busy: driving, sitting, knocked down, holding a
## part or carrying loot?
func is_busy() -> bool:
	return _driving != null or _seated != null or _knocked_down or held_part >= 0 \
			or _carried_loot() != null


## Could we go into garage build mode now? On foot, hands empty. Returns the
## vehicle (or trailer) nearest us that we could build on, or null.
func build_mode_target() -> Vehicle:
	if _driving or _seated or _knocked_down or held_part >= 0 or _carried_loot():
		return null
	var best: Vehicle = null
	var best_distance := BUILD_MODE_REACH
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		var distance := vehicle.global_position.distance_to(global_position)
		if distance < best_distance and BuildMode.can_build_on(vehicle) \
				and vehicle.get_parent() == get_tree().current_scene:
			best = vehicle
			best_distance = distance
	return best


func _vehicle_of(collider: Object) -> Vehicle:
	# A vehicle's Walkable body points at its vehicle ("ride_frame").
	if collider is Node and collider.is_in_group("rideable"):
		return collider.get_meta("ride_frame", null) as Vehicle
	return null


func _write_sync_state() -> void:
	sync_flags = (1 if is_on_floor() or _driving or _seated else 0) | (2 if _knocked_down else 0) \
			| (4 if _lasso_charge >= Tools.LASSO_TAP_TIME else 0) | (8 if _seated else 0)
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
		_update_ghost()
	else:
		_update_remote(delta)
	_animate(delta)


## Pose the bean body. Works the same for us and for other players: it only
## uses the replicated flags, and how fast the player is moving.
## Every machine, every player: a hop when they jump, a thump when they land
## after a fall. (Footsteps come from the body's walk cycle, see _ready.)
func _jump_and_land_sounds(delta: float, world_velocity: Vector3) -> void:
	var on_floor := sync_flags & 1 != 0
	if on_floor and not _was_on_floor and _air_time > 0.35:
		Sfx.play("thud", global_position, clampf(-22.0 + _air_time * 8.0, -22.0, -8.0), 1.6)
	elif not on_floor and _was_on_floor and world_velocity.y > 2.0:
		Sfx.play("boing", global_position, -12.0)
	_air_time = 0.0 if on_floor else _air_time + delta
	_was_on_floor = on_floor


func _animate(delta: float) -> void:
	var speed: float
	var world_velocity: Vector3
	if is_multiplayer_authority():
		speed = Vector2(velocity.x, velocity.z).length() # Relative to what we ride.
		world_velocity = velocity + (_ride_velocity if _riding else Vector3.ZERO)
	else:
		speed = _remote_speed
		world_velocity = _remote_velocity
	var knocked := sync_flags & 2 != 0
	model.set_ragdoll(knocked, world_velocity)
	var manager := _loot_manager()
	var carrying := held_part >= 0 or (manager != null and manager.carried_by(name.to_int()) != null)
	model.update_pose(delta, speed, sync_flags & 1 != 0, _is_driver(), carrying, sync_flags & 8 != 0)
	_jump_and_land_sounds(delta, world_velocity)
	held_part_holder.visible = not knocked
	var shown_tool := tool if not carrying and not _is_driver() else Tools.Tool.NONE
	if shown_tool != _tool_shown:
		_tool_shown = shown_tool
		for child in _tool_holder.get_children():
			child.queue_free()
		if shown_tool != Tools.Tool.NONE:
			_tool_holder.add_child(Tools.build_look(shown_tool))
	_tool_holder.visible = not knocked
	# Swinging a lasso: the coil goes round and round over our head.
	var swinging := sync_flags & 4 != 0 and shown_tool == Tools.Tool.ROPE and not knocked
	if swinging:
		var faster := 1.0 + (lasso_power() if is_multiplayer_authority() else 0.5)
		_swing_angle = wrapf(_swing_angle + delta * 9.0 * faster, 0.0, TAU)
	if not _tool_holder.top_level:
		if swinging:
			_tool_holder.transform = Transform3D(Basis(Vector3.UP, _swing_angle) * Basis(Vector3.RIGHT, PI * 0.5),
					Vector3(0, 2.3, 0) + Vector3(cos(_swing_angle), 0, sin(_swing_angle)) * 0.45)
		elif _tool_holder.position != TOOL_IN_HAND:
			_tool_holder.transform = Transform3D(Basis(), TOOL_IN_HAND)


func _is_driver() -> bool:
	var my_id := name.to_int()
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if vehicle.driver_id == my_id:
			return true
	return false


func _update_camera() -> void:
	# The camera rig is top-level with physics interpolation off: we place it
	# every rendered frame at the character's smoothed (interpolated) position,
	# so mouse look stays instant and movement looks smooth at any refresh rate.
	var target_shoulder := 0.0 if _driving else CAMERA_SHOULDER
	_camera_shoulder = lerpf(_camera_shoulder, target_shoulder, 1.0 - exp(-6.0 * get_process_delta_time()))
	# First person: blend the camera in to our eyes (and back out).
	var fp := _in_first_person()
	_view_blend = move_toward(_view_blend, 1.0 if fp else 0.0, VIEW_SWITCH_SPEED * get_process_delta_time())
	var blend := smoothstep(0.0, 1.0, _view_blend)
	var distance := DRIVE_CAMERA_DISTANCE if _driving else WALK_CAMERA_DISTANCE
	spring_arm.spring_length = lerpf(distance, 0.0, blend)
	if not fp:
		_camera_pitch = clampf(_camera_pitch, MIN_PITCH, MAX_PITCH)
	# Our own torso is hidden once the camera is (nearly) inside it.
	if blend > 0.8:
		camera.cull_mask &= ~BeanBody.OWN_BODY_LAYER
	else:
		camera.cull_mask |= BeanBody.OWN_BODY_LAYER
	_aim_dot.visible = (blend > 0.99 or _active_tool() != Tools.Tool.NONE) and not _driving
	_update_tool_label()
	var yaw_basis := Basis(Vector3.UP, _camera_yaw)
	var over_shoulder := Vector3.UP * CAMERA_HEIGHT + yaw_basis * Vector3(_camera_shoulder, 0.0, 0.0)
	var eye_height := EYE_HEIGHT - (BeanBody.SEAT_DROP if _seated else 0.0)
	var over_shoulder_height := Vector3.DOWN * (BeanBody.SEAT_DROP if _seated else 0.0)
	var eyes := Vector3.UP * eye_height + yaw_basis * Vector3(0.0, 0.0, -EYE_FORWARD)
	camera_pivot.global_position = get_global_transform_interpolated().origin \
			+ (over_shoulder + over_shoulder_height).lerp(eyes, blend)
	camera_pivot.global_rotation = Vector3(0.0, _camera_yaw, 0.0)
	spring_arm.rotation.x = _camera_pitch
	_place_held_part(blend)

	var delta := get_process_delta_time()
	# Shake: a wobble made of a few sine waves, strongest right after a hit.
	_shake = maxf(_shake - SHAKE_DECAY * delta, 0.0)
	var t := Time.get_ticks_msec() / 1000.0
	var wobble := Vector2(sin(t * 41.0) + 0.5 * sin(t * 23.0 + 1.3), sin(t * 37.0 + 0.7) + 0.5 * sin(t * 29.0))
	var amount := _shake * _shake * SHAKE_DISTANCE
	camera.h_offset = wobble.x * amount
	camera.v_offset = wobble.y * amount

	# Speed: widen the view a little when going fast.
	var speed := _riding.frame_velocity.length() if _riding else velocity.length()
	var fast := clampf(inverse_lerp(SPEED_FOV_FROM, SPEED_FOV_TO, speed), 0.0, 1.0)
	camera.fov = lerpf(camera.fov, Settings.fov + SPEED_FOV * fast, 1.0 - exp(-3.0 * delta))


## In first person right now? Not while knocked down: then the camera pulls
## out, so we see ourselves fly.
func _in_first_person() -> bool:
	return first_person and not _knocked_down


## Over our head, or (first person) in front of the camera where we can see it.
func _place_held_part(blend: float) -> void:
	var in_view := blend >= 0.5 and not _driving
	# A held part: in front of us. (Carried loot stays over our head, where it
	# doesn't block the view: it follows this holder, so leave it up there.)
	var part_in_hand := in_view and held_part >= 0
	if held_part_holder.top_level != part_in_hand:
		held_part_holder.top_level = part_in_hand
		# We place it every rendered frame ourselves, like the camera.
		held_part_holder.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF \
				if part_in_hand else Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		if not part_in_hand:
			held_part_holder.transform = HELD_ABOVE_HEAD
	if part_in_hand:
		held_part_holder.global_transform = camera.global_transform \
				* Transform3D(Basis.from_euler(Vector3(0.2, -0.5, 0.0)).scaled(Vector3.ONE * 0.4),
				FIRST_PERSON_HELD)
	# The tool: in the bean's hand, or in front of the camera.
	if _tool_holder.top_level != in_view:
		_tool_holder.top_level = in_view
		_tool_holder.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF \
				if in_view else Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		if not in_view:
			_tool_holder.transform = Transform3D(Basis(), TOOL_IN_HAND)
	if in_view:
		var swing := Basis(Vector3.RIGHT, -0.6) if _wrench_progress > 0.0 \
				and int(_wrench_progress * 8.0) % 2 == 0 else Basis()
		var at := FIRST_PERSON_TOOL
		if _lasso_charge >= Tools.LASSO_TAP_TIME: # Swinging the lasso round, up in view.
			at = Vector3(cos(_swing_angle) * 0.35, 0.3, -0.9 + sin(_swing_angle) * 0.25)
			swing = Basis(Vector3.RIGHT, PI * 0.5)
		_tool_holder.global_transform = camera.global_transform \
				* Transform3D(Basis.from_euler(Vector3(0.1, 0.25, 0.0)) * swing, at)


## A small dot in the middle of the screen, only in first person (aiming at a
## part or a piece of loot is harder without your body to judge by).
func _build_aim_dot() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_aim_dot = Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.85)
	style.set_corner_radius_all(4)
	style.border_color = Color(0, 0, 0, 0.5)
	style.set_border_width_all(1)
	_aim_dot.add_theme_stylebox_override("panel", style)
	_aim_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aim_dot.size = Vector2(7, 7)
	_aim_dot.set_anchors_preset(Control.PRESET_CENTER)
	_aim_dot.position -= _aim_dot.size * 0.5
	_aim_dot.visible = false
	layer.add_child(_aim_dot)
	_tool_label = Label.new()
	_tool_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tool_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tool_label.add_theme_font_size_override("font_size", 20)
	_tool_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_tool_label.add_theme_constant_override("outline_size", 6)
	_tool_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_tool_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_tool_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_tool_label.position.y -= 24
	layer.add_child(_tool_label)


# --- Tools ---------------------------------------------------------------------

## The tool we can use right now (none while our hands are full or we drive).
func _active_tool() -> int:
	if held_part >= 0 or _driving or _knocked_down or _carried_loot():
		_lasso_charge = -1.0
		return Tools.Tool.NONE
	if tool != Tools.Tool.ROPE:
		_lasso_charge = -1.0
	return tool


func _use_tool(active: int, clicked: bool, right_clicked: bool) -> void:
	var delta := get_physics_process_delta_time()
	_grab_cooldown = maxf(_grab_cooldown - delta, 0.0)
	match active:
		Tools.Tool.ROPE:
			var ropes := Ropes.find(get_tree())
			if ropes == null:
				return
			var holding := ropes.holding(name.to_int())
			if right_clicked:
				if _lasso_charge >= 0.0:
					_lasso_charge = -1.0 # Never mind.
				else:
					ropes.request_cut(camera.global_position, -camera.global_basis.z)
			elif clicked and holding:
				var end := _rope_end_at_aim() # Tie the end we hold.
				if not end.is_empty():
					ropes.request_tie(end)
			elif clicked:
				_lasso_charge = 0.0
			elif _lasso_charge >= 0.0:
				if Input.is_action_pressed("place_part"):
					_lasso_charge += delta # Swinging it round.
				elif _lasso_charge < Tools.LASSO_TAP_TIME:
					_lasso_charge = -1.0 # A click: tie it to what we aim at.
					var end := _rope_end_at_aim()
					if not end.is_empty():
						ropes.request_tie(end)
				else:
					_throw_lasso(ropes)
		Tools.Tool.WRENCH:
			var working := Input.is_action_pressed("place_part") and _mouse_ready() \
					and not _ignore_next_click and _aim_vehicle != null \
					and _aim_vehicle.is_part_damaged(_aim_take_id)
			if not working or _aim_take_id != _wrench_part:
				_wrench_progress = 0.0
				_wrench_part = _aim_take_id
			if not working:
				return
			var before := _wrench_progress
			_wrench_progress += delta
			if int(before * 4.0) != int(_wrench_progress * 4.0):
				var at: Vector3 = _aim_vehicle.part_position(_aim_take_id)
				Effects.sparks(at, (camera.global_position - at).normalized(), 0.4)
				Sfx.play("tick", at, -2.0, 0.8)
			if _wrench_progress >= Tools.wrench_time():
				_aim_vehicle.request_repair_part(_aim_take_id)
				_wrench_progress = 0.0
		Tools.Tool.GRABBER:
			if clicked and _grab_cooldown <= 0.0:
				var loot := _loot_at_aim()
				if loot:
					loot.request_yank()
					_grab_cooldown = Tools.grab_cooldown()
					Effects.puff(loot.global_position, Color(1, 0.9, 0.6), 0.4)
					Sfx.play("boing", loot.global_position, -4.0, 1.4)


## Let go of the lasso we swing: it flies where we look, further the longer we swung it.
func _throw_lasso(ropes: Ropes) -> void:
	var power := clampf((_lasso_charge - Tools.LASSO_TAP_TIME) / Tools.LASSO_CHARGE_TIME, 0.0, 1.0)
	_lasso_charge = -1.0
	var aim := -camera.global_basis.z
	var speed := lerpf(Tools.LASSO_MIN_SPEED, Tools.lasso_max_speed(), power)
	var world_velocity := velocity + (_ride_velocity if _riding else Vector3.ZERO)
	var from := global_position + Vector3.UP * 2.0 + aim * 0.5
	ropes.request_lasso(from, aim * speed + Vector3.UP * Tools.LASSO_LIFT + world_velocity)


## How far along the swing is (0 to 1), for the charge bar.
func lasso_power() -> float:
	if _lasso_charge < Tools.LASSO_TAP_TIME:
		return 0.0
	return clampf((_lasso_charge - Tools.LASSO_TAP_TIME) / Tools.LASSO_CHARGE_TIME, 0.0, 1.0)


## What the middle of the screen points at, up to `reach` from us: the ray hit
## ({position, collider}), or empty. Other players' bodies aren't in the
## physics world on our machine, so they're found by distance to the aim line.
func _aim_at(reach: float) -> Dictionary:
	var from := camera.global_position
	var direction := -camera.global_basis.z
	var length := spring_arm.spring_length + reach + 1.0
	var query := PhysicsRayQueryParameters3D.create(from, from + direction * length,
			1 | 2 | WALKABLE_MASK | 16, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var best_along: float = from.distance_to(hit.position) if not hit.is_empty() else length
	for player in get_tree().get_nodes_in_group("players"):
		if player == self:
			continue
		var chest: Vector3 = player.global_position + Ropes.PLAYER_POINT
		var along := (chest - from).dot(direction)
		if along <= 0.0 or along >= best_along:
			continue
		if chest.distance_to(from + direction * along) < 0.6:
			best_along = along
			hit = {position = chest, collider = player}
	if hit.is_empty() or hit.position.distance_to(global_position) > reach:
		return {}
	return hit


## The rope end ([path, point]) for what we aim at, or empty.
func _rope_end_at_aim() -> Array:
	var hit := _aim_at(Tools.REACH)
	if hit.is_empty():
		return []
	var collider: Object = hit.collider
	var vehicle := _vehicle_of(collider)
	if vehicle:
		return [str(vehicle.get_path()), vehicle.frame_transform.affine_inverse() * hit.position]
	if collider is Loot:
		return [str(collider.get_path()), collider.global_transform.affine_inverse() * hit.position]
	if collider is CharacterBody3D:
		return [str(collider.get_path()), Ropes.PLAYER_POINT]
	if collider is StaticBody3D:
		return ["", hit.position]
	return []


## The loot we aim at (or nearly: within a hand's width of the aim line).
func _loot_at_aim() -> Loot:
	var hit := _aim_at(Tools.grab_reach())
	if not hit.is_empty() and hit.collider is Loot:
		return hit.collider
	var from := camera.global_position
	var direction := -camera.global_basis.z
	var best: Loot = null
	var best_off := 0.8
	for loot: Loot in get_tree().get_nodes_in_group("loot"):
		if loot.carrier_id != 0 or loot.global_position.distance_to(global_position) > Tools.grab_reach():
			continue
		var along := (loot.global_position - from).dot(direction)
		if along <= 0.0:
			continue
		var off := loot.global_position.distance_to(from + direction * along)
		if off < best_off:
			best_off = off
			best = loot
	return best


## Ropes tied to us pull us along; a hard yank knocks us over.
func _apply_rope_pull() -> void:
	var ropes := Ropes.find(get_tree())
	if ropes == null:
		return
	var pull := ropes.player_pull(self, _riding)
	if pull == Vector3.ZERO:
		return
	if pull.length() > ROPE_KNOCK_SPEED and not _knocked_down:
		_knocked_down = true
		_getup_left = GETUP_DELAY
		pull.y += 2.5
		add_shake(0.4)
		var carried := _carried_loot()
		if carried:
			carried.request_release(global_position + Vector3.UP * 1.5, velocity + pull, null)
	velocity += pull


func _update_tool_label() -> void:
	var active := _active_tool()
	if tool == Tools.Tool.NONE or _driving:
		_tool_label.text = ""
		return
	var ropes := Ropes.find(get_tree())
	var text: String = Tools.NAMES[tool].to_upper() + ":  "
	if active == Tools.Tool.NONE:
		text += "(hands full)"
	elif tool == Tools.Tool.ROPE and _lasso_charge >= Tools.LASSO_TAP_TIME:
		var bars := int(lasso_power() * 10.0)
		text += "Swinging... [%s%s]  Let go to throw  |  Right-click: never mind" \
				% ["|".repeat(bars), ".".repeat(10 - bars)]
	elif tool == Tools.Tool.ROPE and ropes and ropes.holding(name.to_int()):
		text += Tools.HOLDING_ROPE_HINT
	elif tool == Tools.Tool.WRENCH and _wrench_progress > 0.0:
		text += "Fixing... %d%%" % int(_wrench_progress / Tools.wrench_time() * 100.0)
	else:
		text += Tools.HINTS[tool]
	_tool_label.text = text + "   [%d] put away" % tool


## Shake our camera (0-1; adds up, to at most 1).
func add_shake(amount: float) -> void:
	_shake = minf(_shake + amount, 1.0)


## A vehicle hit something: shake hard if we're on it, less if we're close by.
func _on_vehicle_crashed(strength: float, at: Vector3, vehicle: Vehicle) -> void:
	var amount := clampf(strength * 0.5, 0.2, 0.9)
	if _riding != vehicle:
		amount *= 0.5 * clampf(1.0 - global_position.distance_to(at) / SHAKE_RANGE, 0.0, 1.0)
	add_shake(amount)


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

	var previous_local := _shown_local
	var previous_global := global_position
	var t := 1.0 - exp(-REMOTE_SMOOTHING * delta)
	_shown_local = _shown_local.lerp(sync_position, t)
	_shown_yaw = lerp_angle(_shown_yaw, sync_yaw, t)

	global_position = frame * _shown_local
	model.rotation.y = _yaw_of(frame) + _shown_yaw
	_push_shown_out_of_vehicles()

	# Estimate how fast they're walking (relative to what they ride) and moving.
	if delta > 0.0:
		var step := _shown_local - previous_local
		var smooth := 1.0 - exp(-10.0 * delta)
		_remote_speed = lerpf(_remote_speed, Vector2(step.x, step.z).length() / delta, smooth)
		_remote_velocity = _remote_velocity.lerp((global_position - previous_global) / delta, smooth)


## Where a ridden object is drawn this frame (smoothed between physics ticks).
func _frame_transform(frame_path: String) -> Transform3D:
	if frame_path.is_empty():
		return Transform3D.IDENTITY
	var node := get_node_or_null(frame_path) as Node3D
	return node.get_global_transform_interpolated() if node else Transform3D.IDENTITY


static func _yaw_of(t: Transform3D) -> float:
	return t.basis.get_euler().y
