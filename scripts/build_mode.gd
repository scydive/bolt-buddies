class_name BuildMode
extends Control
## Garage build mode: build the vehicle (or trailer) from above with the mouse,
## instead of carrying parts over by hand.
##
## Press B near the vehicle in the garage. The camera leaves your bean and
## circles the vehicle; the mouse cursor shows. Pick a part from the bar at
## the bottom (or 1-9, 0), and a see-through copy follows the cursor, flat
## against whatever surface it's over: green fits, red doesn't.
##
##   LMB                place          RMB click   take the part off
##   RMB drag           circle round   MMB drag    slide the view (or WASD)
##   Wheel              zoom           MMB click   pick up that part's type and turn
##   Q / E              turn (yaw)     R / F       tip forward / back (pitch)
##   Z / C              roll           Shift       turn in 15 degree steps, not 90
##   T                  straighten     G           snap: 1 m, 0.5 m, 0.25 m, free
##   M                  mirror (left and right at once)
##   Ctrl+Z             undo           Tab         switch vehicle / trailer
##   B or Esc           done
##
## Everyone can build at once: each change is a request to the host like any
## other (Vehicle.request_place / request_take), which checks it fits. Parts
## come from the crew's unlocked parts; a locked part in the bar can be
## unlocked from the bank right there, like at the bins.
##
## Only the local player's machine has one of these (main.gd makes it).

signal closed

const ORBIT_SPEED := 0.006
const PAN_SPEED := 8.0 # m/s with WASD
const ZOOM_STEP := 1.12
const MIN_DISTANCE := 3.0
const MAX_DISTANCE := 30.0
const MIN_PITCH := -1.45
const MAX_PITCH := 0.35
## How far the view may slide from the vehicle's middle (m).
const MAX_PAN := 8.0
## Mouse travel (px) that turns a click into a drag.
const DRAG_THRESHOLD := 6.0
const SNAP_STEPS: Array[float] = [1.0, 0.5, 0.25, 0.0]
const COARSE_TURN := PI * 0.5
const FINE_TURN := PI / 12.0
## How far the cursor ray reaches (m).
const RAY_LENGTH := 80.0
const HOVER_COLOR := Color(1.0, 1.0, 1.0, 0.18)
## Parts in the bar: the body row (keys 1-9, then 0), then the gear row
## (Shift + 1-9).
const PALETTE: Array[int] = [
	Parts.Type.BLOCK, Parts.Type.SLAB, Parts.Type.SMALL_BLOCK, Parts.Type.RAMP, Parts.Type.WEDGE,
	Parts.Type.CORNER, Parts.Type.CURVE, Parts.Type.BEAM, Parts.Type.PANEL, Parts.Type.SEAT,
	Parts.Type.WHEEL, Parts.Type.BIG_WHEEL, Parts.Type.BOOSTER, Parts.Type.TURBO,
	Parts.Type.WINCH, Parts.Type.HITCH,
]
const ROW_LENGTH := 10

var active := false
## The vehicle the camera circles. (You can build on any vehicle the cursor is over.)
var vehicle: Vehicle = null
var selected: int = Parts.Type.BLOCK
## How the next part is turned, in the vehicle's space.
var turn := Basis()
var snap_index := 0
var mirror := false
## For tests (headless runs have no mouse): where the cursor is, if set.
var test_mouse: Variant = null

## What the cursor is over this frame.
var aim_vehicle: Vehicle = null
var aim_placement := Transform3D()
var aim_fits := false
## The part under the cursor (to take or pick), or -1.
var aim_part := -1
## The raw ray hit (for tests).
var last_hit := {}

var _camera: Camera3D
var _yaw := PI * 0.75
var _pitch := -0.55
var _distance := 7.0
## Where the camera looks, in the vehicle's space.
var _focus := Vector3(0, 0.5, 0)
## What we did, newest last, for Ctrl+Z: each an Array of
## {placed: bool, vehicle, type, placement}.
var _undo: Array = []
var _press_position := {} # mouse button -> where it went down
var _dragged := {} # mouse button -> moved far enough to be a drag

var _ghost: Node3D
var _mirror_ghost: Node3D
var _hover: Node3D
var _ghost_type := -1
var _hover_key := []
var _ghost_material: StandardMaterial3D
var _hover_material: StandardMaterial3D

var _title: Label
var _status: Label
var _bar: GridContainer
var _buttons := {} # part type -> Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()
	_ghost_material = _see_through(Color.WHITE)
	_hover_material = _see_through(HOVER_COLOR)
	_build_ui()
	Progress.changed.connect(_refresh_bar)


# --- Opening and closing ------------------------------------------------------

## Start building on `target`.
func open(target: Vehicle) -> void:
	if active or target == null:
		return
	active = true
	vehicle = target
	Settings.building = true
	_camera = Camera3D.new()
	_camera.fov = Settings.fov
	_camera.top_level = true
	get_tree().current_scene.add_child(_camera)
	_camera.make_current()
	_show_own_bean(false) # It would stand in the way of the view.
	get_tree().set_group("hub_cutaway", "visible", false) # The garage's roof and walls too.
	_focus = Vector3(0, 0.5, 0)
	_undo.clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show()
	_refresh_bar()
	_update_camera(0.0)


func close() -> void:
	if not active:
		return
	active = false
	Settings.building = false
	_free_ghosts()
	if _camera:
		_camera.queue_free()
		_camera = null
	var me := _me()
	if me:
		me.camera.make_current()
	_show_own_bean(true)
	get_tree().set_group("hub_cutaway", "visible", true)
	hide()
	if not Settings.menu_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	closed.emit()


## May we build on this vehicle now? It must stand still in the garage.
static func can_build_on(target: Vehicle) -> bool:
	return target != null and target.frame_velocity.length() < 1.5 \
			and target.global_position.z > Main.LEVEL_OFFSET.z + 2.0


# --- Every frame --------------------------------------------------------------

func _process(delta: float) -> void:
	if not active:
		return
	if not is_instance_valid(vehicle) or not can_build_on(vehicle) or _me() == null:
		close()
		return
	if not Settings.menu_open:
		_pan_with_keys(delta)
	_update_camera(delta)
	_update_aim()
	_update_ghosts()
	_update_status()


func _pan_with_keys(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input == Vector2.ZERO:
		return
	var move := Basis(Vector3.UP, _yaw) * Vector3(input.x, 0, input.y)
	_focus += move * PAN_SPEED * delta * clampf(_distance / 9.0, 0.5, 2.0)
	_clamp_focus()


func _clamp_focus() -> void:
	_focus.x = clampf(_focus.x, -MAX_PAN, MAX_PAN)
	_focus.y = clampf(_focus.y, -1.0, 4.0)
	_focus.z = clampf(_focus.z, -MAX_PAN, MAX_PAN)


func _update_camera(_delta: float) -> void:
	if not _camera:
		return
	var frame := vehicle.get_global_transform_interpolated()
	# Circle in the vehicle's space, but keep the horizon level.
	var heading := Basis(Vector3.UP, atan2(frame.basis.z.x, frame.basis.z.z))
	var look_at_point := frame * _focus
	var offset := heading * (Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch) * Vector3(0, 0, _distance))
	_camera.global_position = look_at_point + offset
	_camera.look_at(look_at_point, Vector3.UP)


func _mouse_position() -> Vector2:
	if test_mouse != null:
		return test_mouse
	return get_viewport().get_mouse_position()


## What's under the cursor: which vehicle and part, and where the selected part
## would go.
func _update_aim() -> void:
	aim_vehicle = null
	aim_part = -1
	aim_fits = false
	if get_viewport().gui_get_hovered_control() != null and test_mouse == null:
		return # Over the part bar.
	var mouse := _mouse_position()
	var from := _camera.project_ray_origin(mouse)
	var to := from + _camera.project_ray_normal(mouse) * RAY_LENGTH
	var query := PhysicsRayQueryParameters3D.create(from, to, Player.WALKABLE_MASK)
	var hit := _camera.get_world_3d().direct_space_state.intersect_ray(query)
	last_hit = hit
	if hit.is_empty():
		return
	var target := _vehicle_of(hit.collider)
	if target == null or not can_build_on(target):
		return
	aim_vehicle = target
	var to_local := target.frame_transform.affine_inverse()
	var point: Vector3 = to_local * hit.position
	var normal: Vector3 = (to_local.basis * hit.normal).normalized()
	var against := target.part_of_shape(hit.collider, hit.shape)
	aim_part = against if against >= 0 else target.part_at_point(point + normal * 0.3)
	aim_placement = target.placement_against(selected, point, normal, against, turn,
			SNAP_STEPS[snap_index])
	aim_fits = Progress.is_unlocked(selected) and target.can_place_part(selected, aim_placement)
	if aim_fits and mirror:
		var twin := mirrored(aim_placement)
		if not _same_spot(twin, aim_placement):
			aim_fits = _twin_fits(target, aim_placement, twin)


## Does `twin` fit too, once `first` is on? (They may hold on to each other.)
func _twin_fits(target: Vehicle, first: Transform3D, twin: Transform3D) -> bool:
	if target.can_place_part(selected, twin):
		return true
	# Mirrored parts often only touch each other in the middle: check with the
	# first one in place, for pretend.
	var id := -1000
	target.parts[id] = {type = selected, placement = Parts.clean_placement(selected, first)}
	var fits := target.can_place_part(selected, twin)
	target.parts.erase(id)
	return fits


static func _vehicle_of(collider: Object) -> Vehicle:
	if collider is Vehicle:
		return collider
	if collider is Node and collider.is_in_group("rideable"):
		return collider.get_meta("ride_frame", null) as Vehicle
	return null


## The same placement, mirrored left to right (across the vehicle's middle).
static func mirrored(placement: Transform3D) -> Transform3D:
	var flip := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))
	return Transform3D(flip * placement.basis * flip,
			Vector3(-placement.origin.x, placement.origin.y, placement.origin.z))


static func _same_spot(a: Transform3D, b: Transform3D) -> bool:
	return a.origin.distance_to(b.origin) < 0.05


# --- Input --------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not active or Settings.menu_open:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if _handle_key(event):
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not active or Settings.menu_open:
		return
	if event is InputEventMouseButton:
		_handle_mouse_button(event)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event)


func _handle_key(event: InputEventKey) -> bool:
	var key := event.physical_keycode
	var step := FINE_TURN if event.shift_pressed else COARSE_TURN
	if event.ctrl_pressed and key == KEY_Z:
		undo()
		return true
	match key:
		KEY_B:
			close()
		KEY_TAB:
			_switch_vehicle()
		KEY_Q:
			rotate_turn(Vector3.UP, step)
		KEY_E:
			rotate_turn(Vector3.UP, -step)
		KEY_R:
			rotate_turn(Vector3.RIGHT, step)
		KEY_F:
			rotate_turn(Vector3.RIGHT, -step)
		KEY_Z:
			rotate_turn(Vector3.BACK, step)
		KEY_C:
			rotate_turn(Vector3.BACK, -step)
		KEY_T:
			turn = Basis()
		KEY_G:
			snap_index = (snap_index + 1) % SNAP_STEPS.size()
		KEY_M:
			mirror = not mirror
		KEY_X, KEY_DELETE:
			take_aimed()
		KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
			_cycle(1 if key == KEY_BRACKETRIGHT else -1)
		_:
			if key >= KEY_0 and key <= KEY_9:
				var index := 9 if key == KEY_0 else key - KEY_1
				if event.shift_pressed:
					index += ROW_LENGTH
				if index < PALETTE.size():
					select(PALETTE[index])
				return true
			return false
	Sfx.play_ui("tick")
	return true


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			_distance = maxf(_distance / ZOOM_STEP, MIN_DISTANCE)
			return
		MOUSE_BUTTON_WHEEL_DOWN:
			_distance = minf(_distance * ZOOM_STEP, MAX_DISTANCE)
			return
	if event.pressed:
		_press_position[event.button_index] = event.position
		_dragged[event.button_index] = false
		return
	if _dragged.get(event.button_index, true):
		return # A drag (or a press we didn't see): not a click.
	_dragged[event.button_index] = true
	match event.button_index:
		MOUSE_BUTTON_LEFT:
			place_aimed()
		MOUSE_BUTTON_RIGHT:
			take_aimed()
		MOUSE_BUTTON_MIDDLE:
			pick_aimed()


func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	for button: int in _press_position:
		if not _dragged.get(button, true) \
				and event.position.distance_to(_press_position[button]) > DRAG_THRESHOLD:
			_dragged[button] = true
	if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw -= event.relative.x * ORBIT_SPEED * Settings.mouse_sensitivity
		var vertical: float = event.relative.y * (-1.0 if Settings.invert_y else 1.0)
		_pitch = clampf(_pitch - vertical * ORBIT_SPEED * Settings.mouse_sensitivity, MIN_PITCH, MAX_PITCH)
	elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		var right := _camera.global_basis.x
		var up := _camera.global_basis.y
		var to_local := vehicle.frame_transform.basis.inverse()
		var scale_ := _distance * 0.0015
		_focus += to_local * (-right * event.relative.x + up * event.relative.y) * scale_
		_clamp_focus()


# --- Actions ------------------------------------------------------------------

## The next (or previous) unlocked part in the bar.
func _cycle(direction: int) -> void:
	var index := PALETTE.find(selected)
	for step in PALETTE.size():
		index = posmod(index + direction, PALETTE.size())
		if Progress.is_unlocked(PALETTE[index]):
			select(PALETTE[index])
			return


func select(type: int) -> void:
	if not Parts.NAMES.has(type):
		return
	if not Progress.is_unlocked(type):
		if Progress.can_afford(type):
			Progress.request_unlock(type) # Like at the bins.
		else:
			Sfx.play_ui("thud")
			return
	selected = type
	_refresh_bar()


## Turn the next part by `angle` about the vehicle's `axis`.
func rotate_turn(axis: Vector3, angle: float) -> void:
	turn = (Basis(axis, angle) * turn).orthonormalized()
	# Keep whole quarter turns exact.
	for i in 3:
		turn[i] = turn[i].snapped(Vector3.ONE * 0.0001)
	turn = turn.orthonormalized()


func place_aimed() -> void:
	if aim_vehicle == null or not aim_fits:
		Sfx.play_ui("thud")
		return
	var done := [_place(aim_vehicle, selected, aim_placement)]
	if mirror:
		var twin := mirrored(aim_placement)
		if not _same_spot(twin, aim_placement):
			done.append(_place(aim_vehicle, selected, twin))
	_undo.append(done)


func take_aimed() -> void:
	if aim_vehicle == null or not aim_vehicle.parts.has(aim_part):
		return
	var target := aim_vehicle
	var part: Dictionary = target.parts[aim_part]
	var done := [_take(target, aim_part)]
	if mirror:
		var twin := target.part_matching(part.type, mirrored(part.placement))
		if twin >= 0 and twin != aim_part:
			done.append(_take(target, twin))
	_undo.append(done)


## Pick up the type and turn of the part under the cursor.
func pick_aimed() -> void:
	if aim_vehicle == null or not aim_vehicle.parts.has(aim_part):
		return
	var part: Dictionary = aim_vehicle.parts[aim_part]
	if Progress.is_unlocked(part.type):
		selected = part.type
		turn = part.placement.basis.orthonormalized()
		_refresh_bar()
		Sfx.play_ui("tick")


func _place(target: Vehicle, type: int, placement: Transform3D) -> Dictionary:
	target.request_place(type, placement)
	return {placed = true, vehicle = target, type = type, placement = placement}


func _take(target: Vehicle, id: int) -> Dictionary:
	var part: Dictionary = target.parts[id]
	target.request_take(id)
	return {placed = false, vehicle = target, type = part.type, placement = part.placement}


## Take back the last thing we did (put back what we took, take off what we put on).
func undo() -> void:
	if _undo.is_empty():
		Sfx.play_ui("thud")
		return
	var done: Array = _undo.pop_back()
	for action: Dictionary in done:
		var target: Vehicle = action.vehicle
		if not is_instance_valid(target):
			continue
		if action.placed:
			var id := target.part_matching(action.type, action.placement)
			if id >= 0:
				target.request_take(id)
		else:
			target.request_place(action.type, action.placement)
	Sfx.play_ui("tick")


func _switch_vehicle() -> void:
	var options := []
	for candidate: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if can_build_on(candidate) and candidate.get_parent() == get_tree().current_scene:
			options.append(candidate)
	if options.size() < 2:
		return
	vehicle = options[(options.find(vehicle) + 1) % options.size()]
	_focus = Vector3(0, 0.5, 0)


# --- Ghosts -------------------------------------------------------------------

func _update_ghosts() -> void:
	if _ghost_type != selected:
		_free_ghosts()
		_ghost_type = selected
		_ghost = _make_preview(selected, _ghost_material)
		_mirror_ghost = _make_preview(selected, _ghost_material)
	var offset := Transform3D(Basis(), -Parts.cell_to_local(Vector3i.ZERO))
	_ghost.visible = aim_vehicle != null
	_mirror_ghost.visible = false
	if aim_vehicle:
		var frame := aim_vehicle.get_global_transform_interpolated()
		_ghost.global_transform = frame * aim_placement * offset
		_ghost_material.albedo_color = Player.GHOST_OK_COLOR if aim_fits else Player.GHOST_BAD_COLOR
		var twin := mirrored(aim_placement)
		if mirror and not _same_spot(twin, aim_placement):
			_mirror_ghost.visible = true
			_mirror_ghost.global_transform = frame * Parts.clean_placement(selected, twin) * offset
	# A faint highlight on the part under the cursor (what RMB would take).
	var key := [aim_vehicle, aim_part, aim_vehicle.parts[aim_part].type] \
			if aim_vehicle and aim_vehicle.parts.has(aim_part) else []
	if key != _hover_key:
		if _hover:
			_hover.queue_free()
			_hover = null
		_hover_key = key
		if not key.is_empty():
			_hover = _make_preview(key[2], _hover_material)
	if _hover and not key.is_empty():
		var placement: Transform3D = aim_vehicle.parts[aim_part].placement
		_hover.global_transform = aim_vehicle.get_global_transform_interpolated() * placement \
				* Transform3D(Basis().scaled(Vector3.ONE * 1.04), Vector3.ZERO) * offset


func _make_preview(type: int, material: Material) -> Node3D:
	var preview := Parts.build_preview(type)
	preview.top_level = true
	for mesh: MeshInstance3D in preview.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(preview)
	return preview


func _free_ghosts() -> void:
	for node: Node3D in [_ghost, _mirror_ghost, _hover]:
		if is_instance_valid(node):
			node.queue_free()
	_ghost = null
	_mirror_ghost = null
	_hover = null
	_ghost_type = -1
	_hover_key = []


static func _see_through(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


# --- On screen ----------------------------------------------------------------

func _build_ui() -> void:
	var top := VBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = 40
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	_title = _label(30)
	top.add_child(_title)
	var help := _label(17)
	help.text = "LMB place   RMB take (drag: look round)   MMB pick (drag: slide)   Wheel zoom   WASD move\n" \
			+ "1-0 / Shift+1-6 / [ ] part   Q/E turn   R/F tip   Z/C roll   Shift fine   T straighten   G snap   M mirror   Ctrl+Z undo   Tab other vehicle   B done"
	top.add_child(help)
	_status = _label(20)
	top.add_child(_status)

	var bottom := PanelContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_bottom = -16
	add_child(bottom)
	_bar = GridContainer.new()
	_bar.columns = ROW_LENGTH
	_bar.add_theme_constant_override("h_separation", 5)
	_bar.add_theme_constant_override("v_separation", 5)
	bottom.add_child(_bar)
	for i in PALETTE.size():
		var type := PALETTE[i]
		var button := Button.new()
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(104, 46)
		button.add_theme_font_size_override("font_size", 14)
		button.pressed.connect(select.bind(type))
		_bar.add_child(button)
		_buttons[type] = button
	_refresh_bar()


func _label(size: int) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _refresh_bar() -> void:
	for i in PALETTE.size():
		var type := PALETTE[i]
		var button: Button = _buttons.get(type)
		if button == null:
			continue
		var column := i % ROW_LENGTH
		var key := "0" if column == 9 else str(column + 1)
		if i >= ROW_LENGTH:
			key = "Shift+" + key
		var name_: String = Parts.NAMES[type]
		if Progress.is_unlocked(type):
			button.text = "%s\n%s" % [key, name_]
			button.modulate = Color.WHITE
		else:
			button.text = "%s  $%d\n%s" % [key, Parts.price(type), name_]
			button.modulate = Color(1, 1, 1, 0.9) if Progress.can_afford(type) else Color(1, 1, 1, 0.45)
		button.set_pressed_no_signal(type == selected)
		if type == selected:
			button.modulate = Color(1.0, 0.82, 0.3) # The one in use stands out.
		button.tooltip_text = "Unlock for $%d" % Parts.price(type) if not Progress.is_unlocked(type) else ""


func _update_status() -> void:
	var is_trailer := vehicle.is_trailer
	_title.text = "BUILD MODE  -  %s" % ("Trailer" if is_trailer else "Vehicle")
	var snap := SNAP_STEPS[snap_index]
	var degrees := turn.get_euler(EULER_ORDER_YXZ) * (180.0 / PI)
	_status.text = "%s   |   Snap: %s   |   Mirror: %s   |   Turn: %d / %d / %d   |   Mass: %d kg" % [
			Parts.NAMES[selected], ("%s m" % snap) if snap > 0.0 else "free", "on" if mirror else "off",
			roundi(degrees.y), roundi(degrees.x), roundi(degrees.z), roundi(vehicle.mass)]


## Only on our own screen: everyone else still sees our bean standing there.
func _show_own_bean(on: bool) -> void:
	var me := _me()
	if me:
		me.model.visible = on
		me.name_label.visible = on


func _me() -> Player:
	var players := get_tree().current_scene.get_node_or_null("Players")
	return players.get_node_or_null(str(multiplayer.get_unique_id())) as Player if players else null
