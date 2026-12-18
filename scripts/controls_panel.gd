class_name ControlsPanel
extends PanelContainer
## The list of controls on the right of the screen in game. H shows or hides
## it (Settings.show_controls remembers which). Built in code; main.gd adds
## it to the UI and keeps it hidden in menus and build mode.

## [section title, [[keys, what they do], ...]]
const SECTIONS := [
	["On foot", [
		["WASD", "Move"],
		["Space", "Jump"],
		["Mouse", "Look"],
		["V", "First person / behind"],
	]],
	["Hands", [
		["E", "Grab, use, sit, buy"],
		["LMB", "Place, throw, use tool"],
		["RMB", "Take a part off, untie"],
		["Q", "Rotate part"],
		["1 2 3", "Rope, wrench, grabber"],
	]],
	["Vehicle", [
		["E", "Take the wheel"],
		["Shift", "Boosters"],
		["Space", "Handbrake"],
		["R", "Flip it back over"],
		["T", "Regroup at checkpoint"],
	]],
	["Garage", [
		["B", "Build mode"],
	]],
	["", [
		["Tab", "Results (after a run)"],
		["Esc", "Menu"],
		["H", "Hide this"],
	]],
]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -250
	offset_right = -12
	offset_top = 96
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.1, 0.55)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 2)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stack)
	for section: Array in SECTIONS:
		if not (section[0] as String).is_empty():
			var title := Label.new()
			title.text = section[0]
			title.add_theme_font_size_override("font_size", 13)
			title.add_theme_color_override("font_color", Color(1, 0.85, 0.35))
			stack.add_child(title)
		else:
			stack.add_child(HSeparator.new())
		for line: Array in section[1]:
			stack.add_child(_row(line[0], line[1]))


func _row(keys: String, what: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var key := Label.new()
	key.text = keys
	key.custom_minimum_size.x = 58
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key.add_theme_font_size_override("font_size", 12)
	var chip := StyleBoxFlat.new()
	chip.bg_color = Color(1, 1, 1, 0.14)
	chip.set_corner_radius_all(4)
	chip.content_margin_left = 4
	chip.content_margin_right = 4
	key.add_theme_stylebox_override("normal", chip)
	row.add_child(key)
	var label := Label.new()
	label.text = what
	label.add_theme_font_size_override("font_size", 13)
	row.add_child(label)
	return row
