class_name PauseMenu
extends Control
## The Esc menu in game: Resume, Settings, Invite friends (Steam), Leave game,
## Quit. It doesn't pause anything (the others keep playing); it frees the
## mouse and makes your player ignore the game keys while it's open.
## Built in code; main.gd adds it to the UI.

signal leave_pressed
signal closed

var _main: VBoxContainer
var _settings: VBoxContainer
var _invite: Button
var _addresses: VBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP # Clicks don't reach the game.
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(margin)
	var stack := VBoxContainer.new()
	margin.add_child(stack)

	_main = VBoxContainer.new()
	_main.add_theme_constant_override("separation", 8)
	stack.add_child(_main)
	_add_title(_main, "Paused")
	_add_button(_main, "Resume", close)
	_add_button(_main, "Settings", _show_settings.bind(true))
	_invite = _add_button(_main, "Invite friends (Steam)", SteamLink.invite_friends)
	_addresses = VBoxContainer.new()
	_main.add_child(_addresses)
	_add_button(_main, "Leave game", func() -> void: leave_pressed.emit())
	_add_button(_main, "Quit to desktop", func() -> void: get_tree().quit())

	_settings = VBoxContainer.new()
	_settings.add_theme_constant_override("separation", 6)
	stack.add_child(_settings)
	_build_settings()
	hide()


func is_open() -> bool:
	return visible


func open() -> void:
	_show_settings(false)
	_invite.visible = Network.is_steam_game()
	_fill_addresses()
	show()
	Settings.menu_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	if _settings.visible:
		Settings.save()
	hide()
	Settings.menu_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	closed.emit()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		if _settings.visible:
			_show_settings(false) # Back to the main page first.
		else:
			close()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		get_viewport().set_input_as_handled() # No game keys while it's open.


func _show_settings(on: bool) -> void:
	if _settings.visible and not on:
		Settings.save()
	_settings.visible = on
	_main.visible = not on


func _build_settings() -> void:
	_add_title(_settings, "Settings")
	_add_slider("Mouse sensitivity", 0.2, 3.0, 0.05, Settings.mouse_sensitivity,
			func(v: float) -> void: Settings.mouse_sensitivity = v, "%.2fx")
	_add_check("Invert mouse Y", Settings.invert_y,
			func(on: bool) -> void: Settings.invert_y = on)
	_add_slider("Field of view", 55.0, 100.0, 1.0, Settings.fov,
			func(v: float) -> void: Settings.fov = v, "%d°")
	_add_slider("Master volume", 0.0, 1.0, 0.05, Settings.master_volume,
			func(v: float) -> void: Settings.master_volume = v, "%d%%", 100.0)
	_add_slider("Music volume", 0.0, 1.0, 0.05, Settings.music_volume,
			func(v: float) -> void: Settings.music_volume = v, "%d%%", 100.0)
	_add_slider("Effects volume", 0.0, 1.0, 0.05, Settings.sfx_volume,
			func(v: float) -> void: Settings.sfx_volume = v, "%d%%", 100.0)
	_add_check("Fullscreen", Settings.fullscreen,
			func(on: bool) -> void: Settings.fullscreen = on)
	_add_check("V-Sync", Settings.vsync,
			func(on: bool) -> void: Settings.vsync = on)
	var fps_row := _add_row("Frame rate limit")
	var fps := OptionButton.new()
	var choices := [0, 60, 120, 144, 240]
	for choice: int in choices:
		fps.add_item("No limit" if choice == 0 else str(choice))
	fps.select(maxi(choices.find(Settings.max_fps), 0))
	fps.item_selected.connect(func(i: int) -> void:
		Settings.max_fps = choices[i]
		Settings.apply())
	fps_row.add_child(fps)
	_add_button(_settings, "Back", _show_settings.bind(false))


# --- Small builders -------------------------------------------------------------

## When we host a direct game: the addresses friends can type in, with Copy.
func _fill_addresses() -> void:
	for child in _addresses.get_children():
		child.queue_free()
	_addresses.visible = multiplayer.has_multiplayer_peer() and multiplayer.is_server() \
			and Network.hosted_port > 0
	if not _addresses.visible:
		return
	_addresses.add_child(HSeparator.new())
	var heading := Label.new()
	heading.text = "Friends join with:"
	_addresses.add_child(heading)
	var port := "" if Network.hosted_port == Network.DEFAULT_PORT else "  (port %d)" % Network.hosted_port
	var found := Network.join_addresses()
	if found.is_empty():
		var none := Label.new()
		none.text = "No network found. Same PC only: 127.0.0.1"
		none.modulate = Color(1, 1, 1, 0.7)
		_addresses.add_child(none)
	for entry: Dictionary in found:
		var row := HBoxContainer.new()
		var kind := Label.new()
		kind.text = entry.kind
		kind.custom_minimum_size.x = 90
		kind.modulate = Color(1, 1, 1, 0.7)
		row.add_child(kind)
		var address := Label.new()
		address.text = entry.address + port
		address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(address)
		var copy := Button.new()
		copy.text = "Copy"
		copy.pressed.connect(func() -> void:
			DisplayServer.clipboard_set(entry.address)
			copy.text = "Copied!")
		row.add_child(copy)
		_addresses.add_child(row)


func _add_title(parent: Control, text: String) -> void:
	var title := Label.new()
	title.text = text
	title.add_theme_font_size_override("font_size", 26)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(title)


func _add_button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 36
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _add_row(text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 150
	row.add_child(label)
	_settings.add_child(row)
	return row


func _add_slider(text: String, low: float, high: float, step: float, value: float,
		on_change: Callable, shown: String, show_scale := 1.0) -> void:
	var row := _add_row(text)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var number := Label.new()
	number.custom_minimum_size.x = 52
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var show_value := func(v: float) -> void:
		number.text = shown % (v * show_scale) if not shown.contains("%d") \
				else shown % roundi(v * show_scale)
	show_value.call(value)
	slider.value_changed.connect(func(v: float) -> void:
		on_change.call(v)
		Settings.apply()
		show_value.call(v))
	row.add_child(slider)
	row.add_child(number)


func _add_check(text: String, on: bool, on_change: Callable) -> void:
	var row := _add_row(text)
	var check := CheckBox.new()
	check.button_pressed = on
	check.toggled.connect(func(pressed: bool) -> void:
		on_change.call(pressed)
		Settings.apply())
	row.add_child(check)
