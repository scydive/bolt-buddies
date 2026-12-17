class_name ShopScreen
extends Control
## The shop list, opened at a shop counter in the garage (see ShopStand):
##
##   Part shop  vehicle parts that cost money (Parts.PRICES), unlocked for the
##              whole crew with the crew's bank. The host checks and pays.
##   Gear shop  crew gear (ShopCatalog.ITEMS), the same way.
##   Wardrobe   hats and colours, bought with your own coins and kept on your
##              own computer (see Wardrobe). Point at one to try it on in the
##              preview; click to buy it, or to wear one you own.
##
## Esc or Close shuts it. main.gd owns it.

const GOLD := Color(1, 0.85, 0.2)
const SOFT := Color(1, 0.95, 0.8)
const DIM := Color(0.75, 0.72, 0.66)
const GREEN := Color(0.55, 0.95, 0.6)

var kind := ShopStand.Kind.PARTS

var _title: Label
var _subtitle: Label
var _cards: VBoxContainer
var _footer: Label
var _preview_box: Control
var _preview_bean: BeanBody
## What the wardrobe preview shows instead of what you wear (pointing at a card).
var _trying := {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	_title = _label(36, GOLD)
	box.add_child(_title)
	_subtitle = _label(17, SOFT)
	box.add_child(_subtitle)
	box.add_child(HSeparator.new())

	var middle := HBoxContainer.new()
	middle.add_theme_constant_override("separation", 16)
	box.add_child(middle)
	_preview_box = _make_preview()
	middle.add_child(_preview_box)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(640, 430)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	middle.add_child(scroll)
	_cards = VBoxContainer.new()
	_cards.add_theme_constant_override("separation", 8)
	_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_cards)

	box.add_child(HSeparator.new())
	var bottom := HBoxContainer.new()
	box.add_child(bottom)
	_footer = _label(20, GOLD)
	_footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_footer)
	var close := Button.new()
	close.text = "  Close (Esc)  "
	close.add_theme_font_size_override("font_size", 20)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(close_screen)
	bottom.add_child(close)
	hide()
	Progress.changed.connect(_refill)
	Wardrobe.changed.connect(_refill)


func open_screen(kind_: ShopStand.Kind) -> void:
	kind = kind_
	_trying = {}
	_fill()
	show()
	Settings.menu_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_screen() -> void:
	if not visible:
		return
	hide()
	Settings.menu_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close_screen()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if visible and _preview_bean:
		_preview_bean.rotate_y(delta * 0.7)


func _refill() -> void:
	if visible:
		_fill()


func _fill() -> void:
	for child in _cards.get_children():
		child.queue_free()
	_preview_box.visible = kind == ShopStand.Kind.WARDROBE
	match kind:
		ShopStand.Kind.PARTS:
			_title.text = "PART SHOP"
			_subtitle.text = "Unlock parts for the whole crew, paid from the crew's bank."
			var types := Parts.PRICES.keys()
			types.sort_custom(func(a: int, b: int) -> bool: return Parts.price(a) < Parts.price(b))
			for type: int in types:
				var owned := Progress.is_unlocked(type)
				_cards.add_child(_card(Parts.NAMES[type], ShopCatalog.PART_ABOUT.get(type, ""),
						"Unlocked" if owned else _dollars(Parts.price(type)),
						owned or not Progress.can_afford(type), owned,
						Progress.request_unlock.bind(type)))
			_footer.text = "Crew bank: $%d" % Progress.bank
		ShopStand.Kind.ITEMS:
			_title.text = "GEAR SHOP"
			_subtitle.text = "Gear for the whole crew, for good. Paid from the crew's bank."
			for id: String in ShopCatalog.ITEMS:
				var item: Dictionary = ShopCatalog.ITEMS[id]
				var owned := Progress.has_item(id)
				_cards.add_child(_card(item.name, item.about,
						"Owned" if owned else _dollars(item.price),
						owned or Progress.bank < int(item.price), owned,
						Progress.request_item.bind(id)))
			_footer.text = "Crew bank: $%d" % Progress.bank
		ShopStand.Kind.WARDROBE:
			_title.text = "WARDROBE"
			_subtitle.text = "Your own look, bought with your own coins. Point at one to try it on."
			_cards.add_child(_heading("Hats"))
			for id: String in ShopCatalog.HATS:
				_cards.add_child(_cosmetic_card("hat", id))
			_cards.add_child(_heading("Colours"))
			for id: String in ShopCatalog.COLORS:
				_cards.add_child(_cosmetic_card("color", id))
			_footer.text = "Your coins: %d   (earned at every finish)" % Wardrobe.coins
			_update_preview()


func _cosmetic_card(kind_: String, id: String) -> Control:
	var owned := Wardrobe.owns(kind_, id)
	var worn := Wardrobe.is_worn(kind_, id)
	var price := ShopCatalog.cosmetic_price(kind_, id)
	var button_text := "Wearing" if worn else ("Wear" if owned else "%d coins" % price)
	var card := _card(ShopCatalog.cosmetic_name(kind_, id), "", button_text,
			worn or (not owned and Wardrobe.coins < price), worn,
			func() -> void: Wardrobe.buy(kind_, id), true)
	if kind_ == "color" and id != "" and id != "rainbow":
		var swatch := ColorRect.new()
		swatch.color = ShopCatalog.COLORS[id].color
		swatch.custom_minimum_size = Vector2(28, 28)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var row := card.get_child(0) as HBoxContainer
		row.add_child(swatch)
		row.move_child(swatch, 0)
	card.mouse_entered.connect(func() -> void:
		_trying = {kind = kind_, id = id}
		_update_preview())
	card.mouse_exited.connect(func() -> void:
		if _trying.get("id") == id and _trying.get("kind") == kind_:
			_trying = {}
			_update_preview())
	return card


## One row: name (and what it does), and a button to buy it.
func _card(title: String, about: String, button_text: String, disabled: bool, done: bool,
		on_press: Callable, compact := false) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	panel.add_child(row)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	var name_label := _label(18 if compact else 22, GREEN if done else GOLD, title)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	text.add_child(name_label)
	if about != "":
		var about_label := _label(16, SOFT, about)
		about_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		about_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_child(about_label)
	var buy := Button.new()
	buy.focus_mode = Control.FOCUS_NONE
	buy.custom_minimum_size = Vector2(130, 0)
	buy.add_theme_font_size_override("font_size", 18)
	buy.text = button_text
	buy.disabled = disabled
	buy.pressed.connect(on_press)
	row.add_child(buy)
	return panel


func _heading(text: String) -> Label:
	var label := _label(22, SOFT, text)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return label


# --- Wardrobe preview --------------------------------------------------------

func _make_preview() -> Control:
	var container := SubViewportContainer.new()
	container.custom_minimum_size = Vector2(240, 430)
	container.stretch = true
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	container.add_child(viewport)
	var camera := Camera3D.new()
	camera.fov = 35.0
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0, 1.5, -4.2), Vector3(0, 1.2, 0))
	var light := DirectionalLight3D.new()
	viewport.add_child(light)
	light.look_at_from_position(Vector3(1, 3, -2), Vector3.ZERO)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	environment.environment.ambient_light_energy = 0.6
	viewport.add_child(environment)
	_preview_bean = BeanBody.new()
	viewport.add_child(_preview_bean)
	return container


func _update_preview() -> void:
	if _preview_bean == null:
		return
	var hat := Wardrobe.hat
	var color := Wardrobe.color
	if _trying.get("kind") == "hat":
		hat = _trying.id
	elif _trying.get("kind") == "color":
		color = _trying.id
	_preview_bean.set_hat(hat)
	_preview_bean.rainbow = color == "rainbow"
	if color == "" or color == "rainbow":
		_preview_bean.color = Player.default_color(multiplayer.get_unique_id() \
				if multiplayer.has_multiplayer_peer() else 1)
	else:
		_preview_bean.color = ShopCatalog.COLORS[color].color


static func _dollars(amount: int) -> String:
	return "$%d" % amount


func _label(size: int, color: Color, text := "") -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label
