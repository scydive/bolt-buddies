class_name MissionBoard
extends Node3D
## The mission board in the garage: a big notice board the crew walks up to.
## Press E next to it to open the mission list (MissionScreen) and pick where
## to go next. Its face shows every mission at a glance: done, new or locked.
##
## Picking a mission keeps the crew in the garage: drive out over the start
## line at the garage's edge to begin (see Main.request_mission).
##
## main.gd makes it (no scene file).

signal opened

const REACH := 3.2
const BOARD_SIZE := Vector3(4.2, 2.6, 0.15)
const WOOD := Color(0.55, 0.38, 0.22)
const CORK := Color(0.86, 0.72, 0.5)

var _lines: Label3D
var _prompt: Label3D


func _ready() -> void:
	# Two posts and the board between them, its face towards +Z.
	for x: float in [-BOARD_SIZE.x * 0.5 - 0.1, BOARD_SIZE.x * 0.5 + 0.1]:
		var post := _box(Vector3(0.22, 3.6, 0.22), WOOD.darkened(0.2))
		post.position = Vector3(x, 1.8, 0)
		add_child(post)
	var frame := _box(BOARD_SIZE + Vector3(0.2, 0.2, -0.05), WOOD)
	frame.position = Vector3(0, 2.1, 0)
	add_child(frame)
	var cork := _box(BOARD_SIZE, CORK)
	cork.position = Vector3(0, 2.1, 0.03)
	add_child(cork)
	var roof := _box(Vector3(BOARD_SIZE.x + 0.9, 0.12, 0.7), Color(0.75, 0.25, 0.2))
	roof.position = Vector3(0, 3.65, 0.1)
	add_child(roof)
	# Solid, so nobody walks through it.
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(BOARD_SIZE.x + 0.4, 3.6, 0.4)
	shape.shape = box
	shape.position = Vector3(0, 1.8, 0)
	body.add_child(shape)
	add_child(body)

	var title := _label(84, Color(0.3, 0.15, 0.05), "MISSIONS")
	title.position = Vector3(0, 3.05, 0.12)
	title.outline_size = 0
	add_child(title)
	_lines = _label(52, Color(0.2, 0.12, 0.05))
	_lines.position = Vector3(0, 1.95, 0.12)
	_lines.outline_size = 0
	_lines.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_lines)
	_prompt = _label(40, Color.WHITE, "[E] Mission board")
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.position = Vector3(0, 0.9, 1.0)
	_prompt.no_depth_test = true
	_prompt.visible = false
	add_child(_prompt)
	Progress.changed.connect(refresh)
	refresh()


## Write the missions on the board.
func refresh() -> void:
	var main := get_tree().current_scene as Main if is_inside_tree() else null
	var text := []
	for i in Main.LEVELS.size():
		var info: Dictionary = Main.LEVELS[i]
		var mark := "   "
		if not Main.mission_unlocked(i):
			mark = "[locked]  "
		elif Progress.is_mission_done(info.id):
			mark = "[done]  "
		var current := "  < now" if main and main.level_index == i else ""
		# Just "Meadow Run": "Level 1: " won't fit at a size you can read.
		var short_name: String = String(info.name).get_slice(": ", 1) if ": " in info.name else info.name
		text.append("%s%s%s" % [mark, short_name, current])
	_lines.text = "\n".join(text)


func _process(_delta: float) -> void:
	_prompt.visible = can_open()


## Is our own player standing at the board, free to use it?
func can_open() -> bool:
	if Settings.input_blocked():
		return false
	var me := _me()
	if me == null or me.is_busy():
		return false
	var flat := me.global_position - global_position
	flat.y = 0.0
	return flat.length() < REACH


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and can_open():
		get_viewport().set_input_as_handled()
		opened.emit()


func _me() -> Player:
	var players := get_tree().current_scene.get_node_or_null("Players")
	if players == null or not multiplayer.has_multiplayer_peer():
		return null
	return players.get_node_or_null(str(multiplayer.get_unique_id())) as Player


static func _box(size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material_override = material
	return mesh


static func _label(size: int, color: Color, text := "") -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.modulate = color
	label.outline_size = 10
	label.pixel_size = 0.005
	return label
