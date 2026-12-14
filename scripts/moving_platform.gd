extends AnimatableBody3D
## A test "vehicle" that drives a figure-8 loop, turning as it goes.
##
## Its position is calculated from the shared network clock, so it is in the
## same place on every machine without sending any network data at all.
## Use it to check that players can ride something that moves and turns.
## (The real vehicle in week 2 will be a physics body simulated by the host.)

@export var loop_size := Vector2(14.0, 8.0)
@export var seconds_per_loop := 24.0
@export var bob_height := 0.3

var _origin: Vector3


func _ready() -> void:
	add_to_group("rideable")
	_origin = global_position
	# With sync_to_physics on, characters standing on us are carried along.
	sync_to_physics = true


func _physics_process(_delta: float) -> void:
	global_transform = transform_at(Network.get_time())


func transform_at(time: float) -> Transform3D:
	var w := TAU / seconds_per_loop
	var a := w * time
	var pos := _origin + Vector3(
			sin(a) * loop_size.x,
			sin(a * 4.0) * bob_height,
			sin(a * 2.0) * loop_size.y)
	# Face the direction of travel (the derivative of the position).
	var dx := cos(a) * loop_size.x
	var dz := 2.0 * cos(a * 2.0) * loop_size.y
	var yaw := atan2(-dx, -dz)
	return Transform3D(Basis(Vector3.UP, yaw), pos)
