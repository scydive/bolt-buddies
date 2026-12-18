@tool
class_name RouteTerrain
extends Node3D
## Rolling meadow terrain built around a route (a Path3D curve).
##
## The road follows the curve, at the curve's height. Beside the road the
## ground rises gently (the road sits in a shallow valley, which keeps you on
## it), with hills on top, and big mountains along the edges of the map.
## Pieces on the route (RoutePiece) can carve the ground: a canyon, a river.
##
## It's made when the level is loaded (and in the editor: tick "rebuild" after
## moving the curve), from the curve and the settings below only, so every
## machine makes exactly the same terrain and nothing needs to be sent.
##
## How: the ground is a grid of heights (cell_size apart). For each grid point
## we find the nearest point of the route: how far it is (d), how far along the
## route (s), which side (lateral) and the road's height there. The height then
## comes from those (see _height()). One mesh per chunk of the grid (so chunks
## off screen aren't drawn), and one HeightMapShape3D for collisions.

## The route (Path3D) this terrain is built around.
@export var route_path := NodePath("../Route")
## Grid spacing (m). Smaller is smoother but slower to build.
@export var cell_size := 2.0
## How much ground there is around the route (m).
@export var margin := 110.0
## Where the garage yard's floor is (our local x, z; it's at height 0). The
## ground goes around it, flat close by and just under it inside, so the yard
## sits in the meadow. main.gd sets it from HubYard.AREA when it loads a level.
@export var garage_area := Rect2(-28, 54, 56, 38)
## How much land there is around the garage, mountains included (m).
const GARAGE_ROOM := 160.0

## The road: its width, and how wide the blend into the grass is (m).
@export var road_width := 16.0
@export var shoulder := 10.0
## How much the ground rises per metre away from the road.
@export var valley_slope := 0.12
## Hills on top of that: how high (m), and how big (smaller = bigger hills).
@export var hill_height := 8.0
@export var hill_frequency := 0.006
## Mountains along the edges of the map: height (m), and how far in they reach.
@export var edge_height := 40.0
@export var edge_width := 70.0
## Different numbers make different hills.
@export var noise_seed := 7
## Step the hills into flat terraces this tall (m) with steep rock faces between,
## like desert mesas. 0: smooth rolling hills.
@export var terrace_step := 0.0
## The ground's colours: grass (two shades, in patches), the road, and rock
## (steep slopes, mountains, canyon walls).
@export_group("Colours")
@export var grass := Color(0.38, 0.62, 0.27)
@export var grass_dry := Color(0.58, 0.66, 0.3)
@export var dirt := Color(0.62, 0.48, 0.32)
@export var rock := Color(0.5, 0.48, 0.45)
@export_group("")
## Tick to build it again (in the editor, after moving the route).
@export var rebuild := false:
	set(value):
		if value and is_inside_tree():
			build()

const CHUNK_CELLS := 48
const COLLISION_LAYER := 1

## The grid: origin (local x, z of point 0, 0), size in points, heights.
var grid_origin := Vector2.ZERO
var grid_width := 0
var grid_depth := 0
var heights := PackedFloat32Array()
## How close each grid point is to the road (0 = on it, 1 = off it), for colours.
var _road_blend := PackedFloat32Array()
## How far each grid point is from the road's middle (m).
var road_distance := PackedFloat32Array()

var _points: PackedVector3Array # The route, every ~2 m, in our space.
var _lengths: PackedFloat32Array # Distance along the route of each point.
var _carvers: Array[RoutePiece] = []
var _noise := FastNoiseLite.new()
var _built := false


func _enter_tree() -> void:
	# Before anything else in the level: pieces snap to the ground we make.
	if not _built:
		build()


## Height of the ground at a point (our local x, z), or 0 off the map.
func height_at_local(x: float, z: float) -> float:
	if heights.is_empty():
		return 0.0
	var gx := (x - grid_origin.x) / cell_size
	var gz := (z - grid_origin.y) / cell_size
	var x0 := clampi(floori(gx), 0, grid_width - 2)
	var z0 := clampi(floori(gz), 0, grid_depth - 2)
	var fx := clampf(gx - x0, 0.0, 1.0)
	var fz := clampf(gz - z0, 0.0, 1.0)
	var i := z0 * grid_width + x0
	var top := lerpf(heights[i], heights[i + 1], fx)
	var bottom := lerpf(heights[i + grid_width], heights[i + grid_width + 1], fx)
	return lerpf(top, bottom, fz)


## How far a point (our local x, z) is from the road's middle (m).
func road_distance_at_local(x: float, z: float) -> float:
	if road_distance.is_empty():
		return INF
	var gx := clampi(roundi((x - grid_origin.x) / cell_size), 0, grid_width - 1)
	var gz := clampi(roundi((z - grid_origin.y) / cell_size), 0, grid_depth - 1)
	return road_distance[gz * grid_width + gx]


## Height of the ground under a world position.
func height_at(world_position: Vector3) -> float:
	var local := global_transform.affine_inverse() * world_position
	return (global_transform * Vector3(local.x, height_at_local(local.x, local.z), local.z)).y


func build() -> void:
	var started := Time.get_ticks_msec()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var route := get_node_or_null(route_path) as Path3D
	if route == null or route.curve == null or route.curve.point_count < 2:
		push_warning("RouteTerrain: no route at %s" % route_path)
		return
	_built = true
	_noise.seed = noise_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = hill_frequency
	_noise.fractal_octaves = 3
	_read_route(route)
	_find_carvers(owner if owner else get_parent())
	_make_heights()
	_make_meshes()
	_make_collision()
	if not Engine.is_editor_hint():
		print("[terrain] %dx%d points in %d ms" % [grid_width, grid_depth, Time.get_ticks_msec() - started])


# --- The route ------------------------------------------------------------------

func _read_route(route: Path3D) -> void:
	var curve := route.curve
	curve.bake_interval = 2.0
	var to_us := global_transform.affine_inverse() * route.global_transform \
			if is_inside_tree() and route.is_inside_tree() else route.transform
	_points = PackedVector3Array()
	_lengths = PackedFloat32Array()
	var length := curve.get_baked_length()
	var s := 0.0
	while true:
		_points.append(to_us * curve.sample_baked(minf(s, length)))
		_lengths.append(minf(s, length))
		if s >= length:
			break
		s += 2.0
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for p in _points:
		low = Vector2(minf(low.x, p.x), minf(low.y, p.z))
		high = Vector2(maxf(high.x, p.x), maxf(high.y, p.z))
	low -= Vector2.ONE * margin
	high += Vector2.ONE * margin
	# Around the garage too, with room for mountains behind it.
	low = Vector2(minf(low.x, garage_area.position.x - GARAGE_ROOM), minf(low.y, garage_area.position.y - GARAGE_ROOM))
	high = Vector2(maxf(high.x, garage_area.end.x + GARAGE_ROOM), maxf(high.y, garage_area.end.y + GARAGE_ROOM))
	grid_origin = low
	grid_width = int(ceil((high.x - low.x) / cell_size)) + 1
	grid_depth = int(ceil((high.y - low.y) / cell_size)) + 1


func _find_carvers(node: Node) -> void:
	_carvers.clear()
	_collect_carvers(node)


func _collect_carvers(node: Node) -> void:
	for child in node.get_children():
		if child is RoutePiece and child.carves():
			_carvers.append(child)
		_collect_carvers(child)


## The nearest point of the route to (x, z), starting the search at segment
## `hint`: [segment, distance, along, lateral, road height].
func _nearest(x: float, z: float, hint: int) -> Array:
	var q := Vector2(x, z)
	var best := hint
	var best_d := _segment_distance(q, hint)
	# Walk along the route while it gets closer (it nearly always does, from a
	# good hint: the last grid point's answer, or a coarse search).
	for step: int in [1, -1]:
		var i := hint + step
		while i >= 0 and i < _points.size() - 1:
			var d := _segment_distance(q, i)
			if d >= best_d:
				break
			best_d = d
			best = i
			i += step
	var a := Vector2(_points[best].x, _points[best].z)
	var b := Vector2(_points[best + 1].x, _points[best + 1].z)
	var ab := b - a
	var t := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	var along := lerpf(_lengths[best], _lengths[best + 1], t)
	var side := signf(ab.x * (q.y - a.y) - ab.y * (q.x - a.x)) # + is to the right.
	var road := lerpf(_points[best].y, _points[best + 1].y, t)
	return [best, best_d, along, side * best_d, road]


func _segment_distance(q: Vector2, i: int) -> float:
	var a := Vector2(_points[i].x, _points[i].z)
	var b := Vector2(_points[i + 1].x, _points[i + 1].z)
	var ab := b - a
	var t := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return q.distance_to(a + ab * t)


## Brute force, for the first point of each row: which segment is nearest?
func _coarse_nearest(x: float, z: float) -> int:
	var q := Vector2(x, z)
	var best := 0
	var best_d := INF
	for i in range(0, _points.size() - 1, 4):
		var d := q.distance_squared_to(Vector2(_points[i].x, _points[i].z))
		if d < best_d:
			best_d = d
			best = i
	return mini(best, _points.size() - 2)


# --- Heights ----------------------------------------------------------------------

func _make_heights() -> void:
	heights.resize(grid_width * grid_depth)
	_road_blend.resize(grid_width * grid_depth)
	road_distance.resize(grid_width * grid_depth)
	var half := road_width * 0.5
	for gz in grid_depth:
		var z := grid_origin.y + gz * cell_size
		var hint := _coarse_nearest(grid_origin.x, z)
		for gx in grid_width:
			var x := grid_origin.x + gx * cell_size
			if gx % 16 == 0:
				hint = _coarse_nearest(x, z) # Don't drift onto the wrong part of the route.
			var near := _nearest(x, z, hint)
			hint = near[0]
			var i := gz * grid_width + gx
			heights[i] = _height(x, z, near)
			_road_blend[i] = smoothstep(half - 1.0, half + 2.0, near[1])
			road_distance[i] = near[1]


func _height(x: float, z: float, near: Array) -> float:
	var d: float = near[1]
	var road: float = near[4]
	var half := road_width * 0.5
	var off_road := smoothstep(half, half + shoulder, d)
	var rise := maxf(d - half, 0.0) * valley_slope
	var hills := (_noise.get_noise_2d(x, z) * 0.5 + 0.5) * hill_height \
			* smoothstep(half, half + 50.0, d)
	var up := rise + hills
	if terrace_step > 0.0:
		var steps := up / terrace_step
		var whole := floorf(steps)
		up = (whole + smoothstep(0.72, 1.0, steps - whole)) * terrace_step
	var h := road + up * off_road
	# Flat around the garage, and just under its floor inside it.
	var garage := Vector2(maxf(maxf(garage_area.position.x - x, x - garage_area.end.x), 0.0),
			maxf(maxf(garage_area.position.y - z, z - garage_area.end.y), 0.0)).length()
	# Just under the floor near its edges, so there's no step at the gate (and
	# no slab edge showing); further in, a bit lower, so the two don't flicker.
	var inside := minf(minf(x - garage_area.position.x, garage_area.end.x - x),
			minf(z - garage_area.position.y, garage_area.end.y - z))
	if garage > 0.0:
		h = lerpf(-0.02, h, smoothstep(0.0, 50.0, garage))
	else:
		h = -0.1 if inside > cell_size * 1.5 else -0.02
	# Mountains along the edges of the map.
	var end := grid_origin + Vector2(grid_width - 1, grid_depth - 1) * cell_size
	var edge := minf(minf(x - grid_origin.x, end.x - x), minf(z - grid_origin.y, end.y - z))
	var wall := 1.0 - smoothstep(0.0, edge_width, edge)
	h += edge_height * wall * wall
	for piece in _carvers:
		h = piece.carve(near[2], near[3], h, road)
	return h


# --- Looks --------------------------------------------------------------------------

func _make_meshes() -> void:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/terrain.gdshader")
	for cz in range(0, grid_depth - 1, CHUNK_CELLS):
		for cx in range(0, grid_width - 1, CHUNK_CELLS):
			var mesh := _chunk_mesh(cx, cz, mini(cx + CHUNK_CELLS, grid_width - 1),
					mini(cz + CHUNK_CELLS, grid_depth - 1))
			var instance := MeshInstance3D.new()
			instance.mesh = mesh
			instance.material_override = material
			add_child(instance)


func _chunk_mesh(x0: int, z0: int, x1: int, z1: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var w := x1 - x0 + 1
	for gz in range(z0, z1 + 1):
		for gx in range(x0, x1 + 1):
			var i := gz * grid_width + gx
			var x := grid_origin.x + gx * cell_size
			var z := grid_origin.y + gz * cell_size
			vertices.append(Vector3(x, heights[i], z))
			var normal := _normal(gx, gz)
			normals.append(normal)
			colors.append(_color(x, z, normal, _road_blend[i], heights[i]))
	for gz in range(z1 - z0):
		for gx in range(x1 - x0):
			var a := gz * w + gx
			indices.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _normal(gx: int, gz: int) -> Vector3:
	var left := heights[gz * grid_width + maxi(gx - 1, 0)]
	var right := heights[gz * grid_width + mini(gx + 1, grid_width - 1)]
	var back := heights[maxi(gz - 1, 0) * grid_width + gx]
	var front := heights[mini(gz + 1, grid_depth - 1) * grid_width + gx]
	return Vector3(left - right, 2.0 * cell_size, back - front).normalized()


func _color(x: float, z: float, normal: Vector3, off_road: float, h: float) -> Color:
	var patches := _noise.get_noise_2d(x * 4.0 + 100.0, z * 4.0) * 0.5 + 0.5
	var ground := grass.lerp(grass_dry, smoothstep(0.35, 0.8, patches))
	var color := dirt.lerp(ground, off_road)
	# Steep slopes and high mountains are rock; canyon walls too.
	var steep := 1.0 - smoothstep(0.65, 0.85, normal.y)
	color = color.lerp(rock, maxf(steep, smoothstep(-2.0, -8.0, h)))
	return color


func _make_collision() -> void:
	if Engine.is_editor_hint():
		return # Only needed in the game.
	var body := StaticBody3D.new()
	body.collision_layer = COLLISION_LAYER
	body.collision_mask = 0
	var shape := HeightMapShape3D.new()
	shape.map_width = grid_width
	shape.map_depth = grid_depth
	shape.map_data = heights
	var node := CollisionShape3D.new()
	node.shape = shape
	# A height map is centred on its origin, one unit per point: scale it up.
	node.scale = Vector3(cell_size, 1.0, cell_size)
	node.position = Vector3(grid_origin.x + (grid_width - 1) * cell_size * 0.5, 0.0,
			grid_origin.y + (grid_depth - 1) * cell_size * 0.5)
	body.add_child(node)
	add_child(body)
