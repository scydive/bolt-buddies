class_name Parts
## The catalog of buildable vehicle parts, and the building grid.
##
## Parts snap to a grid of 1 m cells in the vehicle's own space. Cell (0, 0, 0)
## sits on top of the middle of the bed. The bed itself fills the cells at
## y = -1 (see Vehicle.BED_CELLS).
##
## Every part is built from simple shapes in code here, so there are no assets
## to manage yet. To give a part nicer looks later, change its _build_* function
## (for example, to load a model) and keep the collision shapes the same.

enum Type { BLOCK, WHEEL, RAMP, BOOSTER }

const CELL_SIZE := 1.0
## Where the centre of cell (0, 0, 0) is, in the vehicle's space (on the bed).
const GRID_ORIGIN := Vector3(0.0, 0.7, 0.0)

const NAMES := {
	Type.BLOCK: "Block",
	Type.WHEEL: "Wheel",
	Type.RAMP: "Ramp",
	Type.BOOSTER: "Booster",
}
## Mass added to the vehicle per part (kg).
const MASS := {
	Type.BLOCK: 25.0,
	Type.WHEEL: 15.0,
	Type.RAMP: 20.0,
	Type.BOOSTER: 15.0,
}
const COLORS := {
	Type.BLOCK: Color(0.35, 0.55, 0.85),
	Type.WHEEL: Color(0.12, 0.13, 0.16),
	Type.RAMP: Color(0.55, 0.75, 0.35),
	Type.BOOSTER: Color(0.85, 0.25, 0.25),
}

const WHEEL_RADIUS := 0.45
## Boosters push along their local +Z (before rotation) with this force (N).
const BOOSTER_FORCE := 6000.0
## Boosters stop pushing above this speed (m/s), so a long boost can't send
## the vehicle off to the moon.
const BOOSTER_MAX_SPEED := 24.0


static func cell_to_local(cell: Vector3i) -> Vector3:
	return GRID_ORIGIN + Vector3(cell) * CELL_SIZE


static func local_to_cell(local_position: Vector3) -> Vector3i:
	return Vector3i(((local_position - GRID_ORIGIN) / CELL_SIZE).round())


## rotation_steps: 0-3, quarter turns around the vehicle's up axis.
static func rotation_basis(rotation_steps: int) -> Basis:
	return Basis(Vector3.UP, rotation_steps * PI * 0.5)


## Builds a part placed in `cell`, in the vehicle's space. Returns:
## - "visual": Node3D with the meshes (add it as a child of the vehicle)
## - "shapes": CollisionShape3Ds (add them as direct children of the vehicle body)
## - "wheel": a VehicleWheel3D for wheels (add it to the vehicle), else null
## - "flame": the booster flame Node3D (show it while boosting), else null
static func build(type: Type, cell: Vector3i, rotation_steps: int) -> Dictionary:
	var placement := Transform3D(rotation_basis(rotation_steps), cell_to_local(cell))
	var result := {visual = Node3D.new(), shapes = [], wheel = null, flame = null}
	var visual: Node3D = result.visual
	visual.name = "%s_%d_%d_%d" % [NAMES[type], cell.x, cell.y, cell.z]
	visual.transform = placement

	match type:
		Type.BLOCK:
			visual.add_child(_mesh(_box_mesh(Vector3.ONE * 0.98), COLORS[type]))
			result.shapes.append(_shape(_box_shape(Vector3.ONE), placement))
		Type.RAMP:
			var wedge := _mesh(_ramp_mesh(), COLORS[type])
			wedge.rotation_degrees = Vector3(0, -90, 0) # Prism slopes along X; turn it to slope along Z.
			visual.add_child(wedge)
			result.shapes.append(_shape(_ramp_shape(), placement))
		Type.BOOSTER:
			var body := _mesh(_cylinder_mesh(0.3, 0.9), COLORS[type])
			body.rotation_degrees = Vector3(90, 0, 0)
			visual.add_child(body)
			var flame := _mesh(_cylinder_mesh(0.2, 0.8, 0.02), Color(1.0, 0.6, 0.1), true)
			flame.rotation_degrees = Vector3(-90, 0, 0)
			flame.position = Vector3(0, 0, -0.85)
			flame.visible = false
			visual.add_child(flame)
			result.flame = flame
			result.shapes.append(_shape(_box_shape(Vector3(0.6, 0.6, 0.9)), placement))
		Type.WHEEL:
			# The wheel IS the part: VehicleBody3D drives with every VehicleWheel3D
			# child it has. It hangs below its cell by the suspension length.
			var wheel := VehicleWheel3D.new()
			wheel.name = visual.name
			wheel.position = placement.origin
			wheel.use_as_traction = true
			wheel.use_as_steering = cell.z > 0 # Front half of the vehicle steers.
			wheel.wheel_radius = WHEEL_RADIUS
			wheel.wheel_rest_length = 0.3
			wheel.suspension_travel = 0.3
			wheel.suspension_stiffness = 40.0
			wheel.suspension_max_force = 12000.0
			wheel.damping_compression = 2.0
			wheel.damping_relaxation = 2.5
			wheel.wheel_friction_slip = 2.5
			wheel.wheel_roll_influence = 0.3
			var tyre := _mesh(_cylinder_mesh(WHEEL_RADIUS, 0.35), COLORS[type])
			tyre.rotation_degrees = Vector3(0, 0, 90)
			wheel.add_child(tyre)
			result.wheel = wheel
	return result


## Just the look of a part, centred on the origin (for previews and part bins).
static func build_preview(type: Type) -> Node3D:
	var built := build(type, Vector3i.ZERO, 0)
	var root := Node3D.new()
	var source: Node3D = built.wheel if built.wheel else built.visual
	for child in source.get_children():
		if child == built.flame:
			continue
		source.remove_child(child)
		root.add_child(child)
	built.visual.free()
	if built.wheel:
		built.wheel.free()
	for shape: CollisionShape3D in built.shapes:
		shape.free()
	return root


## A loose copy of a part that flies off and disappears (crash debris).
## Only for show: every machine makes its own, so it costs no network traffic.
static func build_debris(type: Type, world_transform: Transform3D, velocity: Vector3) -> RigidBody3D:
	var debris := RigidBody3D.new()
	debris.collision_layer = 0
	debris.collision_mask = 1 # Bounces off the world only.
	debris.mass = MASS[type]
	var preview := build_preview(type)
	debris.add_child(preview)
	var shape := CollisionShape3D.new()
	shape.shape = _box_shape(Vector3.ONE * 0.8)
	debris.add_child(shape)
	debris.transform = world_transform
	debris.linear_velocity = velocity
	debris.angular_velocity = Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6))
	return debris


# --- Shape and mesh helpers --------------------------------------------------

static func _shape(shape: Shape3D, placement: Transform3D) -> CollisionShape3D:
	var node := CollisionShape3D.new()
	node.shape = shape
	node.transform = placement
	return node


static func _box_shape(size: Vector3) -> BoxShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	return shape


## A wedge: flat bottom, rising from the front (+Z) up to the back (-Z).
static func _ramp_points() -> PackedVector3Array:
	return PackedVector3Array([
		Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5),
		Vector3(-0.5, -0.5, 0.5), Vector3(0.5, -0.5, 0.5),
		Vector3(-0.5, 0.5, -0.5), Vector3(0.5, 0.5, -0.5),
	])


static func _ramp_shape() -> ConvexPolygonShape3D:
	var shape := ConvexPolygonShape3D.new()
	shape.points = _ramp_points()
	return shape


## Godot's PrismMesh with its peak over the left edge is a wedge (sloping along X).
static func _ramp_mesh() -> Mesh:
	var mesh := PrismMesh.new()
	mesh.size = Vector3.ONE * 0.98
	mesh.left_to_right = 0.0
	return mesh


static func _box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


static func _cylinder_mesh(radius: float, height: float, top_radius := -1.0) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.height = height
	return mesh


static func _mesh(mesh: Mesh, color: Color, glowing := false) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if glowing:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 3.0
	node.material_override = material
	return node
