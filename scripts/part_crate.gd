class_name PartCrate
extends StaticBody3D
## A crate of spare parts out on the route, or a toolbox.
##
## Spare parts: a crate holds a fixed set of parts (`contents`). Walk up, pick
## one with Q and take it with E. Once a crate is empty, it's empty. It can hold
## parts the crew hasn't unlocked yet: those are finds, and may be placed anyway
## (see Progress.grant_field_part()).
##
## Toolbox (`repairs` > 0): E repairs every dent of the vehicle, if it's parked
## close by. Parts that broke off completely need replacing from a crate.
##
## The host decides who gets what and tells everyone the counts. When the level
## starts over (Drive again), every crate is full again.

## The parts in the crate, one entry per part (Parts.Type values).
@export var contents := PackedInt32Array()
## Above 0, this is a toolbox with this many repairs instead.
@export var repairs := 0

## How close a player must be to use it, and the vehicle to be repaired (m).
const REACH := 2.4
const REPAIR_REACH := 9.0

## How many of each part type are left: type -> count.
var left := {}
var repairs_left := 0

var _choice := 0
var _prompt: Label3D
var _sign: Label3D
var _preview_holder: Node3D
var _preview_type := -1


func _ready() -> void:
	add_to_group("part_crates")
	_refill()
	collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.4, 1.0, 1.0)
	shape.shape = box
	shape.position = Vector3.UP * 0.5
	add_child(shape)
	add_child(_build_look())

	_sign = Label3D.new()
	_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sign.font_size = 40
	_sign.outline_size = 10
	_sign.modulate = Color(1, 0.95, 0.75)
	_sign.position = Vector3.UP * 2.0
	add_child(_sign)
	_prompt = Label3D.new()
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.no_depth_test = true
	_prompt.font_size = 40
	_prompt.outline_size = 10
	_prompt.modulate = Color(1, 0.95, 0.6)
	_prompt.position = Vector3.UP * 2.6
	_prompt.visible = false
	add_child(_prompt)
	_preview_holder = Node3D.new()
	_preview_holder.position = Vector3.UP * 1.45
	_preview_holder.scale = Vector3.ONE * 0.55
	add_child(_preview_holder)

	Network.player_joined.connect(_on_player_joined)
	Progress.changed.connect(_refresh)
	_connect_level.call_deferred()
	_refresh()


func _process(delta: float) -> void:
	_preview_holder.rotate_y(delta)


func is_toolbox() -> bool:
	return repairs > 0


func can_reach(position_: Vector3) -> bool:
	return position_.distance_to(global_position) < REACH


## Part types still in the crate, in a fixed order.
func types_left() -> Array[int]:
	var types: Array[int] = []
	for type: int in left:
		if left[type] > 0:
			types.append(type)
	types.sort()
	return types


## The part E would take (or -1).
func chosen_type() -> int:
	var types := types_left()
	return types[_choice % types.size()] if not types.is_empty() else -1


func show_prompt(visible_: bool) -> void:
	# A toolbox's prompt depends on the vehicle's damage, so keep it fresh.
	if _prompt.visible != visible_ or (visible_ and is_toolbox()):
		_prompt.visible = visible_
		_refresh()


## Q: pick the next part type.
func next_choice() -> void:
	_choice += 1
	_refresh()


## E: take the chosen part, or repair the vehicle.
func use() -> void:
	if is_toolbox():
		if multiplayer.is_server():
			_try_repair()
		else:
			_rpc_request_repair.rpc_id(1)
		return
	var type := chosen_type()
	if type < 0:
		return
	if multiplayer.is_server():
		_try_take(multiplayer.get_unique_id(), type)
	else:
		_rpc_request_take.rpc_id(1, type)


# --- Host ----------------------------------------------------------------------

func _try_take(peer_id: int, type: int) -> void:
	var player := _player(peer_id)
	if player == null or not can_reach(player.global_position) or left.get(type, 0) <= 0:
		return
	left[type] -= 1
	_rpc_counts.rpc(_counts_list(), repairs_left)
	Progress.grant_field_part(peer_id, type)
	if peer_id == multiplayer.get_unique_id():
		_rpc_given(type)
	else:
		_rpc_given.rpc_id(peer_id, type)


func _try_repair() -> void:
	# Everything parked close by gets fixed (the vehicle and the trailer), for one use.
	var fixing: Array[Vehicle] = []
	for vehicle: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if vehicle.is_damaged() and vehicle.global_position.distance_to(global_position) <= REPAIR_REACH:
			fixing.append(vehicle)
	if repairs_left <= 0 or fixing.is_empty():
		return
	repairs_left -= 1
	for vehicle in fixing:
		vehicle.repair()
	_rpc_counts.rpc(_counts_list(), repairs_left)
	_rpc_repaired.rpc()


func _on_player_joined(peer_id: int) -> void:
	if multiplayer.is_server() and peer_id != multiplayer.get_unique_id():
		_rpc_counts.rpc_id(peer_id, _counts_list(), repairs_left)


# --- Every machine ----------------------------------------------------------------

func _connect_level() -> void:
	var level := get_tree().get_first_node_in_group("levels") as Level
	if level:
		level.restarted.connect(func() -> void: _refill(); _refresh())


func _refill() -> void:
	left.clear()
	for type: int in contents:
		left[type] = left.get(type, 0) + 1
	repairs_left = repairs


func _counts_list() -> Array:
	var list := []
	for type: int in left:
		list.append([type, left[type]])
	return list


func _refresh() -> void:
	if is_toolbox():
		_sign.text = "TOOLBOX\n%d repair%s left" % [repairs_left, "" if repairs_left == 1 else "s"]
		var vehicle := Vehicle.main(get_tree())
		if repairs_left <= 0:
			_prompt.text = "Toolbox (empty)"
		elif vehicle and not vehicle.is_damaged():
			_prompt.text = "Toolbox: the vehicle isn't damaged"
		else:
			_prompt.text = "[E] Repair the vehicle (park it close by)"
		_set_preview(-1)
		return
	var lines: Array[String] = []
	for type in types_left():
		lines.append("%d %s" % [left[type], Parts.NAMES[type]])
	_sign.text = "SPARE PARTS\n" + ("\n".join(lines) if not lines.is_empty() else "(empty)")
	var type := chosen_type()
	if type < 0:
		_prompt.text = "Empty!"
	else:
		_prompt.text = "[E] Take %s%s" % [Parts.NAMES[type],
				"   [Q] next" if types_left().size() > 1 else ""]
		if not Progress.is_unlocked(type):
			_prompt.text += "\n(not unlocked yet - a lucky find!)"
	_sign.visible = not _prompt.visible
	_set_preview(type if _prompt.visible else -1)


func _set_preview(type: int) -> void:
	if type == _preview_type:
		return
	_preview_type = type
	for child in _preview_holder.get_children():
		child.queue_free()
	if type >= 0:
		_preview_holder.add_child(Parts.build_preview(type))


func _player(peer_id: int) -> Node3D:
	var players := get_tree().current_scene.get_node_or_null("Players")
	return players.get_node_or_null(str(peer_id)) as Node3D if players else null


func _build_look() -> Node3D:
	var root := Node3D.new()
	var color := Color(0.85, 0.2, 0.18) if is_toolbox() else Color(0.6, 0.42, 0.25)
	var body := MeshInstance3D.new()
	body.mesh = Parts.block_mesh_of_one()
	body.scale = Vector3(1.4, 1.0, 1.0)
	body.position = Vector3.UP * 0.5
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	body.material_override = material
	root.add_child(body)
	# Bands (crate) or a handle (toolbox) so the two are easy to tell apart.
	var trim := StandardMaterial3D.new()
	trim.albedo_color = color.darkened(0.45) if not is_toolbox() else Color(0.2, 0.2, 0.22)
	if is_toolbox():
		var handle := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.2
		torus.outer_radius = 0.28
		handle.mesh = torus
		handle.material_override = trim
		handle.rotation_degrees = Vector3(90, 0, 0)
		handle.position = Vector3.UP * 1.0
		root.add_child(handle)
	else:
		for x: float in [-0.45, 0.45]:
			var band := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(0.12, 1.02, 1.02)
			band.mesh = box
			band.material_override = trim
			band.position = Vector3(x, 0.5, 0)
			root.add_child(band)
	return root


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_take(type: int) -> void:
	if multiplayer.is_server():
		_try_take(multiplayer.get_remote_sender_id(), type)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_repair() -> void:
	if multiplayer.is_server():
		_try_repair()


@rpc("authority", "call_local", "reliable")
func _rpc_counts(counts: Array, repairs_left_: int) -> void:
	left.clear()
	for entry: Array in counts:
		left[entry[0]] = entry[1]
	repairs_left = repairs_left_
	_refresh()


## To the player who took a part: it's in your hands now.
@rpc("authority", "call_remote", "reliable")
func _rpc_given(type: int) -> void:
	var player := _player(multiplayer.get_unique_id())
	if player and player.has_method("take_part"):
		player.take_part(type)
	Sfx.play("pop", global_position + Vector3.UP, -3.0, 0.9)


@rpc("authority", "call_local", "reliable")
func _rpc_repaired() -> void:
	Effects.confetti(global_position + Vector3.UP * 1.2)
	var vehicle := Vehicle.main(get_tree())
	if vehicle:
		Effects.puff(vehicle.frame_transform.origin + Vector3.UP, Color(1, 1, 1), 1.5)
		Sfx.play("clunk", vehicle.frame_transform.origin, 2.0, 0.8)
	Sfx.play_ui("chime", -6.0)
