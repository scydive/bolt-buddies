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

## Cycle through every colour (the Rainbow colour from the wardrobe).
var rainbow := false

var _material: StandardMaterial3D
## The hat on our head (a ShopCatalog.HATS id), and the spinning propeller if
## it's the beanie.
var _hat_id := ""
var _hat: Node3D
var _propeller: Node3D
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


func _process(delta: float) -> void:
	if rainbow:
		color = Color.from_hsv(fmod(Time.get_ticks_msec() / 6000.0, 1.0), 0.7, 0.95)
	if _propeller:
		_propeller.rotate_y(delta * 14.0)


## Put on a hat (a ShopCatalog.HATS id; "" takes it off).
func set_hat(id: String) -> void:
	if id == _hat_id and (_hat != null or id == ""):
		return
	_hat_id = id
	if _hat:
		_hat.queue_free()
		_hat = null
		_propeller = null
	if id == "" or _torso == null:
		return
	_hat = build_hat(id)
	_hat.name = "Hat"
	_torso.add_child(_hat) # On the torso, so a ragdoll copy keeps it on too.
	for mesh: MeshInstance3D in _hat.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = OWN_BODY_LAYER # Not in the way in first person.
	_propeller = _hat.get_node_or_null("Propeller")


## A hat, made of simple shapes, sitting where the top of the torso is
## (torso space: its middle is at 0, its top at BODY_HEIGHT / 2).
static func build_hat(id: String) -> Node3D:
	var hat := Node3D.new()
	match id:
		"cap":
			var red := Color(0.85, 0.15, 0.15)
			hat.add_child(_hat_part(_hemisphere(0.37), red, Vector3(0, 0.4, 0)))
			hat.add_child(_hat_part(_box_mesh(Vector3(0.44, 0.03, 0.28)), red.darkened(0.15),
					Vector3(0, 0.42, -0.36)))
		"party":
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 0.19
			cone.height = 0.5
			hat.add_child(_hat_part(cone, Color(0.95, 0.35, 0.7), Vector3(0, 0.82, 0.02),
					Basis(Vector3.RIGHT, 0.12)))
			hat.add_child(_hat_part(_sphere_mesh(0.06), Color(1, 0.9, 0.2), Vector3(0, 1.07, 0.05)))
		"beanie":
			hat.add_child(_hat_part(_hemisphere(0.37), Color(0.25, 0.45, 0.95), Vector3(0, 0.4, 0)))
			hat.add_child(_hat_part(_cylinder_mesh(0.015, 0.12), Color(0.3, 0.3, 0.3), Vector3(0, 0.82, 0)))
			var propeller := Node3D.new()
			propeller.name = "Propeller"
			propeller.position = Vector3(0, 0.89, 0)
			propeller.add_child(_hat_part(_box_mesh(Vector3(0.24, 0.015, 0.07)), Color(0.95, 0.25, 0.2),
					Vector3(0.12, 0, 0)))
			propeller.add_child(_hat_part(_box_mesh(Vector3(0.24, 0.015, 0.07)), Color(1, 0.85, 0.2),
					Vector3(-0.12, 0, 0)))
			hat.add_child(propeller)
		"top":
			var black := Color(0.1, 0.1, 0.12)
			hat.add_child(_hat_part(_cylinder_mesh(0.34, 0.03), black, Vector3(0, 0.57, 0)))
			hat.add_child(_hat_part(_cylinder_mesh(0.22, 0.45), black, Vector3(0, 0.8, 0)))
			hat.add_child(_hat_part(_cylinder_mesh(0.225, 0.07), Color(0.75, 0.12, 0.12), Vector3(0, 0.63, 0)))
		"viking":
			var steel := Color(0.62, 0.64, 0.68)
			hat.add_child(_hat_part(_hemisphere(0.38), steel, Vector3(0, 0.38, 0)))
			hat.add_child(_hat_part(_cylinder_mesh(0.385, 0.06), Color(0.55, 0.38, 0.2), Vector3(0, 0.4, 0)))
			for side: float in [-1.0, 1.0]:
				var horn := CylinderMesh.new()
				horn.top_radius = 0.0
				horn.bottom_radius = 0.08
				horn.height = 0.32
				hat.add_child(_hat_part(horn, Color(0.97, 0.94, 0.85), Vector3(side * 0.4, 0.62, 0),
						Basis(Vector3.BACK, side * 0.75)))
		"crown":
			var gold := Color(1.0, 0.8, 0.2)
			hat.add_child(_hat_part(_cylinder_mesh(0.21, 0.14), gold, Vector3(0, 0.62, 0), Basis(), true))
			for i in 5:
				var angle := TAU * i / 5.0
				var spike := CylinderMesh.new()
				spike.top_radius = 0.0
				spike.bottom_radius = 0.06
				spike.height = 0.15
				hat.add_child(_hat_part(spike, gold, Vector3(sin(angle) * 0.17, 0.76, cos(angle) * 0.17),
						Basis(), true))
			hat.add_child(_hat_part(_sphere_mesh(0.045), Color(0.85, 0.1, 0.2), Vector3(0, 0.62, -0.21)))
	return hat


static func _hat_part(mesh: Mesh, c: Color, at: Vector3, basis := Basis(), shiny := false) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = c
	material.roughness = 0.3 if shiny else 0.6
	material.metallic = 0.8 if shiny else 0.0
	node.material_override = material
	node.transform = Transform3D(basis, at)
	return node


static func _hemisphere(radius: float) -> SphereMesh:
	var mesh := _sphere_mesh(radius)
	mesh.is_hemisphere = true
	mesh.height = radius
	return mesh


static func _sphere_mesh(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return mesh


static func _cylinder_mesh(radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	return mesh


static func _box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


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
