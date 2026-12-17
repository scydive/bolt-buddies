class_name MissionBoard
extends HubStand
## The mission board in the garage: a big notice board the crew walks up to.
## Press E next to it to open the mission list (MissionScreen) and pick where
## to go next. Its face shows every mission at a glance: done, new or locked.
##
## Picking a mission keeps the crew in the garage: drive out over the start
## line at the garage's edge to begin (see Main.request_mission).
##
## main.gd makes it (no scene file).

const BOARD_SIZE := Vector3(4.2, 2.6, 0.15)
const WOOD := Color(0.55, 0.38, 0.22)
const CORK := Color(0.86, 0.72, 0.5)

var _lines: Label3D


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
	_add_collision(Vector3(BOARD_SIZE.x + 0.4, 3.6, 0.4), Vector3(0, 1.8, 0))

	var title := _label(84, Color(0.3, 0.15, 0.05), "MISSIONS")
	title.position = Vector3(0, 3.05, 0.12)
	title.outline_size = 0
	add_child(title)
	_lines = _label(52, Color(0.2, 0.12, 0.05))
	_lines.position = Vector3(0, 1.95, 0.12)
	_lines.outline_size = 0
	_lines.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_lines)
	_make_prompt("[E] Mission board", Vector3(0, 0.9, 1.0))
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

