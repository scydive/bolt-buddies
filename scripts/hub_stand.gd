class_name HubStand
extends Node3D
## Something in the garage you walk up to and press E at: the mission board
## and the shop counters. Shows a prompt when you're close, then emits
## `opened`; main.gd opens the matching screen.

signal opened

## How close you must stand (m, along the ground).
var reach := 3.2
var _prompt: Label3D


func _make_prompt(text: String, at: Vector3) -> void:
	_prompt = _label(40, Color.WHITE, text)
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.position = at
	_prompt.no_depth_test = true
	_prompt.visible = false
	add_child(_prompt)


func _process(_delta: float) -> void:
	if _prompt:
		_prompt.visible = can_open()


## Is our own player standing here, free to use it?
func can_open() -> bool:
	if Settings.input_blocked():
		return false
	var me := _me()
	if me == null or me.is_busy():
		return false
	var flat := me.global_position - global_position
	flat.y = 0.0
	return flat.length() < reach


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and can_open():
		get_viewport().set_input_as_handled()
		opened.emit()


func _me() -> Player:
	var players := get_tree().current_scene.get_node_or_null("Players")
	if players == null or not multiplayer.has_multiplayer_peer():
		return null
	return players.get_node_or_null(str(multiplayer.get_unique_id())) as Player


## A solid box, so nobody walks through (centre `at`, in our space).
func _add_collision(size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	body.add_child(shape)
	add_child(body)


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
