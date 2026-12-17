class_name Parts
## The catalog of buildable vehicle parts.
##
## A part can go anywhere on a vehicle, turned any way: its placement is a
## Transform3D in the vehicle's own space (see Vehicle.parts). The old 1 m
## building grid still exists for snapping (and for building out in the field):
## cell (0, 0, 0) sits on top of the middle of the bed, and the bed fills the
## cells at y = -1. Parts are about one cell big; SOLIDS and MOUNTS describe
## their shape as boxes, for checking where a part fits (Vehicle.can_place_part).
##
## Chunks: blocks and ramps are made of chunks, the cell split 2x2x2 (0.5 m
## each). Crashes knock chunks off, so parts get dented instead of always
## falling off whole. A part's `chunks` is a bitmask of the chunks it still has.
## Chunk i sits in the octant x = i & 1, y = (i >> 1) & 1, z = (i >> 2) & 1
## (0 = the minus side), in the part's own space before rotation. Wheels and
## boosters have nothing to chip off; their bits are just hit points.
##
## Blocks lined up with the grid aren't drawn one by one: the vehicle draws all
## their chunks as one mesh (build_block_mesh), rounded on the outside only, so
## touching blocks blend into one smooth surface. A block turned or moved off
## the grid draws itself.
##
## Every part is built from simple shapes in code here, so there are no assets
## to manage yet.

## New types go at the end: the numbers are saved and sent over the network.
enum Type { BLOCK, WHEEL, RAMP, BOOSTER, PANEL, BIG_WHEEL, TURBO, WINCH, HITCH, SEAT,
		SLAB, SMALL_BLOCK, WEDGE, CORNER, CURVE, BEAM }

const CELL_SIZE := 1.0
## Where the centre of cell (0, 0, 0) is, in the vehicle's space (on the bed).
const GRID_ORIGIN := Vector3(0.0, 0.7, 0.0)

const NAMES := {
	Type.BLOCK: "Block",
	Type.WHEEL: "Wheel",
	Type.RAMP: "Ramp",
	Type.BOOSTER: "Booster",
	Type.PANEL: "Panel",
	Type.BIG_WHEEL: "Big Wheel",
	Type.TURBO: "Turbo Booster",
	Type.WINCH: "Winch",
	Type.HITCH: "Tow Hitch",
	Type.SEAT: "Seat",
	Type.SLAB: "Slab",
	Type.SMALL_BLOCK: "Small Block",
	Type.WEDGE: "Wedge",
	Type.CORNER: "Corner",
	Type.CURVE: "Curve",
	Type.BEAM: "Beam",
}
## What unlocking a part costs from the crew's bank ($). Missing: free from the start.
const PRICES := {
	Type.PANEL: 30,
	Type.BIG_WHEEL: 75,
	Type.TURBO: 120,
	Type.WINCH: 90,
	Type.HITCH: 60,
	Type.CORNER: 15,
	Type.CURVE: 25,
	Type.BEAM: 20,
}
## Mass added to the vehicle per part (kg).
const MASS := {
	Type.BLOCK: 25.0,
	Type.WHEEL: 15.0,
	Type.RAMP: 20.0,
	Type.BOOSTER: 15.0,
	Type.PANEL: 6.0,
	Type.BIG_WHEEL: 30.0,
	Type.TURBO: 25.0,
	Type.WINCH: 20.0,
	Type.HITCH: 10.0,
	Type.SEAT: 12.0,
	Type.SLAB: 13.0,
	Type.SMALL_BLOCK: 4.0,
	Type.WEDGE: 10.0,
	Type.CORNER: 8.0,
	Type.CURVE: 16.0,
	Type.BEAM: 14.0,
}
const COLORS := {
	Type.BLOCK: Color(0.35, 0.55, 0.85),
	Type.WHEEL: Color(0.12, 0.13, 0.16),
	Type.RAMP: Color(0.55, 0.75, 0.35),
	Type.BOOSTER: Color(0.85, 0.25, 0.25),
	Type.PANEL: Color(0.8, 0.6, 0.35),
	Type.BIG_WHEEL: Color(0.12, 0.13, 0.16),
	Type.TURBO: Color(0.6, 0.3, 0.9),
	Type.WINCH: Color(0.95, 0.75, 0.15),
	Type.HITCH: Color(0.35, 0.36, 0.4),
	Type.SEAT: Color(0.85, 0.3, 0.35),
	# The block family shares one colour: they're drawn together (see build_block_mesh).
	Type.SLAB: Color(0.35, 0.55, 0.85),
	Type.SMALL_BLOCK: Color(0.35, 0.55, 0.85),
	Type.WEDGE: Color(0.55, 0.75, 0.35),
	Type.CORNER: Color(0.55, 0.75, 0.35),
	Type.CURVE: Color(0.95, 0.55, 0.25),
	Type.BEAM: Color(0.55, 0.58, 0.62),
}

const CHUNK_SIZE := 0.5
## Every chunk (or hit point) of a fresh part. A ramp has no top-front chunk:
## the slope cuts through the chunks below and behind it instead.
const FULL_CHUNKS := {
	Type.BLOCK: 0xFF,
	Type.WHEEL: 0x0F,
	Type.RAMP: 0x3F,
	Type.BOOSTER: 0x0F,
	Type.PANEL: 0x07,
	Type.BIG_WHEEL: 0x3F,
	Type.TURBO: 0x0F,
	Type.WINCH: 0x0F,
	Type.HITCH: 0x0F,
	Type.SEAT: 0x0F,
	Type.SLAB: 0x0F,
	Type.SMALL_BLOCK: 0x01,
	Type.WEDGE: 0x0F,
	Type.CORNER: 0x0F,
	Type.CURVE: 0x0F,
	Type.BEAM: 0x0F,
}
## With fewer chunks than this left, the rest of the part breaks off.
const MIN_CHUNKS := {
	Type.BLOCK: 3,
	Type.WHEEL: 1,
	Type.RAMP: 2,
	Type.BOOSTER: 1,
	Type.PANEL: 1,
	Type.BIG_WHEEL: 1,
	Type.TURBO: 1,
	Type.WINCH: 1,
	Type.HITCH: 1,
	Type.SEAT: 1,
	Type.SLAB: 2,
	Type.SMALL_BLOCK: 1,
	Type.WEDGE: 1,
	Type.CORNER: 1,
	Type.CURVE: 1,
	Type.BEAM: 1,
}
## How round the outside edges of blocks are (m).
const BLOCK_ROUNDING := 0.12

const WHEEL_RADIUS := 0.45
const BIG_WHEEL_RADIUS := 0.7
## Boosters push along their local +Z (before rotation) with this force (N).
const BOOSTER_FORCE := 6000.0
## Boosters stop pushing above this speed (m/s), so a long boost can't send
## the vehicle off to the moon.
const BOOSTER_MAX_SPEED := 24.0
## The same for the Turbo Booster: it pushes harder, and keeps going faster.
const TURBO_FORCE := 9000.0
const TURBO_MAX_SPEED := 30.0
## Where a rope tied to a winch goes: the top of its drum (in the part's space).
const WINCH_DRUM := Vector3(0.0, 0.05, 0.0)
## A tow hitch's ball sticks out of its cell's -Z side, low down (in the part's
## space). A trailer's coupler goes onto it.
const HITCH_BALL := Vector3(0.0, -0.02, -0.6)
## Where a player sits in a seat (their feet, in the part's space): on the
## floor of the cell, a little forward of the backrest. Seats face +Z.
const SEAT_POINT := Vector3(0.0, -0.5, 0.08)
## A panel is a thin wall on one side of its cell (the side its -Z faces).
const PANEL_THICKNESS := 0.25
## A beam is a long square bar along its Z.
const BEAM_LENGTH := 2.0
const BEAM_THICKNESS := 0.4

## The block family: made of 0.5 m chunks like the block, just fewer of them
## (chunks across x, y, z). Lined up with the grid they all melt together.
const CHUNK_LAYOUT := {
	Type.BLOCK: Vector3i(2, 2, 2),
	Type.RAMP: Vector3i(2, 2, 2),
	Type.SLAB: Vector3i(2, 1, 2),
	Type.SMALL_BLOCK: Vector3i(1, 1, 1),
}

## The solid parts of each part, as boxes [centre, size] in the part's own space.
## Two parts' solids may not overlap (see Vehicle.can_place_part).
const SOLIDS := {
	Type.BLOCK: [[Vector3.ZERO, Vector3.ONE]],
	Type.RAMP: [[Vector3.ZERO, Vector3.ONE]],
	Type.BOOSTER: [[Vector3.ZERO, Vector3(0.6, 0.6, 0.9)]],
	Type.TURBO: [[Vector3.ZERO, Vector3(0.68, 0.68, 0.9)]],
	Type.PANEL: [[Vector3(0, 0, -0.375), Vector3(1.0, 0.98, 0.25)]],
	Type.WINCH: [[Vector3(0, -0.22, 0), Vector3(0.9, 0.55, 0.8)]],
	Type.HITCH: [[Vector3(0, -0.05, -0.25), Vector3(0.6, 0.3, 0.3)]],
	Type.SEAT: [[Vector3(0, -0.34, 0), Vector3(0.72, 0.32, 0.7)],
			[Vector3(0, 0.08, -0.3), Vector3(0.72, 0.7, 0.16)]],
	# Wheels hang below their mount point by the suspension's rest length.
	Type.WHEEL: [[Vector3(0, -0.3, 0), Vector3(0.35, 0.9, 0.9)]],
	Type.BIG_WHEEL: [[Vector3(0, -0.35, 0), Vector3(0.45, 1.4, 1.4)]],
	Type.SLAB: [[Vector3.ZERO, Vector3(1.0, 0.5, 1.0)]],
	Type.SMALL_BLOCK: [[Vector3.ZERO, Vector3.ONE * 0.5]],
	Type.WEDGE: [[Vector3.ZERO, Vector3(1.0, 0.5, 1.0)]],
	Type.CORNER: [[Vector3.ZERO, Vector3.ONE]],
	Type.CURVE: [[Vector3.ZERO, Vector3.ONE]],
	Type.BEAM: [[Vector3.ZERO, Vector3(BEAM_THICKNESS, BEAM_THICKNESS, BEAM_LENGTH)]],
}
## Where a part holds on to what it's attached to: a new part must touch another
## part (or the bed) with one of these. Missing: the same as its solids. Wheels
## and boosters reach out to the whole cell around them, so one can sit a little
## way off the side of the vehicle, on an axle or a bracket.
const MOUNTS := {
	Type.WHEEL: [[Vector3.ZERO, Vector3.ONE]],
	Type.BIG_WHEEL: [[Vector3.ZERO, Vector3.ONE]],
	Type.BOOSTER: [[Vector3.ZERO, Vector3.ONE]],
	Type.TURBO: [[Vector3.ZERO, Vector3.ONE]],
	Type.WINCH: [[Vector3.ZERO, Vector3.ONE]],
	Type.HITCH: [[Vector3.ZERO, Vector3.ONE]],
	Type.SEAT: [[Vector3.ZERO, Vector3.ONE]],
}


## A block, slab or small block: chunky, rounded, drawn together when lined up.
static func is_blocky(type: int) -> bool:
	return type == Type.BLOCK or type == Type.SLAB or type == Type.SMALL_BLOCK


## Simple solid shapes (wedge, corner, curve, beam), each made of convex hulls
## [points] in the part's own space. Their chunk bits are hit points.
static func hulls(type: int) -> Array:
	match type:
		Type.WEDGE: # A low ramp, rising to the back (-Z) like the ramp.
			return [_points([[-0.5, -0.25, -0.5], [0.5, -0.25, -0.5], [-0.5, -0.25, 0.5],
					[0.5, -0.25, 0.5], [-0.5, 0.25, -0.5], [0.5, 0.25, -0.5]])]
		Type.CORNER: # Where two ramps meet: rising to the back left corner.
			return [_points([[-0.5, -0.5, -0.5], [0.5, -0.5, -0.5], [-0.5, -0.5, 0.5],
					[0.5, -0.5, 0.5], [-0.5, 0.5, -0.5]])]
		Type.CURVE: # A quarter round, curving down to the front (+Z): rounded noses and backs.
			var points := PackedVector3Array()
			for x: float in [-0.5, 0.5]:
				points.append(Vector3(x, -0.5, -0.5))
				for step in 7:
					var angle := step * PI / 12.0
					points.append(Vector3(x, -0.5 + sin(angle), -0.5 + cos(angle)))
			return [points]
		Type.BEAM:
			var h := BEAM_THICKNESS * 0.5
			var l := BEAM_LENGTH * 0.5
			return [_points([[-h, -h, -l], [h, -h, -l], [-h, h, -l], [h, h, -l],
					[-h, -h, l], [h, -h, l], [-h, h, l], [h, h, l]])]
	return []


static func _points(list: Array) -> PackedVector3Array:
	var points := PackedVector3Array()
	for p: Array in list:
		points.append(Vector3(p[0], p[1], p[2]))
	return points


static func is_wheel(type: int) -> bool:
	return type == Type.WHEEL or type == Type.BIG_WHEEL


static func is_thruster(type: int) -> bool:
	return type == Type.BOOSTER or type == Type.TURBO


## Push of a thruster part (N), and the speed above which it stops pushing (m/s).
static func thrust(type: int) -> float:
	return TURBO_FORCE if type == Type.TURBO else BOOSTER_FORCE


static func thrust_max_speed(type: int) -> float:
	return TURBO_MAX_SPEED if type == Type.TURBO else BOOSTER_MAX_SPEED


static func price(type: int) -> int:
	return PRICES.get(type, 0)


static func cell_to_local(cell: Vector3i) -> Vector3:
	return GRID_ORIGIN + Vector3(cell) * CELL_SIZE


static func local_to_cell(local_position: Vector3) -> Vector3i:
	return Vector3i(((local_position - GRID_ORIGIN) / CELL_SIZE).round())


## rotation_steps: 0-3, quarter turns around the vehicle's up axis.
static func rotation_basis(rotation_steps: int) -> Basis:
	return Basis(Vector3.UP, rotation_steps * PI * 0.5)


## Where a part in grid cell `cell`, turned `rotation_steps` quarter turns, sits.
static func cell_placement(cell: Vector3i, rotation_steps := 0) -> Transform3D:
	return Transform3D(rotation_basis(rotation_steps), cell_to_local(cell))


## Is this placement lined up with the chunk grid (turned in whole quarter turns
## about the vehicle's axes, and on a half-metre step)? Blocks placed like that
## blend into their neighbours (see build_block_mesh).
static func is_grid_aligned(placement: Transform3D, type := Type.BLOCK) -> bool:
	for axis in 3:
		var column := placement.basis[axis]
		if absf(maxf(absf(column.x), maxf(absf(column.y), absf(column.z))) - 1.0) > 0.001:
			return false
	# Its first chunk's middle must be a chunk middle on the grid.
	var first := placement.origin + placement.basis * chunk_offset(0, type) - GRID_ORIGIN
	var offset := first / CHUNK_SIZE - Vector3.ONE * 0.5
	return offset.distance_to(offset.round()) < 0.01


## Wheels always stand upright and face forward (a VehicleWheel3D can't be
## tilted): only where they go counts.
static func clean_placement(type: int, placement: Transform3D) -> Transform3D:
	if is_wheel(type):
		return Transform3D(Basis(), placement.origin)
	return Transform3D(placement.basis.orthonormalized(), placement.origin)


static func solids(type: int) -> Array:
	return SOLIDS.get(type, [[Vector3.ZERO, Vector3.ONE]])


static func mounts(type: int) -> Array:
	return MOUNTS.get(type, solids(type))


## How far the part reaches from its origin in `direction` (part space), going
## by its mount boxes: where it touches a surface it's placed against.
static func reach(type: int, direction: Vector3) -> float:
	var best := -INF
	for box: Array in mounts(type):
		var center: Vector3 = box[0]
		var half: Vector3 = box[1] * 0.5
		best = maxf(best, center.dot(direction) + absf(direction.x) * half.x
				+ absf(direction.y) * half.y + absf(direction.z) * half.z)
	return best


## Do two boxes overlap? Each is a placement (centre and turn) and half its size.
## (Separating axis test: they don't overlap if some axis keeps them apart.)
static func boxes_overlap(a: Transform3D, a_half: Vector3, b: Transform3D, b_half: Vector3) -> bool:
	var to_b := b.origin - a.origin
	var a_axes := [a.basis.x.normalized(), a.basis.y.normalized(), a.basis.z.normalized()]
	var b_axes := [b.basis.x.normalized(), b.basis.y.normalized(), b.basis.z.normalized()]
	# Quick out: too far apart for even their corners to meet.
	if to_b.length() > a_half.length() + b_half.length():
		return false
	var axes: Array[Vector3] = []
	axes.append_array(a_axes)
	axes.append_array(b_axes)
	for i in 3:
		for j in 3:
			var cross: Vector3 = a_axes[i].cross(b_axes[j])
			if cross.length_squared() > 1e-6:
				axes.append(cross.normalized())
	for axis in axes:
		var ra := absf(a_axes[0].dot(axis)) * a_half.x + absf(a_axes[1].dot(axis)) * a_half.y \
				+ absf(a_axes[2].dot(axis)) * a_half.z
		var rb := absf(b_axes[0].dot(axis)) * b_half.x + absf(b_axes[1].dot(axis)) * b_half.y \
				+ absf(b_axes[2].dot(axis)) * b_half.z
		if absf(to_b.dot(axis)) > ra + rb:
			return false
	return true


## Do this part's chunks have their own shapes (blocks, ramps)? If not (wheels,
## boosters), its chunk bits are only hit points.
static func has_chunk_shapes(type: int) -> bool:
	return is_blocky(type) or type == Type.RAMP


## Which chunk chunk i of a part of `type` is: x, y, z counted in its layout
## (see CHUNK_LAYOUT; for a block that's the octant, i = x + 2y + 4z).
static func chunk_coords(i: int, type := Type.BLOCK) -> Vector3i:
	var layout: Vector3i = CHUNK_LAYOUT.get(type, Vector3i(2, 2, 2))
	return Vector3i(i % layout.x, (i / layout.x) % layout.y, i / (layout.x * layout.y))


## Centre of chunk i, in the part's own space (before rotation).
static func chunk_offset(i: int, type := Type.BLOCK) -> Vector3:
	var layout: Vector3i = CHUNK_LAYOUT.get(type, Vector3i(2, 2, 2))
	return (Vector3(chunk_coords(i, type)) - (Vector3(layout) - Vector3.ONE) * 0.5) * CHUNK_SIZE


## How many chunks a part of `type` has (block family) .
static func chunk_count(type: int) -> int:
	var layout: Vector3i = CHUNK_LAYOUT.get(type, Vector3i(2, 2, 2))
	return layout.x * layout.y * layout.z


## A block-family part drawn on its own: its chunks as one rounded shape.
static func blocky_mesh(type: int, chunks := -1) -> ArrayMesh:
	var layout: Vector3i = CHUNK_LAYOUT[type]
	var own := {}
	for i in chunk_count(type):
		if chunks < 0 or chunks & (1 << i):
			own[chunk_coords(i, type)] = true
	return build_block_mesh(own, -Vector3(layout) * CHUNK_SIZE * 0.5)


static func count_chunks(mask: int) -> int:
	var count := 0
	while mask:
		count += mask & 1
		mask >>= 1
	return count


## Which chunk of the vehicle-wide chunk grid chunk i of a part fills, for a
## part lined up with the grid (is_grid_aligned). (The grid has 2x2x2 chunks per
## building cell; see build_block_mesh.)
static func chunk_grid_cell(placement: Transform3D, i: int, type := Type.BLOCK) -> Vector3i:
	var local := placement.origin - GRID_ORIGIN + placement.basis * chunk_offset(i, type)
	return Vector3i((local / CHUNK_SIZE).floor())


## Builds a part at `placement`, in the vehicle's space. Returns:
## - "visual": Node3D with the meshes (add it as a child of the vehicle)
## - "shapes": CollisionShape3Ds (add them as direct children of the vehicle body)
## - "wheel": a VehicleWheel3D for wheels (add it to the vehicle), else null
## - "flame": the booster flame Node3D (show it while boosting), else null
## - "trail": the booster's fire-and-smoke particles (emit while boosting), else null
## - "visual" of a block lined up with the grid is empty: the vehicle draws
##   those together. Other blocks draw themselves.
## `chunks` is what's left of the part (see FULL_CHUNKS); -1 means all of it.
## `look_seed` makes each part's dents a little different (use its id).
static func build(type: Type, placement: Transform3D, chunks := -1, look_seed := 0) -> Dictionary:
	var full: int = FULL_CHUNKS[type]
	chunks = full if chunks < 0 else chunks & full
	placement = clean_placement(type, placement)
	var result := {visual = Node3D.new(), shapes = [], wheel = null, flame = null, trail = null}
	var visual: Node3D = result.visual
	visual.name = "%s_%d" % [NAMES[type], look_seed]
	visual.transform = placement
	var missing := count_chunks(full) - count_chunks(chunks)

	match type:
		Type.BLOCK, Type.SLAB, Type.SMALL_BLOCK:
			if not is_grid_aligned(placement, type):
				visual.add_child(_mesh(blocky_mesh(type, chunks), COLORS[type]))
			if chunks == full: # Whole: one box is cheaper than eight.
				result.shapes.append(_shape(_box_shape(Vector3(CHUNK_LAYOUT[type]) * CHUNK_SIZE), placement))
			else:
				for i in chunk_count(type):
					if chunks & (1 << i):
						var box := _box_shape(Vector3.ONE * CHUNK_SIZE)
						result.shapes.append(_shape(box, placement * Transform3D(Basis(), chunk_offset(i, type))))
		Type.WEDGE, Type.CORNER, Type.CURVE, Type.BEAM:
			var look := Node3D.new()
			visual.add_child(look)
			var color := _battered_color(COLORS[type], missing)
			for points: PackedVector3Array in hulls(type):
				look.add_child(_mesh(hull_mesh(points), color))
				result.shapes.append(_shape(_convex_shape(points), placement))
			if type == Type.BEAM: # Darker ends, so you can see which way it runs.
				for end: float in [-1.0, 1.0]:
					var cap := _mesh(_box_mesh(Vector3.ONE * (BEAM_THICKNESS + 0.02) * Vector3(1, 1, 0.1)),
							color.darkened(0.35))
					cap.position = Vector3(0, 0, end * (BEAM_LENGTH * 0.5 - 0.02))
					look.add_child(cap)
			_batter(look, missing, look_seed)
		Type.RAMP:
			if chunks == full:
				visual.add_child(_mesh(hull_mesh(_ramp_points()), COLORS[type]))
				result.shapes.append(_shape(_convex_shape(_ramp_points()), placement))
			else:
				for i in 8:
					if chunks & (1 << i):
						var points := _chunk_points(type, i)
						visual.add_child(_mesh(hull_mesh(points), COLORS[type]))
						result.shapes.append(_shape(_convex_shape(points), placement))
		Type.BOOSTER, Type.TURBO:
			_build_thruster(result, type, missing, look_seed, placement)
		Type.WHEEL, Type.BIG_WHEEL:
			_build_wheel(result, type, missing, look_seed, placement)
		Type.WINCH:
			_build_winch(result, missing, look_seed, placement)
		Type.HITCH:
			_build_hitch(result, missing, look_seed, placement)
		Type.SEAT:
			_build_seat(result, missing, look_seed, placement)
		Type.PANEL:
			var look := Node3D.new()
			visual.add_child(look)
			var size := Vector3(CELL_SIZE * 0.98, CELL_SIZE * 0.98, PANEL_THICKNESS)
			var board := _mesh(_box_mesh(size), _battered_color(COLORS[type], missing))
			board.position = Vector3(0, 0, -0.5 + PANEL_THICKNESS * 0.5)
			look.add_child(board)
			# Two crossbars, so it reads as a wooden board from far away.
			for y: float in [-0.3, 0.3]:
				var bar := _mesh(_box_mesh(Vector3(0.9, 0.12, 0.05)),
						COLORS[type].darkened(0.3))
				bar.position = Vector3(0, y, -0.5 + PANEL_THICKNESS + 0.02)
				look.add_child(bar)
			_batter(look, missing, look_seed)
			# A bit wider than it looks, so panels side by side have no seam for
			# loot to squeeze through.
			var solid := Vector3(CELL_SIZE * 1.02, CELL_SIZE * 0.98, PANEL_THICKNESS)
			result.shapes.append(_shape(_box_shape(solid),
					placement * Transform3D(Basis(), board.position)))
	return result


static func _build_thruster(result: Dictionary, type: Type, missing: int, look_seed: int,
		placement: Transform3D) -> void:
	var visual: Node3D = result.visual
	var turbo := type == Type.TURBO
	var radius := 0.34 if turbo else 0.3
	var look := Node3D.new() # Gets battered (tilted, darker) as it takes hits.
	visual.add_child(look)
	var color := _battered_color(COLORS[type], missing)
	# Pushes towards its rounded nose (+Z); the flame comes out the back.
	var body := _mesh(_cylinder_mesh(radius, 0.55), color)
	body.rotation_degrees = Vector3(90, 0, 0)
	body.position = Vector3(0, 0, -0.075)
	look.add_child(body)
	var nose := _mesh(_sphere_mesh(radius), color)
	nose.position = Vector3(0, 0, 0.2)
	look.add_child(nose)
	# Cylinders point along +Y; turned to +Z, the "bottom" end faces -Z.
	var nozzle := _mesh(_cylinder_mesh(radius - 0.04, 0.2, radius - 0.12), Color(0.25, 0.25, 0.28))
	nozzle.rotation_degrees = Vector3(90, 0, 0)
	nozzle.position = Vector3(0, 0, -0.45)
	look.add_child(nozzle)
	if turbo:
		# Fins and a gold stripe: it's the fancy one.
		for angle: float in [0.0, 90.0, 180.0, 270.0]:
			var fin := _mesh(_box_mesh(Vector3(0.05, 0.22, 0.3)), color.darkened(0.25))
			fin.rotation_degrees = Vector3(0, 0, angle)
			fin.position = Basis(Vector3.BACK, deg_to_rad(angle)) * Vector3(0, radius + 0.08, -0.2)
			look.add_child(fin)
		var stripe := _mesh(_cylinder_mesh(radius + 0.01, 0.08), Color(1.0, 0.8, 0.25))
		stripe.rotation_degrees = Vector3(90, 0, 0)
		stripe.position = Vector3(0, 0, 0.05)
		look.add_child(stripe)
	_batter(look, missing, look_seed)
	var flame_color := Color(0.75, 0.45, 1.0) if turbo else Color(1.0, 0.6, 0.1)
	var flame := _mesh(_cylinder_mesh(radius - 0.1, 1.1 if turbo else 0.8, 0.02), flame_color, true)
	flame.rotation_degrees = Vector3(-90, 0, 0)
	flame.position = Vector3(0, 0, -1.0 if turbo else -0.85)
	flame.visible = false
	visual.add_child(flame)
	result.flame = flame
	var trail := Effects.booster_trail()
	trail.position = Vector3(0, 0, -0.6)
	visual.add_child(trail)
	result.trail = trail
	result.shapes.append(_shape(_box_shape(Vector3(radius * 2, radius * 2, 0.9)), placement))


## A winch: a drum with rope wound on it, between two side plates on a base.
static func _build_winch(result: Dictionary, missing: int, look_seed: int,
		placement: Transform3D) -> void:
	var look := Node3D.new()
	result.visual.add_child(look)
	var color := _battered_color(COLORS[Type.WINCH], missing)
	var base := _mesh(_box_mesh(Vector3(0.9, 0.2, 0.8)), Color(0.3, 0.3, 0.33))
	base.position = Vector3(0, -0.4, 0)
	look.add_child(base)
	for x: float in [-0.38, 0.38]:
		var plate := _mesh(_box_mesh(Vector3(0.08, 0.5, 0.6)), color)
		plate.position = Vector3(x, -0.12, 0)
		look.add_child(plate)
	var drum := _mesh(_cylinder_mesh(0.14, 0.68), Color(0.35, 0.35, 0.38))
	drum.name = "Drum" # Turns while the winch reels (Vehicle.spin_winch()).
	drum.rotation_degrees = Vector3(0, 0, 90)
	drum.position = Vector3(0, -0.1, 0)
	look.add_child(drum)
	# The rope wound on it, with a stripe so you can see it turn.
	var coil := _mesh(_cylinder_mesh(0.2, 0.5), Tools.ROPE_COLOR)
	drum.add_child(coil)
	var stripe := _mesh(_box_mesh(Vector3(0.03, 0.52, 0.06)), Tools.ROPE_COLOR.darkened(0.4))
	stripe.position = Vector3(0, 0, 0.19)
	drum.add_child(stripe)
	var crank := _mesh(_box_mesh(Vector3(0.06, 0.3, 0.06)), color.darkened(0.3))
	crank.position = Vector3(0.45, -0.18, 0)
	look.add_child(crank)
	_batter(look, missing, look_seed)
	result.shapes.append(_shape(_box_shape(Vector3(0.9, 0.55, 0.8)),
			placement * Transform3D(Basis(), Vector3(0, -0.22, 0))))


## A tow hitch: a plate, a bar sticking out the back (-Z) and a ball on top of its end.
static func _build_hitch(result: Dictionary, missing: int, look_seed: int,
		placement: Transform3D) -> void:
	var look := Node3D.new()
	result.visual.add_child(look)
	var color := _battered_color(COLORS[Type.HITCH], missing)
	# Kept high: hanging low, it'd catch on logs and rocks (and get knocked off).
	var plate := _mesh(_box_mesh(Vector3(0.6, 0.35, 0.15)), color)
	plate.position = Vector3(0, -0.05, -0.2)
	look.add_child(plate)
	var bar := _mesh(_box_mesh(Vector3(0.16, 0.1, 0.5)), color.darkened(0.2))
	bar.position = Vector3(0, -0.12, -0.42)
	look.add_child(bar)
	var ball := _mesh(_sphere_mesh(0.1), Color(0.8, 0.8, 0.85))
	ball.position = HITCH_BALL
	look.add_child(ball)
	_batter(look, missing, look_seed)
	result.shapes.append(_shape(_box_shape(Vector3(0.6, 0.3, 0.3)),
			placement * Transform3D(Basis(), Vector3(0, -0.05, -0.25))))


## A seat: a cushion, a backrest on its -Z side and two armrests. It faces +Z.
static func _build_seat(result: Dictionary, missing: int, look_seed: int,
		placement: Transform3D) -> void:
	var look := Node3D.new()
	result.visual.add_child(look)
	var color := _battered_color(COLORS[Type.SEAT], missing)
	var frame := Color(0.25, 0.26, 0.3)
	var base := _mesh(_box_mesh(Vector3(0.7, 0.18, 0.7)), frame)
	base.position = Vector3(0, -0.41, 0)
	look.add_child(base)
	var cushion := _mesh(_box_mesh(Vector3(0.72, 0.14, 0.66)), color)
	cushion.position = Vector3(0, -0.25, 0.02)
	look.add_child(cushion)
	var back := _mesh(_box_mesh(Vector3(0.72, 0.7, 0.14)), color)
	back.position = Vector3(0, 0.08, -0.3)
	back.rotation.x = -0.12 # Leaning back a little.
	look.add_child(back)
	for side: float in [-1.0, 1.0]:
		var arm := _mesh(_box_mesh(Vector3(0.08, 0.08, 0.5)), frame)
		arm.position = Vector3(side * 0.38, -0.02, -0.02)
		look.add_child(arm)
	_batter(look, missing, look_seed)
	result.shapes.append(_shape(_box_shape(Vector3(0.72, 0.32, 0.7)),
			placement * Transform3D(Basis(), Vector3(0, -0.34, 0))))
	result.shapes.append(_shape(_box_shape(Vector3(0.72, 0.7, 0.16)),
			placement * Transform3D(Basis(), Vector3(0, 0.08, -0.3))))


static func _build_wheel(result: Dictionary, type: Type, missing: int, look_seed: int,
		placement: Transform3D) -> void:
	var big := type == Type.BIG_WHEEL
	var radius := BIG_WHEEL_RADIUS if big else WHEEL_RADIUS
	var width := 0.45 if big else 0.35
	# The wheel IS the part: VehicleBody3D drives with every VehicleWheel3D
	# child it has. It hangs below its cell by the suspension length.
	var wheel := VehicleWheel3D.new()
	wheel.name = result.visual.name
	wheel.position = placement.origin
	wheel.use_as_traction = true
	wheel.use_as_steering = placement.origin.z > 0.25 # Front half of the vehicle steers.
	wheel.wheel_radius = radius
	wheel.wheel_rest_length = 0.35 if big else 0.3
	wheel.suspension_travel = 0.4 if big else 0.3
	wheel.suspension_stiffness = 40.0
	wheel.suspension_max_force = 16000.0 if big else 12000.0
	wheel.damping_compression = 2.0
	wheel.damping_relaxation = 2.5
	wheel.wheel_friction_slip = 3.0 if big else 2.5
	wheel.wheel_roll_influence = 0.3
	var look := Node3D.new() # Gets wobbly as it takes hits.
	wheel.add_child(look)
	var tyre := _mesh(_cylinder_mesh(radius, width), COLORS[type])
	tyre.rotation_degrees = Vector3(0, 0, 90)
	look.add_child(tyre)
	if big:
		# Chunky tread blocks around the tyre.
		for k in 12:
			var angle := TAU * k / 12.0
			var lug := _mesh(_box_mesh(Vector3(width + 0.02, 0.1, 0.16)), COLORS[type].lightened(0.08))
			lug.position = Vector3(0, cos(angle), sin(angle)) * (radius - 0.02)
			lug.rotation = Vector3(-angle, 0, 0)
			look.add_child(lug)
	var hub := _mesh(_cylinder_mesh(radius * 0.45, width + 0.02),
			_battered_color(Color(0.95, 0.75, 0.2) if big else Color(0.75, 0.75, 0.8), missing))
	hub.rotation_degrees = Vector3(0, 0, 90)
	look.add_child(hub)
	_batter(look, missing, look_seed)
	result.wheel = wheel


## Just the look of a part, centred on the origin (for previews and part bins).
static func build_preview(type: Type) -> Node3D:
	var built := build(type, Transform3D(Basis(), cell_to_local(Vector3i.ZERO)))
	var root := Node3D.new()
	if is_blocky(type):
		root.add_child(_mesh(blocky_mesh(type), COLORS[type]))
		for child in built.visual.get_children():
			child.free() # Its own mesh, if it made one (we just made ours).
	var source: Node3D = built.wheel if built.wheel else built.visual
	for child in source.get_children():
		if child == built.flame or child == built.trail:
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


## A chunk knocked off a part (or a chip off a wheel or booster). Just for show.
## `world_transform` is the part's placement in the world.
static func build_chunk_debris(type: Type, i: int, world_transform: Transform3D,
		velocity: Vector3) -> RigidBody3D:
	var debris := RigidBody3D.new()
	debris.collision_layer = 0
	debris.collision_mask = 1
	debris.mass = MASS[type] / 8.0
	var mesh: Mesh
	var center := Vector3.ZERO
	if type == Type.RAMP:
		var points := _chunk_points(type, i)
		for point in points:
			center += point / points.size()
		for j in points.size():
			points[j] -= center
		mesh = hull_mesh(points)
	else:
		mesh = _chunk_mesh()
		center = chunk_offset(i, type) if is_blocky(type) else Vector3.ZERO
	var look := _mesh(mesh, COLORS[type])
	if not has_chunk_shapes(type):
		look.scale = Vector3.ONE * 0.6 # A small chip off a wheel or booster.
	debris.add_child(look)
	var shape := CollisionShape3D.new()
	shape.shape = _box_shape(Vector3.ONE * CHUNK_SIZE * 0.7)
	debris.add_child(shape)
	debris.transform = world_transform * Transform3D(Basis(), center)
	debris.linear_velocity = velocity
	debris.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
	return debris


# --- Rounded block mesh --------------------------------------------------------

## Draws block chunks as one smooth surface. `chunk_cells` holds chunk-grid cells
## (Vector3i keys, see chunk_grid_cell); chunk-grid cell g covers the box from
## g * CHUNK_SIZE to (g + 1) * CHUNK_SIZE, shifted by `offset`.
##
## How the rounding works: each chunk is a cube whose faces are cut into a small
## grid. Every grid point is pulled onto a rounded box: clamp it into an inner box
## (BLOCK_ROUNDING smaller on each side), then go BLOCK_ROUNDING out from there.
## Towards a neighbouring chunk the inner box isn't shrunk, so there's no rounding
## there, and the face between the two isn't drawn at all: touching chunks join
## up with no seam.
static func build_block_mesh(chunk_cells: Dictionary, offset: Vector3) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := CHUNK_SIZE * 0.5
	var r := BLOCK_ROUNDING
	for g: Vector3i in chunk_cells:
		var center := (Vector3(g) + Vector3.ONE * 0.5) * CHUNK_SIZE + offset
		var low := Vector3.ZERO
		var high := Vector3.ZERO
		for axis in 3:
			var step := Vector3i.ZERO
			step[axis] = 1
			low[axis] = -h if chunk_cells.has(g - step) else -h + r
			high[axis] = h if chunk_cells.has(g + step) else h - r
		for axis in 3:
			for side: int in [-1, 1]:
				var step := Vector3i.ZERO
				step[axis] = side
				if chunk_cells.has(g + step):
					continue # Covered by a neighbour.
				var u := (axis + 1) % 3
				var v := (axis + 2) % 3
				var us := _face_steps(low[u], high[u], h, r)
				var vs := _face_steps(low[v], high[v], h, r)
				for a in us.size() - 1:
					for b in vs.size() - 1:
						var corners: Array[Vector3] = []
						for k in 4:
							var p := Vector3.ZERO
							p[axis] = side * h
							p[u] = us[a + (1 if k == 1 or k == 2 else 0)]
							p[v] = vs[b + (1 if k >= 2 else 0)]
							corners.append(p)
						var normals: Array[Vector3] = []
						for k in 4:
							var inner := corners[k].clamp(low, high)
							normals.append((corners[k] - inner).normalized())
							corners[k] = center + inner + normals[k] * r
						_add_triangle(tool, corners, normals, [0, 1, 2])
						_add_triangle(tool, corners, normals, [0, 2, 3])
	return tool.commit()


## A single 1 m block (for previews and part bins), centred on the origin.
static func block_mesh_of_one() -> ArrayMesh:
	var cells := {}
	for i in 8:
		cells[Vector3i(i & 1, (i >> 1) & 1, (i >> 2) & 1)] = true
	return build_block_mesh(cells, -Vector3.ONE * CHUNK_SIZE)


## A single rounded chunk centred on the origin (for debris).
static func _chunk_mesh() -> ArrayMesh:
	return build_block_mesh({Vector3i.ZERO: true}, -Vector3.ONE * CHUNK_SIZE * 0.5)


## Where to cut one side of a chunk face, from -h to h: extra cuts near rounded
## edges so they look smooth, none in the flat middle.
static func _face_steps(low: float, high: float, h: float, r: float) -> PackedFloat32Array:
	var steps := PackedFloat32Array([-h])
	if low > -h:
		steps.append_array([-h + r * 0.55, low])
	if high < h:
		steps.append_array([high, h - r * 0.55])
	steps.append(h)
	return steps


## Adds a triangle facing the way its normals point. (Godot draws the side where
## the corners go clockwise.)
static func _add_triangle(tool: SurfaceTool, points: Array[Vector3], normals: Array[Vector3],
		order: Array) -> void:
	var a: int = order[0]
	var b: int = order[1]
	var c: int = order[2]
	var facing := (points[b] - points[a]).cross(points[c] - points[a])
	if facing.dot(normals[a] + normals[b] + normals[c]) > 0.0:
		var swap := b
		b = c
		c = swap
	for k: int in [a, b, c]:
		tool.set_normal(normals[k])
		tool.add_vertex(points[k])


## A flat-shaded mesh of the convex shape around `points` (ramps and their chunks).
## Brute force, but there are never more than 8 points.
static func hull_mesh(points: PackedVector3Array) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3.ZERO
	for point in points:
		center += point / points.size()
	var planes: Array[Plane] = []
	var n := points.size()
	for i in n:
		for j in range(i + 1, n):
			for k in range(j + 1, n):
				var normal := (points[j] - points[i]).cross(points[k] - points[i])
				if normal.length() < 0.0001:
					continue
				var plane := Plane(normal.normalized(), points[i])
				if plane.is_point_over(center):
					plane = -plane
				var is_face := true
				for point in points:
					if plane.distance_to(point) > 0.001:
						is_face = false
						break
				if not is_face:
					continue
				var seen := false
				for other in planes:
					if other.normal.dot(plane.normal) > 0.999 and absf(other.d - plane.d) < 0.001:
						seen = true
						break
				if not seen:
					planes.append(plane)
	for plane in planes:
		# The face's corners, sorted around its middle, then drawn as a fan.
		var corners: Array[Vector3] = []
		var middle := Vector3.ZERO
		for point in points:
			if absf(plane.distance_to(point)) < 0.001 and not corners.has(point):
				corners.append(point)
		for corner in corners:
			middle += corner / corners.size()
		var x_axis := (corners[0] - middle).normalized()
		var y_axis := plane.normal.cross(x_axis)
		corners.sort_custom(func(a: Vector3, b: Vector3) -> bool:
			return atan2((a - middle).dot(y_axis), (a - middle).dot(x_axis)) \
					< atan2((b - middle).dot(y_axis), (b - middle).dot(x_axis)))
		var normals: Array[Vector3] = []
		normals.resize(corners.size())
		normals.fill(plane.normal)
		for k in range(1, corners.size() - 1):
			_add_triangle(tool, corners, normals, [0, k, k + 1])
	return tool.commit()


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


## The corners of chunk i of a part: a cube, or for a ramp, the part of the
## cube under the slope. (The slope's top is at height -z.)
static func _chunk_points(type: int, i: int) -> PackedVector3Array:
	var center := chunk_offset(i)
	var h := CHUNK_SIZE * 0.5
	var points := PackedVector3Array()
	for x: float in [center.x - h, center.x + h]:
		for z: float in [center.z - h, center.z + h]:
			var bottom := center.y - h
			var top := center.y + h
			if type == Type.RAMP:
				top = minf(top, -z)
			points.append(Vector3(x, bottom, z))
			if top > bottom + 0.001:
				points.append(Vector3(x, top, z))
	return points


static func _convex_shape(points: PackedVector3Array) -> ConvexPolygonShape3D:
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape


static func _sphere_mesh(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return mesh


## Darker for each hit point lost.
static func _battered_color(color: Color, missing: int) -> Color:
	return color.darkened(0.15 * missing)


## Knocked a bit crooked for each hit point lost (the same way on every machine).
static func _batter(node: Node3D, missing: int, look_seed: int) -> void:
	if missing == 0:
		return
	var wobble := Vector3(sin(look_seed * 3.1 + 0.4), cos(look_seed * 2.3 + 1.0), sin(look_seed * 1.7 + 2.0)).normalized()
	node.rotate(wobble, 0.1 * missing)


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
