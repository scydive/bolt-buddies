class_name PartBin
extends StaticBody3D
## A bin of one kind of part. Stand next to it and press E to pick one up.
## There's no limit: bins never run out.

## How close you need to be to grab a part.
const REACH := 2.2

@export var part_type: Parts.Type = Parts.Type.BLOCK

var _preview: Node3D

@onready var prompt: Label3D = $Prompt


func _ready() -> void:
	add_to_group("part_bins")
	prompt.text = "[E] %s" % Parts.NAMES[part_type]
	prompt.visible = false
	_preview = Parts.build_preview(part_type)
	_preview.position = Vector3(0, 1.5, 0)
	_preview.scale = Vector3.ONE * 0.7
	add_child(_preview)


func _process(delta: float) -> void:
	_preview.rotate_y(delta)


func can_reach(position_: Vector3) -> bool:
	return position_.distance_to(global_position) < REACH


func show_prompt(visible_: bool) -> void:
	prompt.visible = visible_
