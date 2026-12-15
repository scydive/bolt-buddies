@tool
class_name Scatter
extends Node3D
## Trees, bushes and flowers sprinkled over the terrain (a RouteTerrain named
## "Terrain" next to us), never on the road or in canyons.
##
## Everything is drawn with a few MultiMeshes (one draw for all trees), and the
## trees get a trunk to bump into. The same seed makes the same meadow on every
## machine, so nothing needs to be sent.

@export var terrain_path := NodePath("../Terrain")
@export var trees := 700
@export var bushes := 500
@export var flowers := 6000
## Nothing closer to the road's middle than this (m).
@export var road_clearance := 13.0
@export var seed_ := 11
@export var rebuild := false:
	set(value):
		if value and is_inside_tree():
			build()

const CROWN_COLORS := [Color(0.27, 0.55, 0.22), Color(0.33, 0.62, 0.25), Color(0.42, 0.66, 0.24),
		Color(0.22, 0.48, 0.24)]
const FLOWER_COLORS := [Color(1, 0.95, 0.4), Color(1, 1, 1), Color(0.95, 0.5, 0.7),
		Color(0.65, 0.55, 1.0), Color(1, 0.6, 0.25)]


func _ready() -> void:
	build()


func build() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var terrain := get_node_or_null(terrain_path) as RouteTerrain
	if terrain == null or terrain.heights.is_empty():
		return
	var random := RandomNumberGenerator.new()
	random.seed = seed_
	var size := Vector2((terrain.grid_width - 1) * terrain.cell_size,
			(terrain.grid_depth - 1) * terrain.cell_size)

	# Trees: a trunk and a round crown (two balls), lollipop style.
	var tree_spots: Array[Transform3D] = []
	var crown_colors: Array[Color] = []
	var tries := 0
	while tree_spots.size() < trees and tries < trees * 20:
		tries += 1
		var spot := _random_spot(terrain, random, size, road_clearance + 6.0)
		if spot.y > 25.0:
			continue # Not up on the mountains.
		# Trees grow in groves: more likely where this noise is high.
		var grove := sin(spot.x * 0.021) * cos(spot.z * 0.017) + sin(spot.x * 0.05 + spot.z * 0.04) * 0.5
		if random.randf() > clampf(0.25 + grove, 0.03, 1.0):
			continue
		var scale_ := random.randf_range(0.8, 1.5)
		tree_spots.append(Transform3D(Basis(Vector3.UP, random.randf() * TAU).scaled(Vector3.ONE * scale_),
				spot))
		crown_colors.append(CROWN_COLORS[random.randi() % CROWN_COLORS.size()])
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.22
	trunk_mesh.bottom_radius = 0.32
	trunk_mesh.height = 3.0
	trunk_mesh.radial_segments = 8
	var trunks: Array[Transform3D] = []
	var crowns: Array[Transform3D] = []
	var crown_tops: Array[Transform3D] = []
	for t in tree_spots:
		trunks.append(t * Transform3D(Basis(), Vector3(0, 1.5, 0)))
		crowns.append(t * Transform3D(Basis().scaled(Vector3(1, 0.9, 1)), Vector3(0, 3.6, 0)))
		crown_tops.append(t * Transform3D(Basis().scaled(Vector3.ONE * 0.65), Vector3(0.3, 4.9, 0.2)))
	_add_multimesh(trunk_mesh, trunks, [], _material(Color(0.45, 0.3, 0.2)))
	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 1.8
	crown_mesh.height = 3.6
	crown_mesh.radial_segments = 12
	crown_mesh.rings = 6
	_add_multimesh(crown_mesh, crowns, crown_colors, _material(Color.WHITE, true))
	_add_multimesh(crown_mesh, crown_tops, crown_colors, _material(Color.WHITE, true))
	if not Engine.is_editor_hint():
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		add_child(body)
		for t in tree_spots:
			var shape := CylinderShape3D.new()
			shape.radius = 0.35 * t.basis.get_scale().x
			shape.height = 4.0 * t.basis.get_scale().x
			var collision := CollisionShape3D.new()
			collision.shape = shape
			collision.position = t.origin + Vector3.UP * shape.height * 0.5
			body.add_child(collision)

	# Bushes: squashed balls, no collision (you drive through them).
	var bush_spots: Array[Transform3D] = []
	var bush_colors: Array[Color] = []
	for i in bushes:
		var spot := _random_spot(terrain, random, size, road_clearance - 3.0)
		if spot.y > 25.0:
			continue
		var s := random.randf_range(0.5, 1.1)
		bush_spots.append(Transform3D(Basis().scaled(Vector3(s * 1.3, s * 0.8, s * 1.3)),
				spot + Vector3.UP * 0.2 * s))
		bush_colors.append(CROWN_COLORS[random.randi() % CROWN_COLORS.size()].lightened(0.1))
	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.8
	bush_mesh.height = 1.6
	bush_mesh.radial_segments = 10
	bush_mesh.rings = 5
	_add_multimesh(bush_mesh, bush_spots, bush_colors, _material(Color.WHITE, true))

	# Flowers: little coloured dots in patches.
	var flower_spots: Array[Transform3D] = []
	var flower_colors: Array[Color] = []
	var patch_center := Vector3.ZERO
	var patch_color := Color.WHITE
	for i in flowers:
		if i % 40 == 0:
			patch_center = _random_spot(terrain, random, size, road_clearance - 4.0)
			patch_color = FLOWER_COLORS[random.randi() % FLOWER_COLORS.size()]
		var x := patch_center.x + random.randfn(0.0, 3.5)
		var z := patch_center.z + random.randfn(0.0, 3.5)
		if terrain.road_distance_at_local(x, z) < 9.5 or _in_garage(terrain, x, z):
			continue
		var y := terrain.height_at_local(x, z)
		if y < -1.0 or y > 25.0:
			continue
		flower_spots.append(Transform3D(Basis().scaled(Vector3.ONE * random.randf_range(0.7, 1.3)),
				Vector3(x, y + 0.12, z)))
		flower_colors.append(patch_color)
	var flower_mesh := SphereMesh.new()
	flower_mesh.radius = 0.12
	flower_mesh.height = 0.16
	flower_mesh.radial_segments = 6
	flower_mesh.rings = 2
	_add_multimesh(flower_mesh, flower_spots, flower_colors, _material(Color.WHITE, true), true)


## A random point on the terrain (our space = the terrain's), off the road and
## out of canyons.
func _random_spot(terrain: RouteTerrain, random: RandomNumberGenerator, size: Vector2,
		clearance: float) -> Vector3:
	for i in 30:
		var x := terrain.grid_origin.x + random.randf() * size.x
		var z := terrain.grid_origin.y + random.randf() * size.y
		if terrain.road_distance_at_local(x, z) < clearance or _in_garage(terrain, x, z):
			continue
		var y := terrain.height_at_local(x, z)
		if y < -1.0:
			continue # In a canyon (or its walls).
		# Not on cliffs: compare with the ground a bit around.
		var slope := absf(terrain.height_at_local(x + 2.0, z) - y) + absf(terrain.height_at_local(x, z + 2.0) - y)
		if slope > 2.0:
			continue
		return Vector3(x, y, z)
	return Vector3(terrain.grid_origin.x, -100.0, terrain.grid_origin.y) # Hidden away.


func _in_garage(terrain: RouteTerrain, x: float, z: float) -> bool:
	return terrain.garage_area.grow(6.0).has_point(Vector2(x, z))


func _add_multimesh(mesh: Mesh, transforms: Array[Transform3D], colors: Array[Color],
		material: Material, small := false) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = not colors.is_empty()
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
		if multimesh.use_colors:
			multimesh.set_instance_color(i, colors[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	instance.material_override = material
	if small:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


static func _material(color: Color, use_instance_color := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	material.vertex_color_use_as_albedo = use_instance_color
	material.vertex_color_is_srgb = use_instance_color
	return material
