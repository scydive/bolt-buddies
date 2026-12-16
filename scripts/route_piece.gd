@tool
class_name RoutePiece
extends Node3D
## Something placed along the level's route: an obstacle, a checkpoint, a crate,
## a piece of loot. Instead of a position you give it a distance along the
## route (and how far to the side), so when the route changes everything on it
## moves along. In the editor, change "distance" and it moves.
##
## It finds the route (a Path3D named "Route") and the ground (a RouteTerrain
## named "Terrain") on the level, and puts itself there when it enters the tree
## (before its children are ready, so things like loot remember where they
## really are). Its forward (-Z) is along the route, +X is to the right.
##
## What it is (kind):
##   MARKER  Nothing of its own: it just holds its children in place (a gate,
##           a crate, loot, the start line...).
##   GAP     A canyon across the route, `length` long, with a wedge ramp just
##           before it. The ramp starts flush with the road, so wheels roll
##           onto it instead of hitting a lip.
##   LOGS    `count` logs across the road over `length` metres.
##   ROCKS   A rock garden: `count` boulders on the road over `length` metres.
##   BRIDGE  A gorge with a river, `length` long, and a narrow plank bridge.
##   SAND    Soft sand over the road for `length` metres: it drags at the
##           wheels (see Vehicle), so you crawl through, or boost.
##   BUMPS   Washboard: `count` low humps across the road over `length` metres.
##   LEDGE   The road runs along a cliff edge for `length` metres: the ground
##           past the road's edge drops away on one side (`ledge_side`).
##   MESA    A rock tower `mesa_height` tall beside the road, for loot to sit on.

## New kinds go at the end: the numbers are saved in the level scenes.
enum Kind { MARKER, GAP, LOGS, ROCKS, BRIDGE, SAND, BUMPS, LEDGE, MESA }

@export var kind := Kind.MARKER:
	set(value):
		kind = value
		_refresh()
## How far along the route it is (m). For GAP and BRIDGE: where the drop starts.
@export var distance := 0.0:
	set(value):
		distance = value
		_refresh()
## How far to the right of the road's middle (m; negative is left).
@export var side := 0.0:
	set(value):
		side = value
		_refresh()
## Turned this much (degrees) from facing along the route.
@export var yaw := 0.0:
	set(value):
		yaw = value
		_refresh()
## Sit on the ground there (for things off the road, where the ground isn't the
## road's height). Otherwise it's at the road's height plus `height`.
@export var snap_to_ground := false:
	set(value):
		snap_to_ground = value
		_refresh()
@export var height := 0.0:
	set(value):
		height = value
		_refresh()
## GAP / BRIDGE: how long the drop is. LOGS / ROCKS: how long the stretch is.
@export var length := 20.0:
	set(value):
		length = value
		_refresh()
## LOGS / ROCKS: how many.
@export var count := 5:
	set(value):
		count = value
		_refresh()
## GAP / BRIDGE: how wide across the route the canyon is (m).
@export var canyon_width := 140.0
## GAP: the ramp's height at the edge (m). It slopes at RAMP_ANGLE.
@export var ramp_height := 2.2:
	set(value):
		ramp_height = value
		_refresh()
## BRIDGE: how wide the bridge is (m).
@export var bridge_width := 8.0:
	set(value):
		bridge_width = value
		_refresh()
## LEDGE: which side drops away (1 right, -1 left).
@export var ledge_side := 1:
	set(value):
		ledge_side = value
		_refresh()
## MESA: how wide and tall the rock tower is (m).
@export var mesa_radius := 4.0:
	set(value):
		mesa_radius = value
		_refresh()
@export var mesa_height := 6.0:
	set(value):
		mesa_height = value
		_refresh()
## ROCKS: different numbers put the rocks in different places.
@export var rock_seed := 1:
	set(value):
		rock_seed = value
		_refresh()

const RAMP_ANGLE := 15.0
const RAMP_WIDTH := 14.0
## Canyons go down to this height (in the level), with water at WATER_HEIGHT.
## It must be below where a fallen vehicle, player or loot gets put back
## (-20 to -25), or they'd sit on the bottom.
const CANYON_FLOOR := -40.0
const WATER_HEIGHT := -14.0
const ROAD_WIDTH := 16.0
## SAND: how much it holds vehicles back: a pull against their sideways-flat
## velocity of this times their mass (N per m/s per kg). With the engine alone
## you crawl through at a walking pace; a booster still gets you going.
const SAND_DRAG := 1.6
## How far past the road's middle the sand reaches (m).
const SAND_HALF_WIDTH := 10.0
## BUMPS: each hump is a buried log this round (m), sticking up this much.
const BUMP_RADIUS := 3.0
const BUMP_HEIGHT := 0.3
## LEDGE: the drop starts this far past the road's edge (m).
const LEDGE_MARGIN := 1.0
## LEDGE: over how many metres along the road the drop deepens at each end.
const LEDGE_END_SLOPE := 25.0
const BUILT := "_Built"


func _enter_tree() -> void:
	place()


func _ready() -> void:
	_build()
	if kind == Kind.SAND:
		add_to_group("soft_ground")


## Put it where it belongs on the route.
func place() -> void:
	var level := _level()
	if level == null:
		return
	var route := level.get_node_or_null("Route") as Path3D
	if route == null or route.curve == null or route.curve.point_count < 2:
		return
	var frame := route_frame(route, distance)
	var spot := frame * Vector3(side, height, 0)
	if snap_to_ground:
		var terrain := level.get_node_or_null("Terrain") as RouteTerrain
		if terrain:
			spot.y = terrain.height_at(spot) + height
	global_transform = Transform3D(frame.basis.rotated(Vector3.UP, deg_to_rad(yaw)), spot)


## Where on the route a distance is, as a transform: origin on the road's
## middle, -Z along the route, +X to the right, Y up (always straight up).
static func route_frame(route: Path3D, at: float) -> Transform3D:
	var curve := route.curve
	curve.bake_interval = 2.0 # The same as RouteTerrain, so they agree.
	var length_ := curve.get_baked_length()
	var here := curve.sample_baked(clampf(at, 0.0, length_))
	var ahead := curve.sample_baked(clampf(at + 2.0, 0.0, length_))
	var behind := curve.sample_baked(clampf(at - 2.0, 0.0, length_))
	var forward := Vector3(ahead.x - behind.x, 0.0, ahead.z - behind.z).normalized()
	if forward.is_zero_approx():
		forward = Vector3.FORWARD
	var right := forward.cross(Vector3.UP)
	var basis := Basis(right, Vector3.UP, -forward)
	return route.global_transform * Transform3D(basis, here)


# --- The ground (RouteTerrain asks) -----------------------------------------------

## Does this piece dig into the ground?
func carves() -> bool:
	return kind == Kind.GAP or kind == Kind.BRIDGE or kind == Kind.LEDGE


## The ground's height at a point `along` the route and `lateral` to the side,
## given what it would be without us (`h`) and the road's height there.
func carve(along: float, lateral: float, h: float, road: float) -> float:
	var wall := 1.5 # How far the walls lean (m), so they aren't sheer.
	var into := minf(along - distance, distance + length - along) # >0 inside.
	var across := canyon_width * 0.5 - absf(lateral)
	if kind == Kind.LEDGE:
		# Only past the road's edge on one side, out to canyon_width. The ends
		# slope down gently along the road instead of being a sheer wall.
		var out := lateral * signf(ledge_side) - (ROAD_WIDTH * 0.5 + LEDGE_MARGIN)
		across = minf(out, canyon_width - out)
		into = into * wall / LEDGE_END_SLOPE
	var depth := clampf(minf(into, across) / wall, 0.0, 1.0)
	if depth <= 0.0:
		return h
	# A bit rough at the bottom, so it looks like rock.
	var floor_ := CANYON_FLOOR + sin(along * 0.7 + lateral * 0.3) * 0.8
	return lerpf(h, minf(h, floor_), depth)


# --- What's in it -------------------------------------------------------------------

func _build() -> void:
	var old := get_node_or_null(BUILT)
	if old:
		remove_child(old)
		old.queue_free()
	if kind == Kind.MARKER:
		return
	var holder := Node3D.new()
	holder.name = BUILT
	add_child(holder) # No owner: it's made again each time, never saved.
	match kind:
		Kind.GAP:
			_build_ramp(holder)
			_build_water(holder)
		Kind.LOGS:
			_build_logs(holder)
		Kind.ROCKS:
			_build_rocks(holder)
		Kind.BRIDGE:
			_build_bridge(holder)
			_build_water(holder)
		Kind.SAND:
			_build_sand(holder)
		Kind.BUMPS:
			_build_bumps(holder)
		Kind.LEDGE:
			_build_ledge(holder)
		Kind.MESA:
			_build_mesa(holder)


func _refresh() -> void:
	if is_inside_tree() and Engine.is_editor_hint():
		place()
		_build()


## A wedge: flush with the road at the start, `ramp_height` up at the edge.
func _build_ramp(holder: Node3D) -> void:
	var ramp_length := ramp_height / tan(deg_to_rad(RAMP_ANGLE))
	var body := StaticBody3D.new()
	# A little into the ground at the start, so there's nothing to bump into.
	body.position = Vector3(0, -0.05, 0)
	holder.add_child(body)
	var h := ramp_height + 0.05
	var w := RAMP_WIDTH * 0.5
	var shape := ConvexPolygonShape3D.new()
	shape.points = PackedVector3Array([
		Vector3(-w, 0, 0), Vector3(w, 0, 0), Vector3(-w, h, 0), Vector3(w, h, 0),
		Vector3(-w, 0, ramp_length), Vector3(w, 0, ramp_length),
		# A skirt down the front of the edge, so it looks solid from the canyon.
		Vector3(-w, -3, 0), Vector3(w, -3, 0)])
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	var mesh := PrismMesh.new()
	mesh.left_to_right = 0.0
	mesh.size = Vector3(ramp_length, h, RAMP_WIDTH)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _material(Color(0.95, 0.55, 0.2), 0.7)
	instance.transform = Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)),
			Vector3(0, h * 0.5, ramp_length * 0.5))
	body.add_child(instance)
	# Stripes, so it reads as "jump here" from far away.
	for i in 3:
		var stripe := MeshInstance3D.new()
		var stripe_mesh := BoxMesh.new()
		stripe_mesh.size = Vector3(1.2, 0.02, ramp_length / cos(deg_to_rad(RAMP_ANGLE)))
		stripe.mesh = stripe_mesh
		stripe.material_override = _material(Color(0.98, 0.95, 0.85), 0.7)
		stripe.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(RAMP_ANGLE)),
				Vector3((i - 1) * 4.0, h * 0.5 + 0.02, ramp_length * 0.5))
		body.add_child(stripe)


func _build_water(holder: Node3D, offset := Vector3.ZERO) -> void:
	var water := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(canyon_width, length + 4.0)
	water.mesh = mesh
	var material := _material(Color(0.2, 0.45, 0.85), 0.15)
	water.material_override = material
	# At WATER_HEIGHT in the level, whatever height the road is here.
	water.position = offset + Vector3(0, WATER_HEIGHT - _level_height(), -length * 0.5)
	holder.add_child(water)


func _build_logs(holder: Node3D) -> void:
	var material := _material(Color(0.5, 0.33, 0.2), 0.9)
	var end_material := _material(Color(0.82, 0.66, 0.42), 0.9)
	for i in count:
		var along := -length * (i + 0.5) / count
		var offset := 3.0 if i % 2 == 0 else -3.0
		var body := StaticBody3D.new()
		body.position = Vector3(offset, -0.15, along)
		body.rotation = Vector3(0, 0, PI * 0.5)
		holder.add_child(body)
		var shape := CylinderShape3D.new()
		shape.radius = 0.35
		shape.height = 16.0
		var collision := CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.35
		mesh.bottom_radius = 0.35
		mesh.height = 16.0
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		body.add_child(instance)
		for end: float in [-8.0, 8.0]:
			var cap := MeshInstance3D.new()
			var cap_mesh := CylinderMesh.new()
			cap_mesh.top_radius = 0.33
			cap_mesh.bottom_radius = 0.33
			cap_mesh.height = 0.04
			cap.mesh = cap_mesh
			cap.material_override = end_material
			cap.position = Vector3(0, end, 0)
			body.add_child(cap)


## Boulders, half buried, sticking up 0.3 to 0.9 m. Big wheels help.
func _build_rocks(holder: Node3D) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = rock_seed
	var body := StaticBody3D.new()
	holder.add_child(body)
	var colors := [Color(0.55, 0.53, 0.5), Color(0.62, 0.6, 0.55), Color(0.48, 0.47, 0.46)]
	var materials: Array[StandardMaterial3D] = []
	for color: Color in colors:
		materials.append(_material(color, 0.95))
	for i in count:
		var radius := random.randf_range(0.7, 1.5)
		var up := random.randf_range(0.3, 0.9)
		var spot := Vector3(random.randf_range(-ROAD_WIDTH * 0.5, ROAD_WIDTH * 0.5), up - radius,
				-random.randf_range(0.0, length))
		var shape := SphereShape3D.new()
		shape.radius = radius
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.position = spot
		body.add_child(collision)
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = radius * 2.0
		mesh.radial_segments = 10
		mesh.rings = 6
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = materials[i % materials.size()]
		instance.position = spot
		# Squashed and turned a bit (only the looks: the collision stays round,
		# which drives more kindly).
		instance.basis = Basis(Vector3.UP, random.randf() * TAU).scaled(
				Vector3(random.randf_range(1.0, 1.25), random.randf_range(0.85, 1.0), 1.0))
		body.add_child(instance)


## Planks across the gorge, the road's height, flush at both ends.
func _build_bridge(holder: Node3D) -> void:
	var span := length + 6.0 # Rests 3 m on each bank.
	var body := StaticBody3D.new()
	body.position = Vector3(0, 0, -length * 0.5)
	holder.add_child(body)
	var shape := BoxShape3D.new()
	shape.size = Vector3(bridge_width, 0.5, span)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3(0, -0.25, 0)
	body.add_child(collision)
	var wood := _material(Color(0.62, 0.43, 0.26), 0.85)
	var dark := _material(Color(0.42, 0.28, 0.17), 0.9)
	var planks := int(span / 0.6)
	for i in planks:
		var plank := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(bridge_width, 0.18, 0.52)
		plank.mesh = mesh
		plank.material_override = wood if i % 3 else dark
		plank.position = Vector3(0, -0.09 - (i % 2) * 0.02, -span * 0.5 + (i + 0.5) * span / planks)
		body.add_child(plank)
	# Beams underneath, and posts down into the gorge.
	for x: float in [-bridge_width * 0.5 + 0.4, bridge_width * 0.5 - 0.4]:
		var beam := MeshInstance3D.new()
		var beam_mesh := BoxMesh.new()
		beam_mesh.size = Vector3(0.4, 0.5, span)
		beam.mesh = beam_mesh
		beam.material_override = dark
		beam.position = Vector3(x, -0.45, 0)
		body.add_child(beam)
		var post_height := _level_height() - CANYON_FLOOR
		for z: float in [-length * 0.25, length * 0.25]:
			var post := MeshInstance3D.new()
			var post_mesh := BoxMesh.new()
			post_mesh.size = Vector3(0.45, post_height, 0.45)
			post.mesh = post_mesh
			post.material_override = dark
			post.position = Vector3(x, -post_height * 0.5, z)
			body.add_child(post)
	# Little warning flags at the start of the bridge.
	for x: float in [-bridge_width * 0.5 - 0.6, bridge_width * 0.5 + 0.6]:
		var flag := MeshInstance3D.new()
		var flag_mesh := CylinderMesh.new()
		flag_mesh.top_radius = 0.08
		flag_mesh.bottom_radius = 0.08
		flag_mesh.height = 1.6
		flag.mesh = flag_mesh
		flag.material_override = _material(Color(0.95, 0.85, 0.2), 0.6)
		flag.position = Vector3(x, 0.8, (span - length) * 0.5 + 1.0)
		holder.add_child(flag)


# --- Soft sand --------------------------------------------------------------------

## How deep in this sand a world position is: 1 well inside, 0 outside (it
## fades out over the last few metres, so it doesn't grab all at once).
func sand_at(world_position: Vector3) -> float:
	var route := _route()
	if route == null:
		return 0.0
	var local := route.global_transform.affine_inverse() * world_position
	var along := route.curve.get_closest_offset(local)
	var into := minf(along - distance, distance + length - along)
	if into <= 0.0:
		return 0.0
	var middle := route.curve.sample_baked(along)
	var off := Vector2(local.x - middle.x, local.z - middle.z).length()
	if off > SAND_HALF_WIDTH or absf(local.y - middle.y) > 3.0:
		return 0.0
	return clampf(into / 4.0, 0.0, 1.0) * clampf((SAND_HALF_WIDTH - off) / 2.0, 0.0, 1.0)


## A sand-coloured skin over the road that follows it (and the ground under it),
## with ripples. Only looks: the road under it is still what you drive on.
func _build_sand(holder: Node3D) -> void:
	var level := _level()
	var route := _route()
	if level == null or route == null:
		return
	var terrain := level.get_node_or_null("Terrain") as RouteTerrain
	var to_us := global_transform.affine_inverse()
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var across := 9
	var rows := int(length / 1.5) + 1
	var sand := Color(0.93, 0.8, 0.56)
	var ripple := Color(0.82, 0.66, 0.44)
	for row in rows:
		var at := distance + length * row / float(rows - 1)
		var frame := route_frame(route, at)
		for col in across:
			var lateral := lerpf(-SAND_HALF_WIDTH, SAND_HALF_WIDTH, col / float(across - 1))
			var spot := frame * Vector3(lateral, 0, 0)
			if terrain:
				spot.y = terrain.height_at(spot)
			spot.y += 0.04
			vertices.append(to_us * spot)
			# Ripples across the road, and a soft edge where it meets the dirt.
			var wave := 0.5 + 0.5 * sin(at * 1.3 + lateral * 0.25)
			var color := sand.lerp(ripple, wave * 0.6)
			var edge := minf(absf(lateral) - SAND_HALF_WIDTH, 0.0)
			color.a = clampf(-edge / 2.5, 0.0, 1.0) * clampf(minf(at - distance, distance + length - at) / 3.0, 0.0, 1.0)
			colors.append(color)
	for row in rows - 1:
		for col in across - 1:
			var a := row * across + col
			indices.append_array([a, a + across, a + 1, a + 1, a + across, a + across + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	material.roughness = 1.0
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(instance)


# --- Washboard, ledges and mesas ----------------------------------------------------

## Humps across the road, each at the road's height where it is (so they follow
## hills), round enough that wheels roll over them.
func _build_bumps(holder: Node3D) -> void:
	var route := _route()
	if route == null:
		return
	var to_us := global_transform.affine_inverse()
	var material := _material(Color(0.6, 0.45, 0.3), 0.95)
	var body := StaticBody3D.new()
	holder.add_child(body)
	for i in count:
		var at := distance + length * (i + 0.5) / count
		var frame := to_us * route_frame(route, at)
		var shape := CylinderShape3D.new()
		shape.radius = BUMP_RADIUS
		shape.height = ROAD_WIDTH + 4.0
		var collision := CollisionShape3D.new()
		collision.shape = shape
		var lying := Basis(Vector3(0, 0, 1), PI * 0.5)
		collision.transform = frame * Transform3D(lying, Vector3(0, BUMP_HEIGHT - BUMP_RADIUS, 0))
		body.add_child(collision)
		var mesh := CylinderMesh.new()
		mesh.top_radius = BUMP_RADIUS
		mesh.bottom_radius = BUMP_RADIUS
		mesh.height = ROAD_WIDTH + 4.0
		mesh.radial_segments = 48
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		instance.transform = collision.transform
		body.add_child(instance)


## Little striped posts along the cliff edge (just looks: they don't stop you).
func _build_ledge(holder: Node3D) -> void:
	var route := _route()
	if route == null:
		return
	var to_us := global_transform.affine_inverse()
	var yellow := _material(Color(0.95, 0.8, 0.2), 0.6)
	var dark := _material(Color(0.15, 0.15, 0.17), 0.6)
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.18, 0.5, 0.18)
	var steps := int(length / 8.0)
	for i in steps + 1:
		var frame := to_us * route_frame(route, distance + 2.0 + (length - 4.0) * i / maxf(steps, 1))
		var x := signf(ledge_side) * (ROAD_WIDTH * 0.5 + 0.4)
		for part in 2:
			var post := MeshInstance3D.new()
			post.mesh = post_mesh
			post.material_override = yellow if part == 0 else dark
			post.transform = frame * Transform3D(Basis(), Vector3(x, 0.25 + part * 0.5, 0))
			holder.add_child(post)
	_build_water(holder, Vector3(signf(ledge_side) * canyon_width * 0.5, 0, 0))


## A tower of layered red rock, sunk into the ground a bit, flat on top.
func _build_mesa(holder: Node3D) -> void:
	var body := StaticBody3D.new()
	holder.add_child(body)
	var sunk := 2.0
	var shape := CylinderShape3D.new()
	shape.radius = mesa_radius
	shape.height = mesa_height + sunk
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3(0, (mesa_height - sunk) * 0.5, 0)
	body.add_child(collision)
	var bands := [Color(0.72, 0.42, 0.3), Color(0.8, 0.55, 0.38), Color(0.66, 0.38, 0.28), Color(0.85, 0.62, 0.45)]
	var layers := 4
	var layer_height := (mesa_height + sunk) / layers
	for i in layers:
		var mesh := CylinderMesh.new()
		var r := mesa_radius * (1.04 - 0.03 * i)
		mesh.top_radius = r * 0.97
		mesh.bottom_radius = r
		mesh.height = layer_height
		mesh.radial_segments = 14
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = _material(bands[i % bands.size()], 0.95)
		instance.position = Vector3(0, -sunk + layer_height * (i + 0.5), 0)
		body.add_child(instance)


func _route() -> Path3D:
	var level := _level()
	var route := level.get_node_or_null("Route") as Path3D if level else null
	if route == null or route.curve == null or route.curve.point_count < 2:
		return null
	return route


## Our height in the level (the level's own space).
func _level_height() -> float:
	var level := _level()
	if level == null:
		return position.y
	return (level.global_transform.affine_inverse() * global_position).y


func _level() -> Node3D:
	var node := get_parent()
	while node:
		if node.has_node("Route"):
			return node as Node3D
		node = node.get_parent()
	return null


static func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material
