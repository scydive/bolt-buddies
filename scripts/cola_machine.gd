class_name ColaMachine
extends HubStand
## The Bolt Cola machine at the back of the shed. Press E: a can clunks out
## of the slot and rolls onto the floor. Just for fun: cans are only for
## show (each machine simulates its own), and they go away after a while.
## Now and then it pays out a jackpot.
##
## HubYard builds the machine itself; this node sits at its foot, with the
## front towards -Z, and named "ColaMachine" so the RPCs find it everywhere.

const CAN_LIFETIME := 30.0
const MAX_CANS := 10
const COOLDOWN := 0.8
const JACKPOT_CHANCE := 0.08
const CAN_COLORS := [Color(0.85, 0.15, 0.12), Color(0.95, 0.75, 0.15), Color(0.25, 0.55, 0.9),
		Color(0.35, 0.75, 0.4)]

var _cans: Array[RigidBody3D] = []
var _ready_at := 0.0


func _ready() -> void:
	reach = 1.8
	_make_prompt("[E] Bolt Cola", Vector3(0, 2.6, -0.4))
	opened.connect(_on_used)


func _on_used() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now < _ready_at:
		return
	_ready_at = now + COOLDOWN
	var count := 4 if randf() < JACKPOT_CHANCE else 1
	_rpc_dispense.rpc(count, randi() % CAN_COLORS.size())


@rpc("any_peer", "call_local", "reliable")
func _rpc_dispense(count: int, color: int) -> void:
	count = clampi(count, 1, 4)
	Sfx.play("clunk", global_position + Vector3(0, 0.5, 0))
	for i in count:
		_drop_can(CAN_COLORS[(color + i) % CAN_COLORS.size()], i * 0.15)
	if count > 1:
		Sfx.play("cash", global_position + Vector3(0, 1.0, 0))


func _drop_can(color: Color, delay: float) -> void:
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	var can := RigidBody3D.new()
	can.mass = 0.4
	can.collision_layer = 16 # Loot: players and vehicles bump it, it bumps the world.
	can.collision_mask = 1 | 2 | 4 | 8 | 16
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.08
	cylinder.height = 0.24
	shape.shape = cylinder
	can.add_child(shape)
	var mesh := MeshInstance3D.new()
	var look := CylinderMesh.new()
	look.top_radius = 0.08
	look.bottom_radius = 0.08
	look.height = 0.24
	look.radial_segments = 10
	mesh.mesh = look
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.metallic = 0.6
	paint.roughness = 0.3
	mesh.material_override = paint
	can.add_child(mesh)
	get_tree().current_scene.add_child(can)
	# Out of the slot at the bottom of the front, rolling forward.
	can.global_position = global_transform * Vector3(randf_range(-0.2, 0.2), 0.35, -0.6)
	can.rotation = Vector3(PI * 0.5, randf() * TAU, 0) # On its side.
	can.linear_velocity = global_basis * Vector3(randf_range(-0.6, 0.6), 0.8, -2.2)
	can.angular_velocity = Vector3(randf_range(-3, 3), 0, 0)
	_cans.append(can)
	if _cans.size() > MAX_CANS:
		var oldest: RigidBody3D = _cans.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	get_tree().create_timer(CAN_LIFETIME).timeout.connect(func() -> void:
		if is_instance_valid(can):
			_cans.erase(can)
			can.queue_free())
	can.body_entered.connect(func(_body: Node) -> void:
		if can.linear_velocity.length() > 1.5:
			Sfx.play("tick", can.global_position, -10.0, 1.6))
	can.contact_monitor = true
	can.max_contacts_reported = 1


func _exit_tree() -> void:
	for can in _cans:
		if is_instance_valid(can):
			can.queue_free()
