extends Control
## Host / join menu. Only collects input; main.gd does the actual work.

signal host_pressed(port: int)
signal join_pressed(address: String, port: int)
## Host a Steam lobby; friends join through Steam invites.
signal steam_host_pressed

@onready var name_edit: LineEdit = %NameEdit
@onready var address_edit: LineEdit = %AddressEdit
@onready var port_edit: LineEdit = %PortEdit
@onready var host_button: Button = %HostButton
@onready var join_button: Button = %JoinButton
@onready var status_label: Label = %StatusLabel

var _level_select: OptionButton
var _level_label: Label
var _steam_button: Button
var _steam_label: Label


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if Network.player_name == "Player" and SteamLink.available:
		Network.player_name = SteamLink.persona_name().left(name_edit.max_length)
	name_edit.text = Network.player_name
	port_edit.text = str(Network.DEFAULT_PORT)
	# Which level to host (joining players play whatever the host picked).
	var label := Label.new()
	label.text = "Level (when hosting)"
	_level_label = label
	_level_select = OptionButton.new()
	var buttons := host_button.get_parent()
	buttons.add_sibling(label)
	buttons.get_parent().move_child(label, buttons.get_index())
	buttons.add_sibling(_level_select)
	buttons.get_parent().move_child(_level_select, buttons.get_index())
	_add_steam_section()
	host_button.pressed.connect(_on_host)
	join_button.pressed.connect(_on_join)


func set_status(text: String) -> void:
	status_label.text = text


func set_levels(names: Array[String]) -> void:
	_level_select.clear()
	for level_name in names:
		_level_select.add_item(level_name)


func select_level(index: int) -> void:
	_level_select.select(index)


func level_index() -> int:
	return maxi(_level_select.selected, 0)


func set_busy(busy: bool) -> void:
	host_button.disabled = busy
	join_button.disabled = busy
	_steam_button.disabled = busy or not SteamLink.available


## Online play through Steam, above the direct IP fields.
func _add_steam_section() -> void:
	var box := VBoxContainer.new()
	_steam_button = Button.new()
	_steam_button.text = "Host online (Steam)"
	_steam_button.custom_minimum_size.y = 40
	_steam_button.disabled = not SteamLink.available
	_steam_button.pressed.connect(func() -> void:
		_read_common()
		steam_host_pressed.emit())
	box.add_child(_steam_button)
	_steam_label = Label.new()
	_steam_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_steam_label.add_theme_font_size_override("font_size", 13)
	_steam_label.modulate = Color(1, 1, 1, 0.7)
	_steam_label.text = SteamLink.status_text
	if SteamLink.available:
		_steam_label.text += " Friends join through your Steam invite (F1 in game)."
	box.add_child(_steam_label)
	var direct := Label.new()
	direct.text = "Direct connection (LAN or IP)"
	direct.add_theme_font_size_override("font_size", 13)
	box.add_child(HSeparator.new())
	box.add_child(direct)
	var vbox := name_edit.get_parent()
	vbox.add_child(box)
	vbox.move_child(box, address_edit.get_index() - 1)
	# The level choice is for both kinds of hosting: above them both.
	vbox.move_child(_level_label, box.get_index())
	vbox.move_child(_level_select, box.get_index())


func _read_common() -> int:
	var player_name := name_edit.text.strip_edges()
	Network.player_name = player_name if not player_name.is_empty() else "Player"
	var port := port_edit.text.to_int()
	return port if port > 0 else Network.DEFAULT_PORT


func _on_host() -> void:
	host_pressed.emit(_read_common())


func _on_join() -> void:
	var port := _read_common()
	var address := address_edit.text.strip_edges()
	join_pressed.emit(address if not address.is_empty() else "127.0.0.1", port)
