extends CharacterBody3D
## A networked player character.
##
## Who controls what:
## - The node's name is the peer id of the player who owns it ("1" = host).
## - The OWNER reads input, moves the character and runs physics.
## - Everyone else just shows it, smoothly following the owner's updates.
##
## Riding things (the key trick for a vehicle game):
## When standing on something in the "rideable" group (the test platform now,
## the vehicle later), the owner sends its position RELATIVE TO THAT OBJECT.
## Other players then place it relative to their own copy of the object.
## Players riding a moving vehicle then stay glued to it on every screen,
## instead of lagging behind and sliding around.

const WALK_SPEED := 6.0
const JUMP_VELOCITY := 6.5
const GROUND_ACCEL := 45.0
const AIR_ACCEL := 12.0
const TURN_SPEED := 12.0
const MOUSE_SENSITIVITY := 0.0025
const MIN_PITCH := -1.2
const MAX_PITCH := 0.5
const FALL_RESPAWN_HEIGHT := -25.0
## Physics layer 1: ground, props and vehicles (see Project Settings > Layer Names).
const WORLD_LAYER := 1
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
var _ride_body: Node3D = null

# Remote-side state (what we're currently showing)
var _has_received_state := false
var _shown_frame := ""
var _shown_local := Vector3.ZERO
var _shown_yaw := 0.0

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
	display_name = Network.player_name
	_respawn()
	_capture_mouse(true)


func _setup_remote_player() -> void:
	# Remote characters are positioned by network data, not by physics.
	set_physics_process(false)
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
	global_position = spawn
	velocity = Vector3.ZERO
	_ride_body = null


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

	# Turn along with rotating platforms/vehicles we're standing on.
	if is_on_floor():
		var spin := get_platform_angular_velocity().y * delta
		_camera_yaw += spin
		model.rotation.y += spin

	if not is_on_floor():
		velocity.y -= gravity * delta

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	# Movement is relative to where the camera looks.
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := Basis(Vector3.UP, _camera_yaw) * Vector3(input.x, 0.0, input.y)
	var target := direction * WALK_SPEED
	var accel := GROUND_ACCEL if is_on_floor() else AIR_ACCEL
	var horizontal := Vector2(velocity.x, velocity.z).move_toward(
			Vector2(target.x, target.z), accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.y

	# Godot's CharacterBody3D carries us along with moving floors automatically.
	move_and_slide()

	if direction.length_squared() > 0.01:
		var facing := atan2(-direction.x, -direction.z)
		model.rotation.y = lerp_angle(model.rotation.y, facing, TURN_SPEED * delta)

	if global_position.y < FALL_RESPAWN_HEIGHT:
		_respawn()

	_update_ride_body()
	_write_sync_state()


func _process(delta: float) -> void:
	if is_multiplayer_authority():
		camera_pivot.rotation.y = _camera_yaw
		spring_arm.rotation.x = _camera_pitch
	else:
		_update_remote(delta)


func _update_ride_body() -> void:
	if not is_on_floor():
		return # Keep the old one mid-jump, so jumping on a vehicle stays smooth.
	# Look straight down to see what we're standing on. (Godot's slide collisions
	# can skip the floor on ticks where we're walking, so we don't rely on them.)
	var query := PhysicsRayQueryParameters3D.create(
			global_position + Vector3.UP * 0.5,
			global_position + Vector3.DOWN * 0.5,
			WORLD_LAYER, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return # Standing on an edge with nothing right below: keep what we had.
	var collider: Object = hit.collider
	_ride_body = collider if collider is Node3D and collider.is_in_group("rideable") else null


func _write_sync_state() -> void:
	if is_instance_valid(_ride_body) and _ride_body.is_inside_tree():
		var frame := _ride_body.global_transform
		sync_frame = str(_ride_body.get_path())
		sync_position = frame.affine_inverse() * global_position
		sync_yaw = model.rotation.y - _yaw_of(frame)
	else:
		_ride_body = null
		sync_frame = ""
		sync_position = global_position
		sync_yaw = model.rotation.y


func _capture_mouse(captured: bool) -> void:
	if captured and get_viewport().gui_get_focus_owner() != null:
		return # Don't steal the mouse while a menu text box is focused.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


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


func _frame_transform(frame_path: String) -> Transform3D:
	if frame_path.is_empty():
		return Transform3D.IDENTITY
	var node := get_node_or_null(frame_path) as Node3D
	return node.global_transform if node else Transform3D.IDENTITY


static func _yaw_of(t: Transform3D) -> float:
	return t.basis.get_euler().y
