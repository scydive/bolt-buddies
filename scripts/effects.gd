class_name Effects
## One-shot visual effects: sparks, puffs, splashes, confetti, plus the wheel
## dust and booster trail emitters.
##
## Effects are only for show. Every machine makes its own when it learns that
## something happened (a crash, a fall, a clear), so they cost no network traffic.
## They use CPUParticles3D, which works with every renderer.

const SPARK_COLOR := Color(1.0, 0.75, 0.3)
const DUST_COLOR := Color(0.85, 0.8, 0.68)


## A burst of hot sparks flying out along `direction` (world space).
static func sparks(at: Vector3, direction: Vector3, strength := 1.0) -> void:
	var p := _burst(at, int(24 * strength) + 8, 0.5)
	p.direction = direction.normalized() if direction.length() > 0.01 else Vector3.UP
	p.spread = 60.0
	p.initial_velocity_min = 4.0 * strength
	p.initial_velocity_max = 10.0 * strength
	p.gravity = Vector3(0, -14, 0)
	p.scale_amount_min = 0.04
	p.scale_amount_max = 0.08
	p.mesh = _quad_mesh(_glow_material(SPARK_COLOR, 4.0, true))
	p.color_ramp = _fade(SPARK_COLOR, Color(1.0, 0.3, 0.1, 0.0))


## A soft puff of dust (chunk breaks, hard landings).
static func puff(at: Vector3, color := DUST_COLOR, size := 1.0) -> void:
	var p := _burst(at, 10, 0.9)
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 1.0 * size
	p.initial_velocity_max = 3.0 * size
	p.damping_min = 3.0
	p.damping_max = 5.0
	p.gravity = Vector3(0, 0.5, 0)
	p.scale_amount_min = 0.4 * size
	p.scale_amount_max = 0.8 * size
	p.mesh = _sphere_mesh(_soft_material())
	p.color_ramp = _fade(color, Color(color, 0.0))
	p.scale_amount_curve = _grow()


## Water splash where something fell in.
static func splash(at: Vector3) -> void:
	var p := _burst(at, 40, 1.4)
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 6.0
	p.initial_velocity_max = 12.0
	p.gravity = Vector3(0, -12, 0)
	p.scale_amount_min = 0.2
	p.scale_amount_max = 0.45
	p.mesh = _sphere_mesh(_soft_material())
	var water := Color(0.75, 0.88, 1.0)
	p.color_ramp = _fade(water, Color(water, 0.0))


## Party time: a fountain of colourful confetti.
static func confetti(at: Vector3) -> void:
	var p := _burst(at, 160, 3.5)
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 9.0
	p.initial_velocity_max = 16.0
	p.gravity = Vector3(0, -5, 0)
	p.damping_min = 1.0
	p.damping_max = 2.0
	p.angular_velocity_min = -400.0
	p.angular_velocity_max = 400.0
	p.particle_flag_rotate_y = true
	p.scale_amount_min = 0.12
	p.scale_amount_max = 0.2
	p.mesh = _quad_mesh(_vertex_color_material())
	p.color_initial_ramp = _rainbow()
	p.explosiveness = 0.85


## Dust kicked up by a wheel. Add it under the vehicle; turn `emitting` on while
## the wheel rolls on the ground.
static func wheel_dust() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 24
	p.lifetime = 0.8
	p.emitting = false
	p.local_coords = false # Stays behind in the world while the vehicle moves on.
	p.direction = Vector3.UP
	p.spread = 45.0
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.5
	p.damping_min = 2.0
	p.damping_max = 3.0
	p.gravity = Vector3(0, 0.3, 0)
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.45
	p.mesh = _sphere_mesh(_soft_material())
	p.color_ramp = _fade(Color(DUST_COLOR, 0.6), Color(DUST_COLOR, 0.0))
	p.scale_amount_curve = _grow()
	return p


## Fire and smoke streaming out of a booster's nozzle (along its -Z).
static func booster_trail() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 40
	p.lifetime = 0.45
	p.emitting = false
	p.local_coords = false
	p.direction = Vector3.FORWARD # Out of the nozzle (-Z).
	p.spread = 8.0
	p.initial_velocity_min = 6.0
	p.initial_velocity_max = 9.0
	p.damping_min = 4.0
	p.damping_max = 6.0
	p.gravity = Vector3(0, 1.5, 0)
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.4
	p.mesh = _sphere_mesh(_glow_material(Color.WHITE, 2.5))
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.85, 0.4))
	ramp.set_color(1, Color(0.3, 0.3, 0.3, 0.0))
	ramp.add_point(0.35, Color(1.0, 0.4, 0.1, 0.9))
	p.color_ramp = ramp
	p.scale_amount_curve = _grow()
	return p


# --- Helpers -------------------------------------------------------------------

## A one-shot emitter at `at`, freed when it's done.
static func _burst(at: Vector3, amount: int, lifetime: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = false
	var tree := Engine.get_main_loop() as SceneTree
	tree.current_scene.add_child(p)
	p.global_position = at
	p.emitting = true
	tree.create_timer(lifetime + 0.2).timeout.connect(p.queue_free)
	return p


static func _fade(from: Color, to: Color) -> Gradient:
	var gradient := Gradient.new()
	gradient.set_color(0, from)
	gradient.set_color(1, to)
	return gradient


## Particles that start small and puff up.
static func _grow() -> Curve:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.4))
	curve.add_point(Vector2(1.0, 1.0))
	return curve


static func _rainbow() -> Gradient:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 0.3, 0.35))
	gradient.set_color(1, Color(0.6, 0.35, 1.0))
	gradient.add_point(0.25, Color(1.0, 0.85, 0.2))
	gradient.add_point(0.5, Color(0.3, 0.9, 0.4))
	gradient.add_point(0.75, Color(0.3, 0.7, 1.0))
	return gradient


static func _quad_mesh(material: Material) -> QuadMesh:
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	mesh.material = material
	return mesh


static func _sphere_mesh(material: Material) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 8
	mesh.rings = 4
	mesh.material = material
	return mesh


## Unshaded and extra bright (the glow effect picks up colours over 1), takes
## the particle colour (and its fade). `billboard`: always face the camera.
static func _glow_material(color: Color, energy: float, billboard := false) -> StandardMaterial3D:
	var material := _vertex_color_material()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Only the colour gets brighter: alpha over 1 breaks the see-through blending.
	material.albedo_color = Color(color.r * energy, color.g * energy, color.b * energy, 1.0)
	if billboard:
		material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	return material


static func _soft_material() -> StandardMaterial3D:
	var material := _vertex_color_material()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material


static func _vertex_color_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
