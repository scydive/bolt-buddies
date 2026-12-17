extends Node
## Autoload singleton "Progress": the crew's bank, the parts they unlocked, and
## what they built (the vehicle and the trailer).
##
## The host's save is the crew's progress: when you host, your save file is
## loaded and everyone in the game uses it (and sees the same bank). When you
## join someone, you see theirs; your own save file is left alone, and comes
## back when you leave.
##
## Saved in user://progress.json. On Windows that's
## %APPDATA%\Godot\app_userdata\Bolt Buddies\progress.json. Delete it (or start
## with "-- --reset-progress") to start over.
##
## Only the host changes anything: deposits at the finish (see Level), and
## unlocks when a player buys a part at a part bin (see PartBin). The host's
## vehicle and trailer are saved a moment after any part goes on or comes off
## (see Vehicle.design()), and built again when they host next time.

## Something changed (bank or unlocks). The HUD and part bins listen to this.
signal changed
## A part was just unlocked (every machine).
signal unlocked(type: int)

const SAVE_PATH := "user://progress.json"

## Money in the bank ($).
var bank := 0
## Part types unlocked with money (free parts aren't listed; see Parts.PRICES).
var unlocked_parts: Array[int] = []
## What's built: vehicle node name ("Vehicle", "Trailer") -> its parts, each
## [x, y, z, type, rotation]. Dents aren't kept; parts that broke off are gone.
var designs := {}
## Host: parts players found in crates (or took off the vehicle) that aren't
## unlocked, so they may place them anyway: peer id -> Array of part types.
var _field_parts := {}
var _save_timer: Timer


func _ready() -> void:
	if "--reset-progress" in OS.get_cmdline_user_args():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 1.5 # Building is quick clicks: save once it settles.
	_save_timer.timeout.connect(save)
	add_child(_save_timer)
	load_save()
	Network.player_joined.connect(_on_player_joined)
	# Back to our own save after playing in someone else's game.
	Network.server_disconnected.connect(load_save)
	Network.connection_failed.connect(func(_reason: String) -> void: load_save())


func is_unlocked(type: int) -> bool:
	return Parts.price(type) == 0 or type in unlocked_parts


func can_afford(type: int) -> bool:
	return bank >= Parts.price(type)


## Anyone: ask the host to buy this part with the crew's bank.
func request_unlock(type: int) -> void:
	if multiplayer.is_server():
		_try_unlock(type)
	else:
		_rpc_request_unlock.rpc_id(1, type)


## Host: this player got a part from the field (a crate, or off the vehicle).
## If it's locked, remember it, so they may still place it.
func grant_field_part(peer_id: int, type: int) -> void:
	if not is_unlocked(type):
		_field_parts.get_or_add(peer_id, []).append(type)


## Host: may this player place this part? Uses up a field part if it's locked.
func use_part(peer_id: int, type: int) -> bool:
	if is_unlocked(type):
		return true
	var found: Array = _field_parts.get(peer_id, [])
	if type in found:
		found.erase(type)
		return true
	return false


## Host: put money in the bank (loot brought home) and save.
func deposit(amount: int) -> void:
	if not multiplayer.is_server() or amount <= 0:
		return
	_rpc_state.rpc(bank + amount, unlocked_parts)
	save()


func load_save() -> void:
	bank = 0
	unlocked_parts = []
	designs = {}
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file:
		var data: Variant = JSON.parse_string(file.get_as_text())
		if data is Dictionary:
			bank = int(data.get("bank", 0))
			for type: Variant in data.get("unlocked", []):
				if Parts.NAMES.has(int(type)):
					unlocked_parts.append(int(type))
			var saved_designs: Variant = data.get("vehicles", {})
			if saved_designs is Dictionary:
				for vehicle_name: Variant in saved_designs:
					if saved_designs[vehicle_name] is Array:
						designs[str(vehicle_name)] = saved_designs[vehicle_name]
	changed.emit()


func save() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("Could not save progress: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify({bank = bank, unlocked = unlocked_parts, vehicles = designs}, "  "))


## Host: remember what this vehicle looks like now (saved shortly).
func store_design(vehicle_name: String, design: Array) -> void:
	if not multiplayer.is_server():
		return
	designs[vehicle_name] = design
	_save_timer.start()


func _try_unlock(type: int) -> void:
	if not Parts.NAMES.has(type) or is_unlocked(type) or not can_afford(type):
		return
	var list := unlocked_parts.duplicate()
	list.append(type)
	_rpc_state.rpc(bank - Parts.price(type), list)
	_rpc_unlocked.rpc(type)
	save()


## Host: someone joined; show them our progress.
func _on_player_joined(peer_id: int) -> void:
	if peer_id != multiplayer.get_unique_id():
		_rpc_state.rpc_id(peer_id, bank, unlocked_parts)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_unlock(type: int) -> void:
	if multiplayer.is_server():
		_try_unlock(type)


@rpc("authority", "call_local", "reliable")
func _rpc_state(bank_: int, unlocked_: Array) -> void:
	bank = bank_
	unlocked_parts.assign(unlocked_)
	changed.emit()


@rpc("authority", "call_local", "reliable")
func _rpc_unlocked(type: int) -> void:
	unlocked.emit(type)
