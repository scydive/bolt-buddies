extends Control
## Host / join menu. Only collects input; main.gd does the actual work.

signal host_pressed(port: int)
signal join_pressed(address: String, port: int)

@onready var name_edit: LineEdit = %NameEdit
@onready var address_edit: LineEdit = %AddressEdit
@onready var port_edit: LineEdit = %PortEdit
@onready var host_button: Button = %HostButton
@onready var join_button: Button = %JoinButton
@onready var status_label: Label = %StatusLabel


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	name_edit.text = Network.player_name
	port_edit.text = str(Network.DEFAULT_PORT)
	host_button.pressed.connect(_on_host)
	join_button.pressed.connect(_on_join)


func set_status(text: String) -> void:
	status_label.text = text


func set_busy(busy: bool) -> void:
	host_button.disabled = busy
	join_button.disabled = busy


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
