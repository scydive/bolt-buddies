class_name Ropes
extends Node3D
## Every rope in the game (one node, "Ropes", in the main scene).
##
## A rope ties two ends together. An end is a thing plus a point on it: the
## vehicle, a piece of loot, a player, or a spot in the world (the ground, a
## ramp, a crate). It's slack up to its length and pulls when stretched, like a
## strap; stretch it too far and it snaps.
##
## Tying is two clicks with the rope tool: the first ties one end to what you
## clicked, and you hold the other end (so you can drag things around by hand);
## the second ties your end to what you click next.
##
## Who pulls what: everything is pulled by the machine that moves it.
## - The host moves the vehicle and loot, so it pulls those.
## - Each player moves their own character, so they pull themselves
##   (player_pull(), called by player.gd), using where the other end is on
##   their screen. So a rope can drag a teammate behind the car.
## The host decides which ropes exist (and when one snaps) and tells everyone;
## everyone draws them from where the ends are on their own screen.
##
## Winch: a rope tied to the vehicle close to a winch part goes onto its drum.
## While the driver holds the winch keys, the host makes every rope on the
## vehicle's winches shorter (or longer), and the rope pulls the rest.
##
## Ends are sent as [node path, point]: the point is in the thing's own space,
## or a world position when the path is "" (the world).

## A new rope's longest length (while you walk off holding the end) and the
## shortest it gets when tied (m).
const MAX_LENGTH := 15.0
const MIN_LENGTH := 1.0
## Tied ropes get this much slack beyond the distance between the ends (m).
const SLACK := 0.3
## Stretched this far beyond its length, a rope snaps (m).
const SNAP_STRETCH := 3.0
const MAX_ROPES := 24
## Where on a player a rope is tied (at the belly) and held (in the hand).
const PLAYER_POINT := Vector3(0, 1.0, 0)
const HAND_POINT := Vector3(0.35, 1.1, -0.3)
## For sharing the pull between a player and loot: a player "weighs" this (kg).
const PLAYER_MASS := 70.0
## A rope snaps when it pulls harder than this for a moment (N, smoothed over
## about a fifth of a second): a vehicle tied to the ground snaps it with the
## boosters on, but not with the engine alone. Short tugs (a bump, a jump) are fine.
const SNAP_TENSION := 6500.0
## A winch's rope is a steel cable: it holds twice as much (a load lurching
## over the edge of a ramp tugs hard for a moment).
const WINCH_SNAP_TENSION := 13000.0
## A player pulls things (the vehicle, heavy loot) at most this hard (N).
const PLAYER_PULL := 1500.0
## How firmly a stretched rope is pulled back to its length.
const STIFFNESS := 0.25
const MAX_CORRECTION_SPEED := 6.0
const ROPE_WIDTH := 0.08
const SEGMENTS := 14
## Tying to the vehicle this close to a winch's drum ties it to the drum (m).
const WINCH_SNAP := 0.9
## Towed loot (tied straight to the vehicle) counts as on board if it's at most
## this much further than the rope is long (m).
const TOWED_SLACK := 3.0
## A winch stops reeling in when its rope pulls harder than this (N), so it
## can't snap its own rope on a stuck load.
const WINCH_STALL_TENSION := 4000.0
## How often the host sends rope lengths while a winch turns (s).
const LENGTH_SYNC_INTERVAL := 0.1

## id -> {a: [path, point], b: [path, point], length: float, holder: peer id
## or 0}. While someone holds an end (holder), that end is their hand.
var ropes := {}
## Host: how hard each rope pulls (N, smoothed), for snapping.
var _tension := {}

var _next_id := 1
## Host: ropes whose length changed since we last sent lengths.
var _reeled := {}
var _length_sync_left := 0.0
var _mesh: ImmediateMesh
var _material: StandardMaterial3D


static func find(tree: SceneTree) -> Ropes:
	return tree.get_first_node_in_group("ropes") as Ropes


func _ready() -> void:
	add_to_group("ropes")
	_mesh = ImmediateMesh.new()
	var instance := MeshInstance3D.new()
	instance.mesh = _mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.extra_cull_margin = 16384.0 # The mesh moves around: never cull it.
	_material = StandardMaterial3D.new()
	# Unshaded: a strip this thin lying on things gets darkened to near black by
	# the ambient occlusion otherwise.
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = Tools.ROPE_COLOR.darkened(0.15)
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	instance.material_override = _material
	instance.top_level = true
	add_child(instance)
	Network.player_joined.connect(_on_player_joined)
	Network.player_left.connect(_on_player_left)


# --- Asked by the local player -----------------------------------------------------

## Tie the rope tool to `end` ([path, point], see the top): starts a rope, or
## ties the end we hold.
func request_tie(end: Array) -> void:
	if multiplayer.is_server():
		_try_tie(multiplayer.get_unique_id(), end)
	else:
		_rpc_request_tie.rpc_id(1, end)


## Untie the rope nearest to the line from `from` along `direction` (our aim),
## or let go of the end we hold.
func request_cut(from: Vector3, direction: Vector3) -> void:
	if multiplayer.is_server():
		_try_cut(multiplayer.get_unique_id(), from, direction)
	else:
		_rpc_request_cut.rpc_id(1, from, direction)


## Does this player hold the end of a rope?
func holding(peer_id: int) -> bool:
	for rope: Dictionary in ropes.values():
		if rope.holder == peer_id:
			return true
	return false


## Host: take every rope away (the level started over, or changed).
func clear_all() -> void:
	if multiplayer.is_server():
		_rpc_all_ropes.rpc([])
		_rpc_all_ropes([])


## How much a player's velocity should change this tick because of the ropes
## tied to them (they call this for themselves). Their own vehicle doesn't
## pull them while they ride it.
func player_pull(player: CharacterBody3D, riding: Vehicle) -> Vector3:
	var change := Vector3.ZERO
	var my_path := str(player.get_path())
	for rope: Dictionary in ropes.values():
		var mine: Array
		var other: Array
		if rope.a[0] == my_path:
			mine = rope.a
			other = rope.b
		elif rope.b[0] == my_path:
			mine = rope.b
			other = rope.a
		else:
			continue
		if other[0] == my_path:
			continue
		var other_node := _node(other[0])
		if riding and other_node == riding:
			continue
		var here := player.global_position + PLAYER_POINT
		var there := _end_position(other, false)
		var stretch: float = here.distance_to(there) - rope.length
		if stretch <= 0.0:
			continue
		var direction := (there - here).normalized()
		var share := 1.0 # Static things and the vehicle don't give way.
		if other_node is Loot and other_node.carrier_id == 0:
			share = other_node.mass / (other_node.mass + PLAYER_MASS)
		elif other_node is CharacterBody3D:
			share = 0.5 # Two players pull each other.
		var other_velocity := _end_velocity(other_node)
		var apart := (player.velocity - other_velocity).dot(-direction) # How fast we separate.
		var correction := minf(stretch * STIFFNESS / player.get_physics_process_delta_time(),
				MAX_CORRECTION_SPEED)
		change += direction * (maxf(apart, 0.0) + correction) * share
	return change


## Host: reel the ropes on `vehicle`'s winches in (amount < 0) or out (> 0) by
## `amount` metres.
func reel(vehicle: Vehicle, amount: float) -> void:
	var path := str(vehicle.get_path())
	for id: int in ropes:
		var rope: Dictionary = ropes[id]
		if rope.holder != 0:
			continue
		if not (rope.a[0] == path or rope.b[0] == path) or not _on_winch(rope):
			continue
		var length: float = rope.length
		if amount < 0.0 and _tension.get(id, 0.0) > WINCH_STALL_TENSION:
			continue # Stalled: too heavy, or stuck.
		if amount < 0.0: # Take up the slack first, so reeling in pulls right away.
			var distance := _end_position(rope.a, false).distance_to(_end_position(rope.b, false))
			length = minf(length, distance + 0.05)
		rope.length = clampf(length + amount, MIN_LENGTH, MAX_LENGTH)
		_reeled[id] = true


## Is one end of this rope on a vehicle's winch?
func _on_winch(rope: Dictionary) -> bool:
	for end: Array in [rope.a, rope.b]:
		var vehicle := _node(end[0]) as Vehicle
		if vehicle and vehicle.has_winch_at(end[1]):
			return true
	return false


## The loot tied by a rope straight to `vehicle`, and close behind it: it
## counts as on board (see LootManager.on_board()).
func towed_by(vehicle: Vehicle) -> Array[Loot]:
	var found: Array[Loot] = []
	var path := str(vehicle.get_path())
	for rope: Dictionary in ropes.values():
		if rope.holder != 0:
			continue
		var loot_end: Array
		if rope.a[0] == path:
			loot_end = rope.b
		elif rope.b[0] == path:
			loot_end = rope.a
		else:
			continue
		var loot := _node(loot_end[0]) as Loot
		if loot == null or loot.carrier_id != 0 or loot in found:
			continue
		var distance := _end_position(rope.a, false).distance_to(_end_position(rope.b, false))
		if distance <= rope.length + TOWED_SLACK:
			found.append(loot)
	return found


# --- Every tick -----------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	var snapped: Array[int] = []
	for id: int in ropes:
		var rope: Dictionary = ropes[id]
		var a := _end_state(rope.a)
		var b := _end_state(rope.b)
		if a.is_empty() or b.is_empty():
			continue # A node isn't there (yet): leave the rope be.
		var offset: Vector3 = b.position - a.position
		var distance := offset.length()
		var stretch := distance - float(rope.length)
		if stretch > SNAP_STRETCH:
			snapped.append(id)
			continue
		if stretch <= 0.0 or distance < 0.001:
			continue
		var direction := offset / distance # From a to b.
		# How easily each end gives way along the rope: pulling off-centre also
		# spins a body, so it gives way more (leaving that out made a winched
		# chest flip over and spin up).
		var inverse_mass: float = _inverse_mass_along(a, direction) + _inverse_mass_along(b, direction)
		if inverse_mass <= 0.0:
			continue
		var apart: float = (b.velocity - a.velocity).dot(direction)
		var correction := minf(stretch * STIFFNESS / delta, MAX_CORRECTION_SPEED)
		var speed_change := apart + correction
		if speed_change <= 0.0:
			continue
		var impulse := direction * speed_change / inverse_mass * 0.8 # A bit soft: no jitter.
		if a.is_player or b.is_player:
			impulse = impulse.limit_length(PLAYER_PULL * delta) # They pull themselves.
		else:
			var tension: float = lerpf(_tension.get(id, 0.0), impulse.length() / delta, 0.08)
			_tension[id] = tension
			if tension > (WINCH_SNAP_TENSION if _on_winch(rope) else SNAP_TENSION):
				snapped.append(id)
				continue
		for end: Dictionary in [a, b]:
			if end.body is Loot:
				end.body.rope_pulled_frame = Engine.get_physics_frames()
		if a.body:
			a.body.apply_impulse(impulse, a.position - a.body.global_position)
		if b.body:
			b.body.apply_impulse(-impulse, b.position - b.body.global_position)
	for id in snapped:
		_tension.erase(id)
		_reeled.erase(id)
		_rpc_remove.rpc(id, true)
	_length_sync_left -= delta
	if not _reeled.is_empty() and _length_sync_left <= 0.0:
		_length_sync_left = LENGTH_SYNC_INTERVAL
		var ids := PackedInt32Array()
		var lengths := PackedFloat32Array()
		for id: int in _reeled:
			if ropes.has(id):
				ids.append(id)
				lengths.append(ropes[id].length)
		_reeled.clear()
		_rpc_lengths.rpc(ids, lengths)


## What the host knows about a rope end, for pulling: where it is, how fast it
## moves, and the body it pushes (if the host moves it). Empty if missing.
func _end_state(end: Array) -> Dictionary:
	var node := _node(end[0])
	if end[0] != "" and node == null:
		return {}
	var state := {position = _end_position(end, false), velocity = Vector3.ZERO,
			inverse_mass = 0.0, body = null, is_player = false, arm = Vector3.ZERO,
			inverse_inertia = Basis()}
	if node is RigidBody3D and not node.freeze:
		state.body = node
		state.inverse_mass = 1.0 / node.mass
		var body_state := PhysicsServer3D.body_get_direct_state(node.get_rid())
		# (center_of_mass is the offset from the body's origin, in world axes.)
		var centre: Vector3 = node.global_position + (body_state.center_of_mass if body_state else Vector3.ZERO)
		var r: Vector3 = state.position - centre
		state.arm = r
		state.velocity = node.linear_velocity + node.angular_velocity.cross(r)
		if body_state:
			state.inverse_inertia = body_state.inverse_inertia_tensor
		else:
			state.inverse_inertia = Basis().scaled(Vector3.ZERO)
	elif node is CharacterBody3D:
		# A player: they pull themselves (player_pull()). For sharing the pull
		# with loot they count as a heavy, unmoving thing here.
		state.inverse_mass = 1.0 / PLAYER_MASS
		state.velocity = _end_velocity(node)
		state.is_player = true
	return state


## How much an end's velocity along `direction` changes per unit of impulse.
static func _inverse_mass_along(state: Dictionary, direction: Vector3) -> float:
	if state.body == null:
		return state.inverse_mass
	var arm_cross: Vector3 = state.arm.cross(direction)
	var inverse_inertia: Basis = state.inverse_inertia
	return state.inverse_mass + arm_cross.dot(inverse_inertia * arm_cross)


## Where an end is. `shown`: where it looks on our screen this frame (smoothed),
## otherwise where it is for physics.
func _end_position(end: Array, shown: bool) -> Vector3:
	var path: String = end[0]
	var point: Vector3 = end[1]
	if path == "":
		return point
	var node := _node(path) as Node3D
	if node == null:
		return point
	if node is CharacterBody3D:
		var base: Vector3 = node.get_global_transform_interpolated().origin if shown else node.global_position
		if point == HAND_POINT and node.get("model"):
			return base + Basis(Vector3.UP, node.model.rotation.y) * HAND_POINT
		return base + PLAYER_POINT
	var frame: Transform3D
	if node is Vehicle:
		frame = node.get_global_transform_interpolated() if shown else node.frame_transform
	else:
		frame = node.get_global_transform_interpolated() if shown else node.global_transform
	return frame * point


func _end_velocity(node: Node) -> Vector3:
	if node is Vehicle:
		return node.frame_velocity
	if node is RigidBody3D:
		return node.linear_velocity
	if node is CharacterBody3D:
		return node.velocity
	return Vector3.ZERO


func _node(path: String) -> Node:
	return get_node_or_null(path) if path != "" else null


# --- Drawing ------------------------------------------------------------------

func _process(_delta: float) -> void:
	_mesh.clear_surfaces()
	if ropes.is_empty():
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for rope: Dictionary in ropes.values():
		var a := _end_position(rope.a, true)
		var b := _end_position(rope.b, true)
		var points := _rope_points(a, b, rope.length)
		_lay_on_ground(points)
		for i in points.size() - 1:
			var p0 := points[i]
			var p1 := points[i + 1]
			var along := p1 - p0
			var to_eye := eye - (p0 + p1) * 0.5
			var side := along.cross(to_eye).normalized() * ROPE_WIDTH * 0.5
			var normal := to_eye.normalized()
			for v in [p0 - side, p0 + side, p1 + side, p0 - side, p1 + side, p1 - side]:
				_mesh.surface_set_normal(normal)
				_mesh.surface_add_vertex(v)
	_mesh.surface_end()


## Where a slack rope would hang below the ground (or a vehicle's floor), it
## lies on it instead. Only for drawing.
func _lay_on_ground(points: PackedVector3Array) -> void:
	var space := get_world_3d().direct_space_state
	for i in range(1, points.size() - 1):
		var p := points[i]
		var query := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.5, p + Vector3.DOWN * 0.2, 1 | 4)
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and hit.position.y + ROPE_WIDTH * 0.5 > p.y:
			points[i] = Vector3(p.x, hit.position.y + ROPE_WIDTH * 0.5, p.z)


## A slack rope hangs down in the middle (roughly: a parabola), a tight one is straight.
static func _rope_points(a: Vector3, b: Vector3, length: float) -> PackedVector3Array:
	var distance := a.distance_to(b)
	var sag := sqrt(maxf(length * length - distance * distance, 0.0)) * 0.5
	sag = minf(sag, 3.0)
	var points := PackedVector3Array()
	for i in SEGMENTS + 1:
		var t := float(i) / SEGMENTS
		points.append(a.lerp(b, t) + Vector3.DOWN * sag * 4.0 * t * (1.0 - t))
	return points


# --- Host: deciding -----------------------------------------------------------------

func _try_tie(peer_id: int, end: Array) -> void:
	var player := _player(peer_id)
	if player == null or end.size() != 2:
		return
	var path: String = end[0]
	if path != "" and _node(path) == null:
		return
	if path != "" and not (_node(path) is Node3D):
		return
	if _end_position(end, false).distance_to(player.global_position) > Tools.REACH + 1.0:
		return # Too far (allowing for lag).
	var my_path := str(player.get_path())
	if path == my_path:
		return # Can't tie it to yourself.
	if path != "" and _node(path) is CharacterBody3D:
		end = [path, PLAYER_POINT]
	if path != "" and _node(path) is Vehicle:
		var drum: Variant = _node(path).winch_point_near(end[1], WINCH_SNAP)
		if drum != null:
			end = [path, drum]
	for id: int in ropes:
		var rope: Dictionary = ropes[id]
		if rope.holder == peer_id:
			if rope.a[0] == path and path != "":
				return # Both ends on the same thing: pointless.
			var tied := {a = rope.a, b = end, holder = 0, length = 0.0}
			tied.length = clampf(_end_position(rope.a, false).distance_to(_end_position(end, false)) + SLACK,
					MIN_LENGTH, MAX_LENGTH)
			_rpc_set.rpc(id, tied)
			_rpc_set(id, tied)
			return
	if ropes.size() >= MAX_ROPES:
		return
	var rope := {a = end, b = [my_path, HAND_POINT], holder = peer_id, length = MAX_LENGTH}
	_rpc_set.rpc(_next_id, rope)
	_rpc_set(_next_id, rope)
	_next_id += 1


func _try_cut(peer_id: int, from: Vector3, direction: Vector3) -> void:
	for id: int in ropes:
		if ropes[id].holder == peer_id:
			_rpc_remove.rpc(id, false)
			return
	var player := _player(peer_id)
	if player == null:
		return
	direction = direction.normalized()
	var best := -1
	var best_distance := 1.0 # Must aim within this of the rope (m).
	for id: int in ropes:
		var rope: Dictionary = ropes[id]
		var points := _rope_points(_end_position(rope.a, false), _end_position(rope.b, false), rope.length)
		for p in points:
			if p.distance_to(player.global_position) > Tools.REACH + 1.0:
				continue
			var along := maxf((p - from).dot(direction), 0.0)
			var off := p.distance_to(from + direction * along)
			if off < best_distance:
				best_distance = off
				best = id
	if best != -1:
		_rpc_remove.rpc(best, false)


func _player(peer_id: int) -> CharacterBody3D:
	var players := get_tree().current_scene.get_node_or_null("Players")
	return players.get_node_or_null(str(peer_id)) as CharacterBody3D if players else null


func _on_player_joined(peer_id: int) -> void:
	if multiplayer.is_server() and peer_id != multiplayer.get_unique_id():
		_rpc_all_ropes.rpc_id(peer_id, _list())


## Host: whoever leaves lets go of what they hold, and ropes tied to them go.
func _on_player_left(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	var gone_path := "/root/Main/Players/%d" % peer_id
	for id: int in ropes.keys():
		var rope: Dictionary = ropes[id]
		if rope.holder == peer_id or rope.a[0] == gone_path or rope.b[0] == gone_path:
			_rpc_remove.rpc(id, false)


func _list() -> Array:
	var list := []
	for id: int in ropes:
		list.append([id, ropes[id]])
	return list


# --- Messages -------------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func _rpc_set(id: int, rope: Dictionary) -> void:
	ropes[id] = rope
	_next_id = maxi(_next_id, id + 1)


@rpc("authority", "call_local", "reliable")
func _rpc_remove(id: int, snapped: bool) -> void:
	if not ropes.has(id):
		return
	if snapped:
		var rope: Dictionary = ropes[id]
		var middle := (_end_position(rope.a, true) + _end_position(rope.b, true)) * 0.5
		Effects.puff(middle, Tools.ROPE_COLOR.lightened(0.3), 0.6)
		Effects.sparks(middle, Vector3.UP, 0.5)
	ropes.erase(id)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_lengths(ids: PackedInt32Array, lengths: PackedFloat32Array) -> void:
	for i in mini(ids.size(), lengths.size()):
		if ropes.has(ids[i]):
			ropes[ids[i]].length = lengths[i]


@rpc("authority", "call_remote", "reliable")
func _rpc_all_ropes(list: Array) -> void:
	ropes.clear()
	for entry: Array in list:
		ropes[entry[0]] = entry[1]
		_next_id = maxi(_next_id, entry[0] + 1)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_tie(end: Array) -> void:
	_try_tie(multiplayer.get_remote_sender_id(), end)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_cut(from: Vector3, direction: Vector3) -> void:
	_try_cut(multiplayer.get_remote_sender_id(), from, direction)
