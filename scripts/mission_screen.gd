class_name MissionScreen
extends Control
## The mission list, opened at the mission board in the garage. One card per
## mission (Main.LEVELS): what it is, the crew's records (best time, best
## haul, how often they finished it), and a button to pick it. A mission
## unlocks when the one before it is done; the test route is always open.
##
## Anyone in the crew may pick; the host checks and tells everyone (see
## Main.request_mission). Esc or Close shuts it. main.gd owns it.

signal mission_picked(index: int)

const GOLD := Color(1, 0.85, 0.2)
const SOFT := Color(1, 0.95, 0.8)
const DIM := Color(0.75, 0.72, 0.66)

var _cards: VBoxContainer
var _footer: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(760, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	box.add_child(_label(36, GOLD, "MISSION BOARD"))
	box.add_child(_label(17, SOFT, "Pick a mission, then drive out of the garage over the start line."))
	box.add_child(HSeparator.new())
	_cards = VBoxContainer.new()
	_cards.add_theme_constant_override("separation", 10)
	box.add_child(_cards)
	box.add_child(HSeparator.new())
	var bottom := HBoxContainer.new()
	box.add_child(bottom)
	_footer = _label(18, SOFT)
	_footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_footer)
	var close := Button.new()
	close.text = "  Close (Esc)  "
	close.add_theme_font_size_override("font_size", 20)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(close_screen)
	bottom.add_child(close)
	hide()
	Progress.changed.connect(func() -> void:
		if visible:
			_fill())


func open_screen() -> void:
	_fill()
	show()
	Settings.menu_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_screen() -> void:
	if not visible:
		return
	hide()
	Settings.menu_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close_screen()
		get_viewport().set_input_as_handled()


func _fill() -> void:
	for child in _cards.get_children():
		child.queue_free()
	var main := get_tree().current_scene as Main
	var done := 0
	var counted := 0
	for i in Main.LEVELS.size():
		var info: Dictionary = Main.LEVELS[i]
		var record: Dictionary = Progress.missions.get(info.id, {})
		if info.id != "test":
			counted += 1
			done += 1 if record.get("done", false) else 0
		_cards.add_child(_card(i, info, record, main != null and main.level_index == i))
	_footer.text = "Missions done: %d / %d      Bank: $%d" % [done, counted, Progress.bank]


func _card(index: int, info: Dictionary, record: Dictionary, current: bool) -> Control:
	var unlocked := Main.mission_unlocked(index)
	var panel := PanelContainer.new()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	panel.add_child(row)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	var name_label := _label(24, GOLD if unlocked else DIM, info.name + ("   (now)" if current else ""))
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	text.add_child(name_label)
	var about := _label(16, SOFT if unlocked else DIM, info.get("blurb", ""))
	about.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(about)
	var status := ""
	if not unlocked:
		status = "Locked: finish %s first." % Main.LEVELS[index - 1].name
	elif record.get("done", false):
		status = "Done x%d    Best time %s    Best haul $%d" % [record.runs,
				Level.format_time(record.best_time), record.best_loot]
	else:
		status = "New!"
	var status_label := _label(16, SOFT if unlocked else DIM, status)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	text.add_child(status_label)

	var go := Button.new()
	go.focus_mode = Control.FOCUS_NONE
	go.custom_minimum_size = Vector2(130, 0)
	go.add_theme_font_size_override("font_size", 20)
	go.text = "Locked" if not unlocked else ("Reset" if current else "Go")
	go.tooltip_text = "Start this mission over, from the garage" if current else ""
	go.disabled = not unlocked
	go.pressed.connect(func() -> void:
		mission_picked.emit(index)
		close_screen())
	row.add_child(go)
	return panel


func _label(size: int, color: Color, text := "") -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label
