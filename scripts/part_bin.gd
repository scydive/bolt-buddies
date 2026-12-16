class_name PartBin
extends StaticBody3D
## A bin of one kind of part. Stand next to it and press E to pick one up.
## There's no limit: bins never run out.
##
## Some parts must be unlocked first (see Parts.PRICES and the Progress
## autoload). Until then the bin shows a padlock and the price, and E buys the
## part with the crew's bank, if there's enough in it.

## How close you need to be to grab a part.
const REACH := 2.2

@export var part_type: Parts.Type = Parts.Type.BLOCK

var _preview: Node3D
var _lock: Node3D
var _price_tag: Label3D

@onready var prompt: Label3D = $Prompt


func _ready() -> void:
	add_to_group("part_bins")
	prompt.visible = false
	_preview = Parts.build_preview(part_type)
	_preview.position = Vector3(0, 1.5, 0)
	_preview.scale = Vector3.ONE * 0.7
	add_child(_preview)

	_lock = _build_padlock()
	_lock.position = Vector3(0, 1.0, 0.62)
	add_child(_lock)
	_price_tag = Label3D.new()
	_price_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_price_tag.font_size = 44
	_price_tag.outline_size = 12
	_price_tag.modulate = Color(1, 0.85, 0.2)
	_price_tag.position = Vector3(0, 2.45, 0)
	add_child(_price_tag)

	Progress.changed.connect(_refresh)
	Progress.unlocked.connect(_on_unlocked)
	_refresh()


func _process(delta: float) -> void:
	_preview.rotate_y(delta * (1.0 if is_unlocked() else 0.3))


func is_unlocked() -> bool:
	return Progress.is_unlocked(part_type)


func can_reach(position_: Vector3) -> bool:
	return position_.distance_to(global_position) < REACH


func show_prompt(visible_: bool) -> void:
	prompt.visible = visible_
	_price_tag.visible = not is_unlocked() and not visible_


## The player pressed E here: take a part (returns true), or try to buy it.
func use() -> bool:
	if is_unlocked():
		return true
	if Progress.can_afford(part_type):
		Progress.request_unlock(part_type)
	return false


func _refresh() -> void:
	var name_ := Parts.NAMES[part_type] as String
	var price := Parts.price(part_type)
	if is_unlocked():
		prompt.text = "[E] %s" % name_
	elif Progress.can_afford(part_type):
		prompt.text = "[E] Unlock %s for $%d\n(bank: $%d)" % [name_, price, Progress.bank]
	else:
		prompt.text = "%s: $%d to unlock\n(bank: $%d - bring home more loot!)" \
				% [name_, price, Progress.bank]
	_price_tag.text = "$%d" % price
	_price_tag.visible = not is_unlocked() and not prompt.visible
	_lock.visible = not is_unlocked()
	_set_dim(_preview, not is_unlocked())


func _on_unlocked(type: int) -> void:
	if type != part_type:
		return
	_refresh()
	Effects.confetti(global_position + Vector3.UP * 1.5)
	Sfx.play("cash", global_position + Vector3.UP * 1.5)


## Locked parts are shown dark and see-through.
func _set_dim(node: Node, dim: bool) -> void:
	for child in node.get_children():
		if child is GeometryInstance3D:
			child.transparency = 0.55 if dim else 0.0
		_set_dim(child, dim)


static func _build_padlock() -> Node3D:
	var root := Node3D.new()
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(1.0, 0.8, 0.25)
	metal.metallic = 0.8
	metal.roughness = 0.35
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.4, 0.32, 0.1)
	body.mesh = box
	body.material_override = metal
	root.add_child(body)
	var shackle := MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.09
	ring.outer_radius = 0.14
	shackle.mesh = ring
	shackle.material_override = metal
	shackle.rotation_degrees = Vector3(90, 0, 0)
	shackle.position = Vector3(0, 0.18, 0)
	root.add_child(shackle)
	return root
