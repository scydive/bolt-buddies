class_name BeanBody
extends Node3D
## The goofy bean-shaped character body: a bean with eyes and stubby arms and
## legs, built from simple shapes and animated in code (no animation files).
##
## The player script calls update_pose() every frame with how it's moving, and
## set_ragdoll() when it gets knocked down.
##
## Ragdoll (just for show): the body is swapped for loose physics pieces joined
## at the shoulders and hips. The torso is pulled along with the player's
## invisible capsule, which still decides where the player really is; the arms
## and legs just flop. Every machine simulates its own copy, so it costs no
## network traffic, and nobody can tell the flopping differs a bit per screen.
##
## The bean faces -Z, like the rest of the player.

const BODY_RADIUS := 0.38
const BODY_HEIGHT := 1.25
const BODY_CENTER_Y := 1.15
const HIP := Vector3(0.17, 0.6, 0.0)
const LEG_LENGTH := 0.55
const LEG_RADIUS := 0.12
const SHOULDER := Vector3(0.36, 1.2, 0.0)
const ARM_LENGTH := 0.5
const ARM_RADIUS := 0.1
## Sitting: the body goes this much lower (m), legs out in front.
const SEAT_DROP := 0.3
## Arms hang a little away from the body.
const ARM_REST_ANGLE := 0.25

## A render layer only for our own torso (and its eyes). The first-person camera
## leaves it out, so we don't see the inside of our own head; everyone else's
## cameras still see it.
const OWN_BODY_LAYER := 1 << 19

## How quickly limbs move to their target pose.
const POSE_SMOOTHING := 15.0
## How strongly the ragdoll torso is pulled towards the capsule.
const RAGDOLL_FOLLOW := 10.0

var color := Color.WHITE:
	set(value):
		color = value
		if _material:
			_material.albedo_color = value

var _material: StandardMaterial3D
## Everything that bobs and squashes: the torso and the limbs.
var _body_root: Node3D
var _torso: MeshInstance3D
var _arm_left: Node3D
var _arm_right: Node3D
var _leg_left: Node3D
var _leg_right: Node3D
var _walk_phase := 0.0
## A foot touched the ground (twice per walk cycle). The player plays a step.
signal stepped
var _time := 0.0
var _squash := 0.0
var _was_on_floor := true
var _drop := 0.0 # How far down we are for sitting (smoothed).

var _ragdoll: Node3D = null
var _ragdoll_torso: RigidBody3D = null
var _last_follow_target := Vector3.ZERO


func _ready() -> void:
	_material = StandardMaterial3D.new()
	_material.albedo_color = color
	_build_body()


# --- Animation --------------------------------------------------------------

## speed: walking speed (m/s). on_floor: standing on something. driving: in a
## driver seat (hands on the wheel). carrying: holding a part up over our head.
## seated: sitting in a seat (legs out in front, hands on the armrests).
func update_pose(delta: float, speed: float, on_floor: bool, driving: bool, carrying: bool,
		seated := false) -> void:
	_time += delta
	if _ragdoll:
		return

	if on_floor and not _was_on_floor:
		_squash = 1.0 # Landed: squash!
	_was_on_floor = on_floor
	_squash = move_toward(_squash, 0.0, delta * 5.0)

	var walk := clampf(speed / 6.0, 0.0, 1.0)
	var bob := 0.0
	# Target rotations (x = swing forward/back, z = raise sideways).
	var arm_l := Vector3(0, 0, ARM_REST_ANGLE)
	var arm_r := Vector3(0, 0, -ARM_REST_ANGLE)
	var leg_l := Vector3.ZERO
	var leg_r := Vector3.ZERO

	var drop := 0.0
	if driving:
		arm_l = Vector3(1.3, 0, 0.1) # Hands forward on the steering wheel.
		arm_r = Vector3(1.3, 0, -0.1)
	elif seated:
		drop = SEAT_DROP
		leg_l = Vector3(1.45, 0, 0.05) # Legs out in front, a little apart.
		leg_r = Vector3(1.45, 0, -0.05)
		arm_l = Vector3(0.5, 0, 0.35) # Hands on the armrests.
		arm_r = Vector3(0.5, 0, -0.35)
	elif on_floor:
		if walk > 0.05:
			var before := _walk_phase
			_walk_phase += delta * (5.0 + speed * 1.5)
			if int(before / PI) != int(_walk_phase / PI):
				stepped.emit()
		var swing := sin(_walk_phase) * 0.8 * walk
		leg_l.x = swing
		leg_r.x = -swing
		arm_l.x = -swing * 0.8
		arm_r.x = swing * 0.8
		bob = absf(sin(_walk_phase)) * 0.07 * walk
		if carrying:
			arm_l = Vector3(0, 0, 2.75) # Both arms up, holding the part overhead.
			arm_r = Vector3(0, 0, -2.75)
	else:
		# In the air: arms up and flailing, legs kicking.
		var flail := sin(_time * 18.0) * 0.35
		arm_l = Vector3(flail, 0, 2.3)
		arm_r = Vector3(-flail, 0, -2.3)
		leg_l.x = 0.7
		leg_r.x = -0.3

	var t := 1.0 - exp(-POSE_SMOOTHING * delta)
	_arm_left.rotation = _arm_left.rotation.lerp(arm_l, t)
	_arm_right.rotation = _arm_right.rotation.lerp(arm_r, t)
	_leg_left.rotation = _leg_left.rotation.lerp(leg_l, t)
	_leg_right.rotation = _leg_right.rotation.lerp(leg_r, t)

	var squash := _squash * 0.25
	_body_root.scale = Vector3(1.0 + squash * 0.5, 1.0 - squash, 1.0 + squash * 0.5)
	_drop = lerpf(_drop, drop, t)
	_body_root.position.y = bob - _drop


# --- Ragdoll ----------------------------------------------------------------

func is_ragdoll() -> bool:
	return _ragdoll != null


## velocity: how fast the player is flying when they go limp (world space).
func set_ragdoll(on: bool, velocity := Vector3.ZERO) -> void:
	if on == is_ragdoll():
		return
	if on:
		_start_ragdoll(velocity)
	else:
		_stop_ragdoll()


func _physics_process(delta: float) -> void:
	if not _ragdoll_torso:
		return
	# Pull the torso towards where the player's capsule is (and how it's moving).
	var target := (get_parent() as Node3D).global_position + Vector3.UP * BODY_CENTER_Y
	var target_velocity := (target - _last_follow_target) / delta
	_last_follow_target = target
	_ragdoll_torso.linear_velocity = target_velocity \
			+ (target - _ragdoll_torso.global_position) * RAGDOLL_FOLLOW


func _start_ragdoll(velocity: Vector3) -> void:
	_ragdoll = Node3D.new()
	_ragdoll.name = "Ragdoll"
	_ragdoll.top_level = true # Moves on its own, not with the player.
	# The player may have interpolation off (other players are placed by hand),
	# but these pieces are moved by physics, so they want it on.
	_ragdoll.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	add_child(_ragdoll)

	_ragdoll_torso = _make_piece(_torso, BODY_RADIUS, BODY_HEIGHT, 20.0, velocity)
	_ragdoll_torso.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-4, 4), randf_range(-8, 8))
	_ragdoll_torso.angular_damp = 0.5
	_last_follow_target = _ragdoll_torso.global_position
	for limb: Node3D in [_arm_left, _arm_right, _leg_left, _leg_right]:
		var mesh := limb.get_child(0) as MeshInstance3D
		var is_arm := limb == _arm_left or limb == _arm_right
		var piece := _make_piece(mesh, ARM_RADIUS if is_arm else LEG_RADIUS,
				ARM_LENGTH if is_arm else LEG_LENGTH, 3.0, velocity)
		# A ball joint at the shoulder or hip.
		var joint := PinJoint3D.new()
		_ragdoll.add_child(joint)
		joint.global_position = limb.global_position
		joint.node_a = joint.get_path_to(_ragdoll_torso)
		joint.node_b = joint.get_path_to(piece)

	_body_root.visible = false


func _stop_ragdoll() -> void:
	_ragdoll.queue_free()
	_ragdoll = null
	_ragdoll_torso = null
	_body_root.visible = true
	_squash = 1.0 # Pop back up.
	_was_on_floor = true


## A loose physics copy of one body part, where that part is right now.
func _make_piece(source: MeshInstance3D, radius: float, height: float, mass: float,
		velocity: Vector3) -> RigidBody3D:
	var piece := RigidBody3D.new()
	piece.collision_layer = 0
	piece.collision_mask = 1 # Flops on the world only.
	piece.mass = mass
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = maxf(height, radius * 2.0)
	shape.shape = capsule
	piece.add_child(shape)
	var look := source.duplicate() as MeshInstance3D # Includes the eyes, for the torso.
	look.transform = Transform3D.IDENTITY
	piece.add_child(look)
	_ragdoll.add_child(piece)
	piece.global_transform = source.global_transform.orthonormalized()
	piece.linear_velocity = velocity
	return piece


# --- Building the body ------------------------------------------------------

func _build_body() -> void:
	_body_root = Node3D.new()
	_body_root.name = "Body"
	add_child(_body_root)

	_torso = _capsule(BODY_RADIUS, BODY_HEIGHT, _material)
	_torso.name = "Torso"
	_torso.position.y = BODY_CENTER_Y
	_body_root.add_child(_torso)

	# Big goofy eyes on the front (-Z).
	var white := _flat_material(Color(1, 1, 1))
	var black := _flat_material(Color(0.05, 0.05, 0.08))
	for side in [-1.0, 1.0]:
		var eye := _sphere(0.1, white)
		eye.position = Vector3(side * 0.14, 0.3, -BODY_RADIUS + 0.06)
		_torso.add_child(eye)
		var pupil := _sphere(0.05, black)
		pupil.position = Vector3(0, 0, -0.08)
		eye.add_child(pupil)
	for mesh in [_torso] + _torso.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = OWN_BODY_LAYER # Only this layer, or the camera would still see it.

	_arm_left = _limb("ArmLeft", Vector3(SHOULDER.x, SHOULDER.y, 0), ARM_RADIUS, ARM_LENGTH)
	_arm_right = _limb("ArmRight", Vector3(-SHOULDER.x, SHOULDER.y, 0), ARM_RADIUS, ARM_LENGTH)
	_leg_left = _limb("LegLeft", Vector3(HIP.x, HIP.y, 0), LEG_RADIUS, LEG_LENGTH)
	_leg_right = _limb("LegRight", Vector3(-HIP.x, HIP.y, 0), LEG_RADIUS, LEG_LENGTH)
	_arm_left.rotation.z = ARM_REST_ANGLE
	_arm_right.rotation.z = -ARM_REST_ANGLE


## A limb hanging down from a pivot (shoulder or hip). Rotate the pivot to swing it.
func _limb(limb_name: String, pivot_position: Vector3, radius: float, length: float) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = limb_name
	pivot.position = pivot_position
	var mesh := _capsule(radius, length, _material)
	mesh.position.y = -length * 0.5
	pivot.add_child(mesh)
	_body_root.add_child(pivot)
	return pivot


func _capsule(radius: float, height: float, material: Material) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = maxf(height, radius * 2.0)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	return node


func _sphere(radius: float, material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	return node


func _flat_material(c: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = c
	material.roughness = 0.4
	return material
