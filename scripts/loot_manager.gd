class_name LootManager
extends Node3D
## Holds all the loot in a level (anywhere below it) and keeps it in sync.
## A level has one, named "Loot" (find it with LootManager.find()).
##
## Host: every tick, sends one snapshot with the position of every loot that is
## moving (sleeping loot doesn't change), plus all of it once in a while so a
## lost packet or a late joiner catches up. Clients: hand each snapshot to its
## loot, which plays them back (see loot.gd).

## How often the host sends every loot, moving or not (seconds).
const FULL_SYNC_INTERVAL := 1.0

var _loot: Array[Loot] = []
var _full_sync_left := 0.0


func _ready() -> void:
	add_to_group("loot_managers")
	_collect(self)
	Network.player_joined.connect(_on_player_joined)
	Network.player_left.connect(_on_player_left)


func _physics_process(delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server() or _loot.is_empty():
		return
	_full_sync_left -= delta
	var everything := _full_sync_left <= 0.0
	if everything:
		_full_sync_left = FULL_SYNC_INTERVAL
	var indexes := PackedInt32Array()
	var positions := PackedVector3Array()
	var rotations := []
	for loot in _loot:
		if loot.carrier_id != 0 or (loot.sleeping and not everything):
			continue
		indexes.append(loot.index)
		positions.append(loot.global_position)
		rotations.append(loot.global_basis.get_rotation_quaternion())
	if not indexes.is_empty():
		# Only to players that have this level loaded (a joining player loads it first).
		for peer_id: int in Network.peers_with_level:
			_rpc_snapshot.rpc_id(peer_id, Network.get_time(), indexes, positions, rotations)


## The level's loot manager, or null.
static func find(tree: SceneTree) -> LootManager:
	return tree.get_first_node_in_group("loot_managers") as LootManager


## Every loot below `node`, in tree order (the same on every machine).
func _collect(node: Node) -> void:
	for child in node.get_children():
		if child is Loot:
			child.index = _loot.size()
			_loot.append(child)
		else:
			_collect(child)


## What the loot on board `vehicle` is worth (see on_board()).
func value_on_board(vehicle: Vehicle) -> int:
	var total := 0
	for loot in on_board(vehicle):
		total += loot.value()
	return total


## The loot on board `vehicle`: lying in its build area, carried by players
## riding it, or towed behind it (tied to it by a rope).
func on_board(vehicle: Vehicle, with_trailer := true) -> Array[Loot]:
	var found: Array[Loot] = []
	var vehicle_path := str(vehicle.get_path())
	var players := get_tree().current_scene.get_node_or_null("Players")
	for loot in _loot:
		if loot.carrier_id != 0:
			var carrier := players.get_node_or_null(str(loot.carrier_id)) if players else null
			if carrier and carrier.sync_frame == vehicle_path:
				found.append(loot)
		elif vehicle.holds(loot.global_position) \
				and not (vehicle.trailer and vehicle.trailer.holds(loot.global_position)):
			found.append(loot) # (On the trailer behind us, it's the trailer's.)
	var ropes := Ropes.find(get_tree())
	if ropes:
		for loot in ropes.towed_by(vehicle): # Towed on a rope counts too.
			if not loot in found:
				found.append(loot)
	if with_trailer and vehicle.trailer: # And what's on the trailer we tow.
		for loot in on_board(vehicle.trailer, false):
			if not loot in found:
				found.append(loot)
	return found


## Host: put every loot back where it started (the level starts over).
func reset_all() -> void:
	_rpc_reset_all.rpc()


## Host: the vehicle is about to jump from `from` to `to` (a regroup); take the
## loot lying on it along.
func move_with_vehicle(vehicle: Vehicle, from: Transform3D, to: Transform3D) -> void:
	move_loot(on_board(vehicle, false), from, to)


## Host: move these loot (not carried ones) as if they were stuck to something
## that went from `from` to `to`.
func move_loot(list: Array[Loot], from: Transform3D, to: Transform3D) -> void:
	for loot in list:
		if loot.carrier_id == 0:
			loot.global_transform = to * (from.affine_inverse() * loot.global_transform)
			loot.reset_physics_interpolation()


## The loot this player carries, or null.
func carried_by(peer_id: int) -> Loot:
	for loot in _loot:
		if loot.carrier_id == peer_id:
			return loot
	return null


## The closest loot this position can pick up, or null.
func nearest(from: Vector3) -> Loot:
	var best: Loot = null
	for loot in _loot:
		if loot.can_pick_up(from) and (best == null
				or from.distance_to(loot.global_position) < from.distance_to(best.global_position)):
			best = loot
	return best


func show_prompts(for_loot: Loot) -> void:
	for loot in _loot:
		loot.show_prompt(loot == for_loot)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_snapshot(time: float, indexes: PackedInt32Array, positions: PackedVector3Array,
		rotations: Array) -> void:
	for i in indexes.size():
		if indexes[i] >= 0 and indexes[i] < _loot.size():
			_loot[indexes[i]].add_snapshot(time, positions[i], rotations[i])


## Host: tell someone who just joined who carries what. (Positions come with
## the next full snapshot.)
func _on_player_joined(peer_id: int) -> void:
	var carriers := PackedInt32Array()
	for loot in _loot:
		carriers.append(loot.carrier_id)
	_rpc_carriers.rpc_id(peer_id, carriers)


func _on_player_left(peer_id: int) -> void:
	for loot in _loot:
		loot.drop_from(peer_id)


@rpc("authority", "call_local", "reliable")
func _rpc_reset_all() -> void:
	for loot in _loot:
		loot.go_home()


@rpc("authority", "call_remote", "reliable")
func _rpc_carriers(carriers: PackedInt32Array) -> void:
	for i in mini(carriers.size(), _loot.size()):
		if carriers[i] != 0:
			_loot[i]._rpc_set_carrier(carriers[i])
