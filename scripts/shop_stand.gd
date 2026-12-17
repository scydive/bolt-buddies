class_name ShopStand
extends HubStand
## A shop counter in the garage, under a striped awning with a sign on top:
## walk up and press E to open its shop (see ShopScreen). Something spins on
## the counter to show what it sells.
##
##   PARTS     vehicle parts, unlocked with the crew's bank
##   ITEMS     crew gear (ShopCatalog.ITEMS), with the crew's bank
##   WARDROBE  hats and colours, with your own coins (see Wardrobe)
##
## main.gd makes them (no scene file). The counter faces +Z.

enum Kind { PARTS, ITEMS, WARDROBE }

const TITLES := {Kind.PARTS: "PARTS", Kind.ITEMS: "GEAR", Kind.WARDROBE: "WARDROBE"}
const PROMPTS := {Kind.PARTS: "[E] Part shop", Kind.ITEMS: "[E] Gear shop", Kind.WARDROBE: "[E] Wardrobe"}
const STRIPES := {
	Kind.PARTS: Color(0.9, 0.45, 0.15),
	Kind.ITEMS: Color(0.2, 0.6, 0.35),
	Kind.WARDROBE: Color(0.75, 0.35, 0.8),
}
const WIDTH := 2.8
const WOOD := Color(0.55, 0.38, 0.22)

var kind := Kind.PARTS
var _display: Node3D


func _ready() -> void:
	var counter := _box(Vector3(WIDTH, 1.0, 0.9), WOOD)
	counter.position = Vector3(0, 0.5, 0)
	add_child(counter)
	var top := _box(Vector3(WIDTH + 0.1, 0.06, 1.0), WOOD.lightened(0.25))
	top.position = Vector3(0, 1.03, 0)
	add_child(top)
	for x: float in [-WIDTH * 0.5 + 0.1, WIDTH * 0.5 - 0.1]:
		var post := _box(Vector3(0.12, 2.9, 0.12), WOOD.darkened(0.25))
		post.position = Vector3(x, 1.45, -0.4)
		add_child(post)
	# The awning: stripes, sloping down to the front.
	var stripes := 7
	for i in stripes:
		var stripe := _box(Vector3(WIDTH / stripes + 0.001, 0.05, 1.5),
				STRIPES[kind] if i % 2 == 0 else Color(0.97, 0.95, 0.9))
		stripe.position = Vector3(-WIDTH * 0.5 + (i + 0.5) * WIDTH / stripes, 2.85, 0.15)
		stripe.rotation.x = 0.25
		add_child(stripe)
	var board := _box(Vector3(WIDTH * 0.8, 0.5, 0.08), Color(0.97, 0.95, 0.9))
	board.position = Vector3(0, 3.35, -0.4)
	add_child(board)
	var title := _label(80, Color(0.25, 0.15, 0.05), TITLES[kind])
	title.outline_size = 0
	title.position = Vector3(0, 3.35, -0.35)
	add_child(title)
	_add_collision(Vector3(WIDTH, 1.1, 0.9), Vector3(0, 0.55, 0))

	_display = _make_display()
	_display.position = Vector3(0, 1.45, 0)
	add_child(_display)
	_make_prompt(PROMPTS[kind], Vector3(0, 1.9, 0.9))


func _process(delta: float) -> void:
	super(delta)
	_display.rotate_y(delta * 0.8)


func _make_display() -> Node3D:
	match kind:
		Kind.PARTS:
			var preview := Parts.build_preview(Parts.Type.TURBO)
			preview.scale = Vector3.ONE * 0.6
			return preview
		Kind.ITEMS:
			var holder := Node3D.new()
			var wrench := Tools.build_look(Tools.Tool.WRENCH)
			wrench.scale = Vector3.ONE * 2.6
			wrench.rotation = Vector3(PI * 0.5, 0, 0) # Standing up.
			holder.add_child(wrench)
			return holder
		_:
			# A crown on a little stand.
			var holder := Node3D.new()
			var stand := _box(Vector3(0.12, 0.4, 0.12), Color(0.3, 0.3, 0.33))
			stand.position = Vector3(0, -0.2, 0)
			holder.add_child(stand)
			var crown := BeanBody.build_hat("crown")
			crown.position = Vector3(0, -0.98, 0)
			crown.scale = Vector3.ONE * 1.6
			holder.add_child(crown)
			return holder
