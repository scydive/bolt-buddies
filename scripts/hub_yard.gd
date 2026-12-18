class_name HubYard
extends Node3D
## The crew's home: a fenced workshop yard. main.gd makes it (no scene file);
## everything here is in world space (the yard sits at the origin).
##
##   - A concrete floor, with a driveway from the garage shed to the gate.
##   - The garage shed: an open-fronted, open-sided workshop over the vehicle,
##     with the part shelves (part bins) along its left wall, a workbench and
##     tool board at the back, and lamps hanging from the roof.
##   - The gate in the front fence (towards -Z): a "BOLT BUDDIES" arch the
##     crew drives out of; the level's road starts just past it.
##   - The market along the right fence: the shop counters (main.gd puts them
##     there, see MARKET_SPOTS), under strings of flags.
##   - Junk, tyre stacks, barrels and lamp posts around the edges.
##
## Each level's own landscape (RouteTerrain) is built around AREA, so meadow
## hills or desert mesas surround the yard. Build mode hides the shed's roof
## and walls (the "hub_cutaway" group), so they don't get in the camera's way.

## The yard inside its fence (world x, z).
const AREA := Rect2(-28, -16, 56, 38)
## The garage shed (world x, z): open to the front (-Z) and the right (+X).
const SHED := Rect2(-14, -8, 24, 16)
const SHED_HEIGHT := 6.2
## The gap in the front fence (world x, from -GATE_HALF_WIDTH to +).
const GATE_HALF_WIDTH := 8.0
const FENCE_HEIGHT := 2.6
## Where the shop counters stand (along the right fence, facing the shed).
const MARKET_SPOTS := [Vector3(22, 0, -4), Vector3(22, 0, 2.5), Vector3(22, 0, 9)]
## Where the mission board stands (by the gate), and the point it faces.
const BOARD_SPOT := Vector3(15, 0, -11)
const BOARD_FACES := Vector3(2, 0, -6)
## Where the menu's camera looks from, and at: in through the gate.
const MENU_VIEW_FROM := Vector3(17, 8, -30)
const MENU_VIEW_AT := Vector3(-1, 2, -1)
## The practice ramp in the yard's back corner: where, and how steep (degrees).
const RAMP_SPOT := Vector3(17, 1, 14.5)
const RAMP_TILT := 15.0

const CONCRETE := Color(0.5, 0.47, 0.42)
const ASPHALT := Color(0.3, 0.28, 0.26)
const PAINT := Color(0.95, 0.78, 0.15)
const WOOD := Color(0.5, 0.34, 0.2)
const STEEL := Color(0.3, 0.32, 0.36)
const GATE_RED := Color(0.78, 0.2, 0.14)
## Fence sheets come in a few odd colours: it's a junkyard.
const SHEET_COLORS := [Color(0.62, 0.64, 0.66), Color(0.55, 0.6, 0.62), Color(0.5, 0.58, 0.68),
		Color(0.58, 0.64, 0.52), Color(0.68, 0.6, 0.5)]
const FLAG_COLORS := [Color(0.92, 0.25, 0.2), Color(0.98, 0.8, 0.2), Color(0.3, 0.6, 0.95),
		Color(0.4, 0.85, 0.45), Color(0.9, 0.45, 0.85)]

var _materials := {}
var _cutaway: Node3D
var _rng := RandomNumberGenerator.new()
## Things that move a little, so the yard doesn't look frozen.
var _flag_pivot: Node3D
var _fan: Node3D
var _bunting: Array[MeshInstance3D] = []
var _clock_hands: Array[Node3D] = [] # Hour, minute.
var _time := 0.0


func _ready() -> void:
	_rng.seed = 4242 # The same junk in the same places on every machine.
	_cutaway = Node3D.new()
	_cutaway.name = "Cutaway"
	_cutaway.add_to_group("hub_cutaway")
	add_child(_cutaway)
	_build_floor()
	_build_shed()
	_build_fence()
	_build_gate()
	_build_market()
	_build_junk()
	_build_ramp()


func _process(delta: float) -> void:
	_time += delta
	if _fan:
		_fan.rotate_x(delta * 5.0)
	if _flag_pivot:
		_flag_pivot.rotation.y = sin(_time * 1.3) * 0.18 + sin(_time * 3.1) * 0.05
	for i in _bunting.size():
		_bunting[i].rotation.x = sin(_time * 2.4 + i * 0.7) * 0.25
	if _clock_hands.size() == 2: # The real time, on this machine. Seen from -Z, +Z turns clockwise.
		var now := Time.get_time_dict_from_system()
		var minutes: float = float(now.minute) + float(now.second) / 60.0
		_clock_hands[0].rotation.z = TAU * (float(now.hour % 12) + minutes / 60.0) / 12.0
		_clock_hands[1].rotation.z = TAU * minutes / 60.0


# --- Floor --------------------------------------------------------------------

func _build_floor() -> void:
	var middle := AREA.get_center()
	# Top exactly at y = 0, where everything in the garage was placed.
	var slabs := ShaderMaterial.new() # Big concrete slabs, two shades.
	slabs.shader = preload("res://shaders/grid_ground.gdshader")
	slabs.set_shader_parameter("color_a", CONCRETE)
	slabs.set_shader_parameter("color_b", CONCRETE.darkened(0.06))
	slabs.set_shader_parameter("tile_size", 4.0)
	_solid(Vector3(AREA.size.x, 0.6, AREA.size.y), slabs, Vector3(middle.x, -0.3, middle.y))
	# The driveway: from the shed out through the gate, a bit darker.
	var drive_from := AREA.position.y
	var drive_to := SHED.position.y
	_mesh(_box(Vector3(GATE_HALF_WIDTH * 2.0 - 1.0, 0.02, drive_to - drive_from)), _flat(ASPHALT, 0.9),
			Vector3(0, 0.01, (drive_from + drive_to) * 0.5))
	# Painted on the driveway, for whoever's driving out: an arrow and a hint.
	for side: float in [-1.0, 1.0]:
		_mesh(_box(Vector3(0.35, 0.02, 2.4)), _flat(Color(0.92, 0.9, 0.84), 0.7),
				Vector3(side * 0.75, 0.022, -13.6), Vector3(0, side * 0.75, 0))
	var hint := _label("TO THE ROUTE", 110, Color(0.92, 0.9, 0.84))
	hint.position = Vector3(0, 0.025, -11.0)
	hint.rotation = Vector3(-PI * 0.5, 0, 0) # Flat on the ground, read driving out.
	add_child(hint)
	# The shed's own floor: warmer, so it doesn't go blue in the shade.
	var shed_mid := SHED.get_center()
	_mesh(_box(Vector3(SHED.size.x, 0.01, SHED.size.y)), _flat(Color(0.58, 0.47, 0.36), 0.9),
			Vector3(shed_mid.x, 0.006, shed_mid.y))
	# The build bay's painted outline, around the vehicle.
	var bay := Rect2(-5, -8, 10, 9)
	for side in [[Vector3(bay.position.x, 0, bay.get_center().y), Vector3(0.15, 0.02, bay.size.y)],
			[Vector3(bay.end.x, 0, bay.get_center().y), Vector3(0.15, 0.02, bay.size.y)],
			[Vector3(0, 0, bay.end.y), Vector3(bay.size.x, 0.02, 0.15)]]:
		_mesh(_box(side[1]), _flat(PAINT, 0.6), side[0] + Vector3(0, 0.02, 0))
	# Hazard stripes across the bay's mouth.
	for i in 12:
		var stripe := _mesh(_box(Vector3(0.35, 0.02, 0.9)), _flat(PAINT if i % 2 == 0 else Color(0.1, 0.1, 0.1), 0.6),
				Vector3(-4.6 + i * 0.84, 0.025, -8.6))
		stripe.rotation.y = 0.6
	# Old oil stains.
	for spot in [Vector3(1.2, 0, 0.4), Vector3(-2.5, 0, -6.5), Vector3(6, 0, -10), Vector3(-9, 0, 5)]:
		var stain := _mesh(_cylinder(_rng.randf_range(0.5, 1.1), 0.01, 16), _flat(Color(0.18, 0.17, 0.16, 0.55), 0.3),
				spot + Vector3(0, 0.022, 0))
		stain.scale = Vector3(1.0, 1.0, _rng.randf_range(0.6, 1.0))


# --- The garage shed ----------------------------------------------------------

func _build_shed() -> void:
	var shed_mid := SHED.get_center()
	var wall_color := Color(0.72, 0.74, 0.76)
	var thick := 0.2
	# Back wall and left wall, corrugated.
	_solid(Vector3(SHED.size.x, SHED_HEIGHT, thick), _sheet(wall_color, 0.25),
			Vector3(shed_mid.x, SHED_HEIGHT * 0.5, SHED.end.y + thick * 0.5), Vector3.ZERO, _cutaway)
	_solid(Vector3(thick, SHED_HEIGHT, SHED.size.y), _sheet(wall_color, 0.25),
			Vector3(SHED.position.x - thick * 0.5, SHED_HEIGHT * 0.5, shed_mid.y), Vector3.ZERO, _cutaway)
	# Steel columns at the open corners, and a beam along the open sides.
	for corner in [Vector2(SHED.position.x, SHED.position.y), Vector2(SHED.end.x, SHED.position.y),
			Vector2(SHED.end.x, SHED.end.y)]:
		_solid(Vector3(0.4, SHED_HEIGHT, 0.4), _flat(GATE_RED, 0.5),
				Vector3(corner.x, SHED_HEIGHT * 0.5, corner.y), Vector3.ZERO, _cutaway)
	_mesh(_box(Vector3(SHED.size.x + 0.4, 0.5, 0.35)), _flat(GATE_RED, 0.5),
			Vector3(shed_mid.x, SHED_HEIGHT - 0.25, SHED.position.y), Vector3.ZERO, _cutaway)
	_mesh(_box(Vector3(0.35, 0.5, SHED.size.y + 0.4)), _flat(GATE_RED, 0.5),
			Vector3(SHED.end.x, SHED_HEIGHT - 0.25, shed_mid.y), Vector3.ZERO, _cutaway)
	# The roof: a shallow slope down to the back, sticking out a bit.
	var roof := _solid(Vector3(SHED.size.x + 1.6, 0.2, SHED.size.y + 1.6), _sheet(Color(0.55, 0.32, 0.25), 0.4),
			Vector3(shed_mid.x, SHED_HEIGHT + 0.35, shed_mid.y), Vector3(-0.04, 0, 0), _cutaway)
	roof.name = "Roof"
	# Lamps hanging from the roof, lighting the bay.
	for x: float in [-9.0, -2.0, 5.0]:
		for z: float in [-3.0, 4.0]:
			_hanging_lamp(Vector3(x, SHED_HEIGHT - 0.1, z), z < 0.0)

	# At the back: a workbench, a tool board and a red tool chest.
	_solid(Vector3(5.5, 0.12, 1.1), _flat(WOOD.lightened(0.1), 0.8), Vector3(-7, 1.0, SHED.end.y - 0.7))
	for x: float in [-9.5, -4.5]:
		_mesh(_box(Vector3(0.12, 1.0, 0.9)), _flat(STEEL, 0.6), Vector3(x, 0.5, SHED.end.y - 0.7))
	_mesh(_box(Vector3(0.5, 0.35, 0.3)), _flat(Color(0.25, 0.45, 0.7), 0.5), Vector3(-5.5, 1.24, SHED.end.y - 0.7))
	var board := _mesh(_box(Vector3(5, 2.2, 0.08)), _flat(Color(0.82, 0.68, 0.48), 0.9),
			Vector3(-7, 2.6, SHED.end.y - 0.08))
	board.name = "ToolBoard"
	var tool_kinds := [Tools.Tool.WRENCH, Tools.Tool.GRABBER, Tools.Tool.WRENCH, Tools.Tool.ROPE, Tools.Tool.WRENCH]
	for i in tool_kinds.size():
		var tool := Tools.build_look(tool_kinds[i])
		tool.position = Vector3(-8.8 + i * 0.9, 2.6, SHED.end.y - 0.2)
		tool.rotation = Vector3(PI * 0.5, 0, 0) # Hanging, handle down.
		tool.scale = Vector3.ONE * 1.6
		add_child(tool)
	_solid(Vector3(1.6, 1.3, 0.8), _flat(Color(0.82, 0.16, 0.14), 0.4), Vector3(-1.5, 0.65, SHED.end.y - 0.55))
	for i in 4:
		_mesh(_box(Vector3(1.5, 0.03, 0.05)), _flat(Color(0.85, 0.85, 0.88), 0.3),
				Vector3(-1.5, 0.3 + i * 0.28, SHED.end.y - 0.96))
	# On the back wall: a clock, and a safety record to be proud of.
	_build_clock(Vector3(1.5, 3.6, SHED.end.y - 0.05))
	_mesh(_box(Vector3(2.6, 1.5, 0.06)), _flat(Color(0.15, 0.42, 0.25), 0.7), Vector3(5.2, 3.0, SHED.end.y - 0.04))
	var safety := _label("DAYS WITHOUT\nAN ACCIDENT", 34, Color(0.95, 0.95, 0.9))
	safety.position = Vector3(5.2, 3.38, SHED.end.y - 0.08)
	safety.rotation.y = PI
	add_child(safety)
	_mesh(_box(Vector3(0.8, 0.6, 0.04)), _flat(Color(0.95, 0.95, 0.9), 0.7), Vector3(5.2, 2.7, SHED.end.y - 0.08))
	var zero := _label("0", 60, GATE_RED)
	zero.position = Vector3(5.2, 2.7, SHED.end.y - 0.11)
	zero.rotation.y = PI
	add_child(zero)
	# A drinks machine against the back wall, glowing. Press E for a can.
	var machine_at := Vector3(3.0, 0, SHED.end.y - 0.6) # Clear of the parked trailer.
	_solid(Vector3(1.3, 2.2, 0.9), _flat(Color(0.85, 0.18, 0.15), 0.4), machine_at + Vector3(0, 1.1, 0))
	_mesh(_box(Vector3(0.95, 1.1, 0.04)), _glow(Color(0.55, 0.75, 0.95), 0.5), machine_at + Vector3(0, 1.1, -0.46))
	for row in 3: # Cans behind the glass.
		for column in 4:
			_mesh(_cylinder(0.07, 0.2, 8), _flat(FLAG_COLORS[(row + column) % FLAG_COLORS.size()], 0.5),
					machine_at + Vector3(-0.33 + column * 0.22, 0.75 + row * 0.33, -0.43))
	var cola := _label("BOLT COLA", 24, Color(1, 0.95, 0.85))
	cola.position = machine_at + Vector3(0, 1.9, -0.47)
	cola.rotation.y = PI
	add_child(cola)
	_mesh(_box(Vector3(0.6, 0.22, 0.04)), _flat(Color(0.08, 0.08, 0.09), 0.6), machine_at + Vector3(0, 0.32, -0.46))
	var stand := ColaMachine.new() # Press E for a can.
	stand.name = "ColaMachine"
	stand.position = machine_at
	add_child(stand)
	_build_dust()
	# A sign hanging over the part crates, readable from the bay.
	_mesh(_box(Vector3(0.08, 0.9, 4.2)), _flat(Color(0.97, 0.94, 0.86), 0.6), Vector3(-5.0, 4.4, -2.25),
			Vector3.ZERO, _cutaway)
	for z: float in [-3.8, -0.7]:
		_mesh(_cylinder(0.02, 1.4, 4), _flat(Color(0.15, 0.15, 0.15), 0.5), Vector3(-5.0, 5.55, z),
				Vector3.ZERO, _cutaway)
	var parts := _label("PARTS", 110, GATE_RED)
	parts.position = Vector3(-4.95, 4.4, -2.25)
	parts.rotation.y = PI * 0.5 # Faces +X, the bay.
	_cutaway.add_child(parts)
	# A big extractor fan in the left wall.
	var fan_at := Vector3(SHED.position.x + 0.05, 4.2, 4.5)
	var housing := _mesh(_torus(0.9, 1.05), _flat(STEEL, 0.5), fan_at, Vector3(0, 0, PI * 0.5), _cutaway)
	housing.scale = Vector3(1.0, 0.4, 1.0)
	_fan = Node3D.new()
	_fan.position = fan_at + Vector3(0.1, 0, 0)
	_cutaway.add_child(_fan)
	_mesh(_sphere(0.15), _flat(Color(0.2, 0.2, 0.22), 0.5), Vector3.ZERO, Vector3.ZERO, _fan)
	for i in 4:
		_mesh(_box(Vector3(0.04, 0.8, 0.28)), _flat(Color(0.6, 0.62, 0.64), 0.4),
				Vector3(0, 0.45, 0).rotated(Vector3.RIGHT, i * PI * 0.5), Vector3(i * PI * 0.5, 0.35, 0), _fan)
	# An engine block on a stand, waiting for a vehicle.
	_solid(Vector3(1.0, 0.9, 0.7), _flat(Color(0.35, 0.36, 0.38), 0.5), Vector3(-12.2, 0.45, SHED.end.y - 2.5))
	_mesh(_box(Vector3(0.9, 0.2, 0.5)), _flat(Color(0.2, 0.2, 0.22), 0.5), Vector3(-12.2, 1.0, SHED.end.y - 2.5))


## Specks of dust drifting in the shed's lamp light.
func _build_dust() -> void:
	var dust := GPUParticles3D.new()
	dust.name = "Dust"
	dust.amount = 160
	dust.lifetime = 14.0
	dust.preprocess = 14.0
	dust.visibility_aabb = AABB(Vector3(-13, -3, -9), Vector3(26, 6, 18))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(SHED.size.x * 0.5, 2.2, SHED.size.y * 0.5)
	process.gravity = Vector3(0, -0.01, 0)
	process.direction = Vector3(1, 0.2, 0)
	process.spread = 180.0
	process.initial_velocity_min = 0.02
	process.initial_velocity_max = 0.08
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.4
	process.turbulence_noise_speed_random = 0.2
	var fade := Gradient.new() # In, glint, out.
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.add_point(0.2, Color(1, 1, 1, 1))
	fade.add_point(0.8, Color(1, 1, 1, 1))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	dust.process_material = process
	var speck := QuadMesh.new()
	speck.size = Vector2(0.025, 0.025)
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	look.vertex_color_use_as_albedo = true
	look.albedo_color = Color(1, 0.9, 0.7, 0.5)
	speck.material = look
	dust.draw_pass_1 = speck
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var middle := SHED.get_center()
	dust.position = Vector3(middle.x, 2.6, middle.y)
	_cutaway.add_child(dust)


## A round wall clock facing -Z, its hands set in _process().
func _build_clock(at: Vector3) -> void:
	_mesh(_cylinder(0.55, 0.08, 24), _flat(Color(0.95, 0.94, 0.9), 0.6), at, Vector3(PI * 0.5, 0, 0))
	_mesh(_torus(0.52, 0.62), _flat(Color(0.15, 0.15, 0.16), 0.5), at, Vector3(PI * 0.5, 0, 0))
	for i in 12:
		var tick := Vector3(0, 0.44, 0).rotated(Vector3.BACK, TAU * i / 12.0)
		_mesh(_box(Vector3(0.04, 0.1 if i % 3 == 0 else 0.05, 0.02)), _flat(Color(0.15, 0.15, 0.16), 0.5),
				at + tick + Vector3(0, 0, -0.05), Vector3(0, 0, TAU * i / 12.0))
	for length: float in [0.26, 0.4]:
		var hand := Node3D.new()
		hand.position = at + Vector3(0, 0, -0.07 - length * 0.03)
		add_child(hand)
		_mesh(_box(Vector3(0.05, length, 0.02)), _flat(Color(0.12, 0.12, 0.13), 0.5), Vector3(0, length * 0.5, 0),
				Vector3.ZERO, hand)
		_clock_hands.append(hand)


func _hanging_lamp(at: Vector3, with_light: bool) -> void:
	_mesh(_cylinder(0.02, 1.2, 4), _flat(Color(0.15, 0.15, 0.15), 0.5), at + Vector3(0, -0.6, 0))
	var shade := CylinderMesh.new()
	shade.top_radius = 0.12
	shade.bottom_radius = 0.45
	shade.height = 0.3
	shade.radial_segments = 12
	_mesh(shade, _flat(Color(0.2, 0.42, 0.3), 0.4), at + Vector3(0, -1.3, 0))
	var bulb := _mesh(_sphere(0.14), _glow(Color(1, 0.88, 0.6), 4.0), at + Vector3(0, -1.45, 0))
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if with_light:
		var light := OmniLight3D.new()
		light.light_color = Color(1, 0.9, 0.72)
		light.light_energy = 2.4
		light.omni_range = 13.0
		light.position = at + Vector3(0, -1.7, 0)
		add_child(light)


# --- Fence and gate -----------------------------------------------------------

func _build_fence() -> void:
	var a := AREA.position
	var b := AREA.end
	# Front (with the gate gap), back, left, right.
	_fence_run(Vector2(a.x, a.y), Vector2(-GATE_HALF_WIDTH - 0.6, a.y))
	_fence_run(Vector2(GATE_HALF_WIDTH + 0.6, a.y), Vector2(b.x, a.y))
	_fence_run(Vector2(a.x, b.y), Vector2(b.x, b.y))
	_fence_run(Vector2(a.x, a.y), Vector2(a.x, b.y))
	_fence_run(Vector2(b.x, a.y), Vector2(b.x, b.y))


## A straight run of fence from `from` to `to` (world x, z): sheets of
## corrugated metal on wooden posts, one solid wall for collisions.
func _fence_run(from: Vector2, to: Vector2) -> void:
	var length := from.distance_to(to)
	var along := (to - from).normalized()
	var sheets := maxi(int(ceil(length / 3.6)), 1)
	var sheet_length := length / sheets
	var yaw := atan2(-along.y, along.x) # Turns +X onto the run.
	for i in sheets:
		var mid := from + along * sheet_length * (i + 0.5)
		var height := FENCE_HEIGHT + _rng.randf_range(-0.25, 0.15)
		var color: Color = SHEET_COLORS[_rng.randi() % SHEET_COLORS.size()]
		var sheet := _mesh(_box(Vector3(sheet_length + 0.05, height, 0.06)), _sheet(color, _rng.randf_range(0.2, 0.6)),
				Vector3(mid.x, height * 0.5, mid.y))
		sheet.rotation.y = yaw
		var post_at := from + along * sheet_length * i
		_mesh(_box(Vector3(0.18, FENCE_HEIGHT + 0.3, 0.18)), _flat(WOOD.darkened(0.2), 0.9),
				Vector3(post_at.x, (FENCE_HEIGHT + 0.3) * 0.5, post_at.y))
	_mesh(_box(Vector3(0.18, FENCE_HEIGHT + 0.3, 0.18)), _flat(WOOD.darkened(0.2), 0.9),
			Vector3(to.x, (FENCE_HEIGHT + 0.3) * 0.5, to.y))
	var middle := (from + to) * 0.5
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(length, FENCE_HEIGHT + 0.4, 0.3)
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	body.position = Vector3(middle.x, (FENCE_HEIGHT + 0.4) * 0.5, middle.y)
	body.rotation.y = yaw


func _build_gate() -> void:
	var z := AREA.position.y
	var post_x := GATE_HALF_WIDTH + 0.6
	for side: float in [-1.0, 1.0]:
		_solid(Vector3(0.9, 7.6, 0.9), _flat(GATE_RED, 0.5), Vector3(side * post_x, 3.8, z))
		_mesh(_box(Vector3(1.2, 0.3, 1.2)), _flat(STEEL, 0.6), Vector3(side * post_x, 7.75, z))
		# A big tyre leaning against each post, for luck.
		var tyre := _mesh(_torus(0.45, 0.85), _flat(Color(0.1, 0.1, 0.11), 0.85),
				Vector3(side * (post_x + 1.2), 0.95, z - 0.55))
		tyre.rotation = Vector3(PI * 0.5 - 0.2, 0, PI * 0.5)
	# The sign across the top, readable from outside and from inside.
	_mesh(_box(Vector3(post_x * 2.0 + 0.9, 1.9, 0.4)), _flat(Color(0.97, 0.94, 0.86), 0.6), Vector3(0, 6.5, z))
	_mesh(_box(Vector3(post_x * 2.0 + 0.9, 0.25, 0.5)), _flat(GATE_RED, 0.5), Vector3(0, 7.55, z))
	_mesh(_box(Vector3(post_x * 2.0 + 0.9, 0.25, 0.5)), _flat(GATE_RED, 0.5), Vector3(0, 5.45, z))
	for face: float in [-1.0, 1.0]:
		var title := _label("BOLT BUDDIES", 230, Color(0.78, 0.18, 0.1))
		title.position = Vector3(0, 6.75, z + face * 0.22)
		title.rotation.y = 0.0 if face > 0.0 else PI
		add_child(title)
		var under := _label("GARAGE  &  SALVAGE", 90, Color(0.25, 0.2, 0.15))
		under.position = Vector3(0, 5.95, z + face * 0.22)
		under.rotation.y = 0.0 if face > 0.0 else PI
		add_child(under)
	# Light bulbs along the top of the sign.
	for i in 13:
		var bulb := _mesh(_sphere(0.12), _glow(Color(1, 0.85, 0.45), 3.0),
				Vector3(-post_x + i * post_x * 2.0 / 12.0, 7.8, z))
		bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Lamp posts just inside the gate.
	for side: float in [-1.0, 1.0]:
		_lamp_post(Vector3(side * (post_x + 2.5), 0, z + 2.5))


func _lamp_post(at: Vector3) -> void:
	_solid(Vector3(0.16, 4.5, 0.16), _flat(STEEL, 0.5), at + Vector3(0, 2.25, 0))
	_mesh(_box(Vector3(0.7, 0.18, 0.4)), _flat(STEEL, 0.5), at + Vector3(0, 4.55, 0))
	var bulb := _mesh(_sphere(0.16), _glow(Color(1, 0.9, 0.65), 3.0), at + Vector3(0, 4.38, 0))
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := OmniLight3D.new()
	light.light_color = Color(1, 0.88, 0.65)
	light.light_energy = 1.0
	light.omni_range = 8.0
	light.position = at + Vector3(0, 4.1, 0)
	add_child(light)


# --- The market ---------------------------------------------------------------

func _build_market() -> void:
	# Poles at both ends and between the counters, with strings of flags.
	var x := MARKET_SPOTS[0].x + 1.6
	var poles: Array[Vector3] = []
	poles.append(Vector3(x, 0, MARKET_SPOTS[0].z - 3.2))
	for i in MARKET_SPOTS.size() - 1:
		poles.append(Vector3(x, 0, (MARKET_SPOTS[i].z + MARKET_SPOTS[i + 1].z) * 0.5))
	poles.append(Vector3(x, 0, MARKET_SPOTS[-1].z + 3.2))
	for pole in poles:
		_solid(Vector3(0.14, 4.2, 0.14), _flat(WOOD, 0.9), pole + Vector3(0, 2.1, 0))
	for i in poles.size() - 1:
		_flag_string(poles[i] + Vector3(0, 4.0, 0), poles[i + 1] + Vector3(0, 4.0, 0))
	# One across the yard too, from the market to the shed.
	_flag_string(poles[0] + Vector3(0, 4.0, 0), Vector3(SHED.end.x, SHED_HEIGHT - 0.6, SHED.position.y))
	# A sign over the market.
	var market := _label("MARKET", 90, Color(0.25, 0.2, 0.15))
	var middle: Vector3 = (MARKET_SPOTS[0] + MARKET_SPOTS[-1]) * 0.5
	var board := _mesh(_box(Vector3(0.1, 0.9, 3.6)), _flat(Color(0.97, 0.94, 0.86), 0.6),
			Vector3(x + 0.6, 5.0, middle.z))
	board.name = "MarketSign"
	_solid(Vector3(0.14, 5.5, 0.14), _flat(WOOD, 0.9), Vector3(x + 0.6, 2.75, middle.z - 1.6))
	_solid(Vector3(0.14, 5.5, 0.14), _flat(WOOD, 0.9), Vector3(x + 0.6, 2.75, middle.z + 1.6))
	market.position = Vector3(x + 0.53, 5.0, middle.z)
	market.rotation.y = -PI * 0.5 # Faces -X, towards the shed.
	add_child(market)


## Little triangle flags hanging on a sagging string from `a` to `b`.
func _flag_string(a: Vector3, b: Vector3) -> void:
	var length := a.distance_to(b)
	var count := maxi(int(length / 0.7), 2)
	var sag := minf(length * 0.08, 0.8)
	var flat := (b - a)
	var yaw := atan2(-flat.z, flat.x) if Vector2(flat.x, flat.z).length() > 0.01 else 0.0
	var line_points := []
	for i in count + 1:
		var f := float(i) / count
		line_points.append(a.lerp(b, f) + Vector3.DOWN * sag * 4.0 * f * (1.0 - f))
	for i in count:
		var p: Vector3 = line_points[i]
		var q: Vector3 = line_points[i + 1]
		var piece := _mesh(_box(Vector3(p.distance_to(q), 0.025, 0.025)), _flat(Color(0.2, 0.2, 0.2), 0.8),
				(p + q) * 0.5)
		piece.look_at((p + q) * 0.5 + (q - p).cross(Vector3.UP).normalized(), Vector3.UP)
		var flag_mesh := CylinderMesh.new()
		flag_mesh.top_radius = 0.22
		flag_mesh.bottom_radius = 0.0
		flag_mesh.height = 0.4
		flag_mesh.radial_segments = 3
		flag_mesh.rings = 1
		var flag := _mesh(flag_mesh, _flat(FLAG_COLORS[i % FLAG_COLORS.size()], 0.8),
				(p + q) * 0.5 + Vector3.DOWN * 0.2)
		flag.rotation.y = yaw
		flag.scale = Vector3(1.0, 1.0, 0.12)
		flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_bunting.append(flag)


# --- Junk around the edges ----------------------------------------------------

func _build_junk() -> void:
	for spot in [Vector3(-22, 0, -11), Vector3(-25.5, 0, -6), Vector3(-17.5, 0, -13.5),
			Vector3(25, 0, 18.5), Vector3(13, 0, -14.2), Vector3(-25, 0, 18)]:
		_tyre_stack(spot, _rng.randi_range(2, 5))
	for spot in [Vector3(-21, 0, 2), Vector3(-24.5, 0, 10), Vector3(25.5, 0, -12.5), Vector3(4, 0, 19.5),
			Vector3(13, 0, 19.5)]:
		_barrels(spot)
	_scrap_pile(Vector3(-20, 0, 15), 3.0)
	_scrap_pile(Vector3(-4, 0, 17.5), 2.2)
	_scrap_pile(Vector3(25, 0, 13.5), 1.6)
	for spot in [Vector3(-24, 0, -1), Vector3(9, 0, 19.5)]:
		_crate_stack(spot)
	# A flag pole in the corner by the gate, with the crew's colours.
	_solid(Vector3(0.14, 8.0, 0.14), _flat(Color(0.85, 0.85, 0.88), 0.3), Vector3(-25.5, 4.0, -13.5))
	_flag_pivot = Node3D.new() # The flag swings about the pole.
	_flag_pivot.position = Vector3(-25.5, 7.3, -13.5)
	add_child(_flag_pivot)
	var flag := _mesh(_box(Vector3(2.0, 1.2, 0.04)), _flat(Color(0.95, 0.55, 0.12), 0.8), Vector3(1.05, 0, 0),
			Vector3.ZERO, _flag_pivot)
	flag.name = "Flag"
	var bolt := _label("B", 120, Color(0.2, 0.15, 0.1))
	bolt.position = Vector3(1.05, 0, -0.03)
	bolt.rotation.y = PI
	_flag_pivot.add_child(bolt)


func _tyre_stack(at: Vector3, count: int) -> void:
	for i in count:
		var tyre := _mesh(_torus(0.32, 0.62), _flat(Color(0.1, 0.1, 0.11), 0.85),
				at + Vector3(_rng.randf_range(-0.08, 0.08), 0.15 + i * 0.3, _rng.randf_range(-0.08, 0.08)))
		tyre.rotation.y = _rng.randf() * TAU
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.62
	cylinder.height = count * 0.3
	shape.shape = cylinder
	body.add_child(shape)
	add_child(body)
	body.position = at + Vector3(0, count * 0.15, 0)


func _barrels(at: Vector3) -> void:
	var colors := [Color(0.2, 0.4, 0.75), Color(0.8, 0.2, 0.15), Color(0.9, 0.7, 0.15), Color(0.3, 0.55, 0.3)]
	for i in _rng.randi_range(2, 4):
		var offset := Vector3(_rng.randf_range(-0.9, 0.9), 0, _rng.randf_range(-0.9, 0.9))
		if i == 0:
			offset = Vector3.ZERO
		var color: Color = colors[_rng.randi() % colors.size()]
		var tipped := i == 3
		var barrel := _solid_cylinder(0.33, 0.95, _flat(color, 0.5),
				at + offset + Vector3(0, 0.33 if tipped else 0.475, 0))
		if tipped:
			barrel.rotation = Vector3(PI * 0.5, _rng.randf() * TAU, 0)
		for ring_y: float in [-0.3, 0.3]:
			var ring := _mesh(_cylinder(0.345, 0.05, 16), _flat(color.darkened(0.3), 0.5), Vector3(0, ring_y, 0))
			remove_child(ring)
			barrel.add_child(ring)


func _scrap_pile(at: Vector3, size: float) -> void:
	var rust := [Color(0.5, 0.3, 0.18), Color(0.42, 0.4, 0.38), Color(0.55, 0.4, 0.25), Color(0.35, 0.36, 0.4)]
	for i in int(size * 7):
		var piece_size := Vector3(_rng.randf_range(0.3, 1.4), _rng.randf_range(0.08, 0.6), _rng.randf_range(0.3, 1.2))
		var r := _rng.randf() * size
		var angle := _rng.randf() * TAU
		var height := (1.0 - r / size) * size * 0.55
		var piece := _mesh(_box(piece_size), _flat(rust[_rng.randi() % rust.size()], 0.85),
				at + Vector3(cos(angle) * r, height + piece_size.y * 0.3, sin(angle) * r))
		piece.rotation = Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf() * TAU, _rng.randf_range(-0.6, 0.6))
	# An old wheel sticking out of the top.
	var wheel := _mesh(_torus(0.25, 0.5), _flat(Color(0.1, 0.1, 0.11), 0.85), at + Vector3(0.2, size * 0.6, 0))
	wheel.rotation = Vector3(0.4, 0.3, PI * 0.5)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = size * 0.8
	cylinder.height = size * 0.6
	shape.shape = cylinder
	body.add_child(shape)
	add_child(body)
	body.position = at + Vector3(0, size * 0.3, 0)


func _crate_stack(at: Vector3) -> void:
	var color := Color(0.62, 0.48, 0.3)
	_solid(Vector3(1.2, 1.2, 1.2), _flat(color, 0.9), at + Vector3(0, 0.6, 0))
	_solid(Vector3(1.2, 1.2, 1.2), _flat(color.darkened(0.08), 0.9), at + Vector3(1.3, 0.6, 0.1),
			Vector3(0, 0.15, 0))
	_solid(Vector3(1.1, 1.1, 1.1), _flat(color.lightened(0.05), 0.9), at + Vector3(0.6, 1.75, 0.05),
			Vector3(0, -0.3, 0))


# --- The practice ramp ---------------------------------------------------------

## A wooden ramp on steel legs, with hazard paint at the bottom edge.
func _build_ramp() -> void:
	var size := Vector3(4, 0.4, 8)
	var ramp := _solid(size, _flat(Color(0.62, 0.46, 0.3), 0.9), RAMP_SPOT, Vector3(deg_to_rad(RAMP_TILT), 0, 0))
	ramp.name = "PracticeRamp"
	# Planks: dark gaps across the top.
	for i in 11:
		_mesh(_box(Vector3(size.x, 0.02, 0.05)), _flat(Color(0.3, 0.2, 0.12), 0.9),
				Vector3(0, size.y * 0.5 + 0.005, -size.z * 0.5 + 0.7 + i * 0.66), Vector3.ZERO, ramp)
	# Steel rails along the sides.
	for side: float in [-1.0, 1.0]:
		_mesh(_box(Vector3(0.12, 0.5, size.z)), _flat(STEEL, 0.5), Vector3(side * (size.x * 0.5 + 0.06), 0, 0),
				Vector3.ZERO, ramp)
	# Hazard stripes at the top lip, where it drops off.
	for i in 8:
		_mesh(_box(Vector3(0.5, 0.02, 0.35)), _flat(PAINT if i % 2 == 0 else Color(0.1, 0.1, 0.1), 0.6),
				Vector3(-size.x * 0.5 + 0.25 + i * 0.5, size.y * 0.5 + 0.012, -size.z * 0.5 + 0.2), Vector3.ZERO, ramp)
	# Legs under the high end, down to the floor.
	var top := ramp.transform * Vector3(0, -size.y * 0.5, -size.z * 0.5 + 0.4)
	for side: float in [-1.0, 1.0]:
		_mesh(_box(Vector3(0.18, top.y, 0.18)), _flat(STEEL, 0.5),
				Vector3(RAMP_SPOT.x + side * (size.x * 0.5 - 0.3), top.y * 0.5, top.z))
	_mesh(_box(Vector3(size.x - 0.4, 0.12, 0.12)), _flat(STEEL, 0.5),
			Vector3(RAMP_SPOT.x, top.y * 0.5, top.z))


# --- Building blocks ----------------------------------------------------------

func _mesh(mesh: Mesh, material: Material, at: Vector3, rotation_ := Vector3.ZERO,
		parent: Node = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	node.rotation = rotation_
	(parent if parent else self).add_child(node)
	return node


## A box you can't walk through (a mesh with a StaticBody3D).
func _solid(size: Vector3, material: Material, at: Vector3, rotation_ := Vector3.ZERO,
		parent: Node = null) -> MeshInstance3D:
	var node := _mesh(_box(size), material, at, rotation_, parent)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	node.add_child(body)
	return node


func _solid_cylinder(radius: float, height: float, material: Material, at: Vector3) -> MeshInstance3D:
	var node := _mesh(_cylinder(radius, height, 16), material, at)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = height
	shape.shape = cylinder
	body.add_child(shape)
	node.add_child(body)
	return node


func _flat(color: Color, roughness: float) -> StandardMaterial3D:
	var key := "flat%s%s" % [color, roughness]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = roughness
		if color.a < 1.0:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_materials[key] = material
	return _materials[key]


func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var key := "glow%s%s" % [color, energy]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = energy
		_materials[key] = material
	return _materials[key]


func _sheet(color: Color, rustiness: float) -> ShaderMaterial:
	var key := "sheet%s%s" % [color, snappedf(rustiness, 0.1)]
	if not _materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/corrugated.gdshader")
		material.set_shader_parameter("color", color)
		material.set_shader_parameter("rustiness", snappedf(rustiness, 0.1))
		_materials[key] = material
	return _materials[key]


static func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


static func _cylinder(radius: float, height: float, segments := 12) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	return mesh


static func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	return mesh


static func _torus(inner: float, outer: float) -> TorusMesh:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 16
	mesh.ring_segments = 8
	return mesh


static func _label(text: String, size: int, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.modulate = color
	label.outline_size = 0
	label.pixel_size = 0.01
	label.double_sided = false
	return label
