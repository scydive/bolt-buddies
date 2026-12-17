class_name ResultsScreen
extends Control
## The panel shown when the crew finishes a level: time, the loot brought home
## (per kind, then the total), falls and checkpoints. The host gets "Drive
## again", "Back to garage" and (when there is one) "Next level" buttons;
## everyone can close it and open it again with Tab.
##
## Built in code so it's easy to read in one place. main.gd owns it.

signal drive_again_pressed
signal next_level_pressed
signal garage_pressed

const GOLD := Color(1, 0.85, 0.2)
const SOFT := Color(1, 0.95, 0.8)

var _title: Label
var _time: Label
var _loot_rows: GridContainer
var _total: Label
var _stats: Label
var _bank: Label
var _drive_again: Button
var _next_level: Button
var _garage: Button
var _waiting: Label
var _shown_total := 0.0
var _total_target := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)

	_title = _label(40, GOLD)
	box.add_child(_title)
	_time = _label(26, SOFT)
	box.add_child(_time)
	box.add_child(HSeparator.new())

	box.add_child(_label(22, SOFT, "Loot brought home"))
	_loot_rows = GridContainer.new()
	_loot_rows.columns = 2
	_loot_rows.add_theme_constant_override("h_separation", 40)
	var rows_center := CenterContainer.new()
	rows_center.add_child(_loot_rows)
	box.add_child(rows_center)
	_total = _label(34, GOLD)
	box.add_child(_total)
	_bank = _label(20, SOFT)
	box.add_child(_bank)
	box.add_child(HSeparator.new())

	_stats = _label(20, SOFT)
	box.add_child(_stats)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	box.add_child(buttons)
	_drive_again = Button.new()
	_drive_again.text = "  Drive again  "
	_drive_again.add_theme_font_size_override("font_size", 22)
	_drive_again.focus_mode = Control.FOCUS_NONE # Keep Tab for showing/hiding.
	_drive_again.pressed.connect(func() -> void: drive_again_pressed.emit())
	buttons.add_child(_drive_again)
	_garage = Button.new()
	_garage.text = "  Back to garage  "
	_garage.add_theme_font_size_override("font_size", 22)
	_garage.focus_mode = Control.FOCUS_NONE
	_garage.pressed.connect(func() -> void: garage_pressed.emit())
	buttons.add_child(_garage)
	_next_level = Button.new()
	_next_level.text = "  Next level  "
	_next_level.add_theme_font_size_override("font_size", 22)
	_next_level.focus_mode = Control.FOCUS_NONE
	_next_level.pressed.connect(func() -> void: next_level_pressed.emit())
	buttons.add_child(_next_level)
	_waiting = _label(18, SOFT, "The host picks what's next.")
	buttons.add_child(_waiting)
	var close := Button.new()
	close.text = "  Close (Tab)  "
	close.add_theme_font_size_override("font_size", 22)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(hide)
	buttons.add_child(close)
	hide()


func _process(delta: float) -> void:
	# Count the total up, for a bit of fanfare.
	if _shown_total < _total_target:
		_shown_total = minf(_shown_total + maxf(_total_target, 40.0) * delta, _total_target)
		_total.text = "Total: $%d" % int(_shown_total)


## Fill in the results (see Level._results()) and show them.
## next_level: the next level's name ("" if this was the last one).
func show_results(level_name: String, results: Dictionary, is_host: bool, next_level := "") -> void:
	_title.text = "%s COMPLETE!" % level_name.to_upper()
	var time: float = results.get("time", 0.0)
	var best: float = results.get("best", time)
	_time.text = "Time  %s" % Level.format_time(time)
	if is_equal_approx(time, best):
		_time.text += "   NEW BEST!"
	else:
		_time.text += "   (best %s)" % Level.format_time(best)

	for child in _loot_rows.get_children():
		child.queue_free()
	var counts := {}
	for kind: int in results.get("loot", PackedInt32Array()):
		counts[kind] = counts.get(kind, 0) + 1
	var total := 0
	for kind: int in Loot.KINDS:
		if not counts.has(kind):
			continue
		var info: Dictionary = Loot.KINDS[kind]
		var value: int = info.value * counts[kind]
		total += value
		var name_label := _label(20, (info.color as Color).lightened(0.35), "%d x %s" % [counts[kind], info.name])
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_loot_rows.add_child(name_label)
		var value_label := _label(20, SOFT, "$%d" % value)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_loot_rows.add_child(value_label)
	if counts.is_empty():
		_loot_rows.add_child(_label(18, SOFT, "Nothing on board! Grab loot on the way and keep it on the vehicle."))
	_total_target = total
	_shown_total = 0.0
	_total.text = "Total: $0"
	_bank.text = "Into the bank! The crew now has $%d to spend at the shops." % results.get("bank", 0) \
			if total > 0 else "The crew's bank: $%d" % results.get("bank", 0)
	if int(results.get("coins", 0)) > 0:
		_bank.text += "\nEveryone gets %d coins for the wardrobe (you have %d)." \
				% [results.coins, Wardrobe.coins]

	_stats.text = "Falls: %d     Checkpoints: %d/%d" % [results.get("falls", 0),
			results.get("checkpoints", 0), results.get("checkpoint_count", 0)]
	_drive_again.visible = is_host
	_garage.visible = is_host
	_next_level.visible = is_host and next_level != ""
	_next_level.text = "  Next: %s  " % next_level
	_waiting.visible = not is_host
	show()


func _label(size: int, color: Color, text := "") -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	return label
