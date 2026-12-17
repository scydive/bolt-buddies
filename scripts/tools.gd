class_name Tools
## The hand tools every player carries: pick one with 1, 2 or 3 (the same key
## again puts it away). Hands full of a part or loot? Then the tool waits.
##
##   ROPE     Click something to tie a rope to it, or hold the button to swing
##            a lasso and let go to throw it (the longer you swing, the further
##            it goes): it catches loot, players or the vehicle. Then walk off
##            with the other end (you can drag light things that way), and click
##            something else to tie that end too (near a winch: onto its drum).
##            Right-click a rope to untie it (or let go of the end you hold).
##            See ropes.gd.
##   WRENCH   Hold the left button on a dented part of the vehicle to fix it.
##   GRABBER  Click loot up to GRAB_REACH away to yank it towards you.

enum Tool { NONE, ROPE, WRENCH, GRABBER }

const NAMES := {
	Tool.NONE: "",
	Tool.ROPE: "Rope",
	Tool.WRENCH: "Wrench",
	Tool.GRABBER: "Grabber",
}
const HINTS := {
	Tool.ROPE: "Click: tie a rope to it  |  Hold & let go: throw a lasso  |  Right-click a rope: untie it",
	Tool.WRENCH: "Hold the left button on a dented part to fix it",
	Tool.GRABBER: "Click loot to yank it towards you",
}
const HOLDING_ROPE_HINT := "Click where to tie your end (a winch: onto its drum)  |  Right-click to let go"

## How far away you can use the rope and the wrench (m, from you).
const REACH := 6.5
## The grabber reaches further.
const GRAB_REACH := 14.0
## Seconds of holding the wrench on a part to fix it.
const WRENCH_TIME := 1.2
## Seconds between grabs.
const GRAB_COOLDOWN := 0.6
## Lasso: a press shorter than this is a click (tie it right here). Longer, you
## swing it, and after LASSO_CHARGE_TIME more it goes as far as it can (m/s).
const LASSO_TAP_TIME := 0.2
const LASSO_CHARGE_TIME := 0.9
const LASSO_MIN_SPEED := 8.0
const LASSO_MAX_SPEED := 15.0
## Thrown a bit upwards, so it arcs (m/s).
const LASSO_LIFT := 3.0

const ROPE_COLOR := Color(0.78, 0.62, 0.38)

## With the crew's gear from the item shop (see ShopCatalog.ITEMS).
const POWER_WRENCH_TIME := 0.5
const LONG_GRAB_REACH := 22.0
const LONG_GRAB_COOLDOWN := 0.35
const STRONG_ARM_MAX_SPEED := 21.0


static func wrench_time() -> float:
	return POWER_WRENCH_TIME if Progress.has_item("power_wrench") else WRENCH_TIME


static func grab_reach() -> float:
	return LONG_GRAB_REACH if Progress.has_item("long_grabber") else GRAB_REACH


static func grab_cooldown() -> float:
	return LONG_GRAB_COOLDOWN if Progress.has_item("long_grabber") else GRAB_COOLDOWN


static func lasso_max_speed() -> float:
	return STRONG_ARM_MAX_SPEED if Progress.has_item("strong_arm") else LASSO_MAX_SPEED


## What the tool looks like in your hand (about real size; it faces -Z).
static func build_look(tool: int) -> Node3D:
	var root := Node3D.new()
	match tool:
		Tool.ROPE:
			var coil := TorusMesh.new()
			coil.inner_radius = 0.1
			coil.outer_radius = 0.2
			coil.rings = 16
			coil.ring_segments = 8
			for i in 3: # A few loops side by side.
				root.add_child(_mesh(coil, ROPE_COLOR.darkened(i * 0.08),
						Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3((i - 1) * 0.05, 0, 0))))
		Tool.WRENCH:
			var steel := Color(0.72, 0.74, 0.78)
			var handle := BoxMesh.new()
			handle.size = Vector3(0.06, 0.04, 0.42)
			root.add_child(_mesh(handle, steel, Transform3D(Basis(), Vector3(0, 0, 0.05))))
			var head := TorusMesh.new()
			head.inner_radius = 0.035
			head.outer_radius = 0.085
			head.rings = 12
			head.ring_segments = 6
			root.add_child(_mesh(head, steel, Transform3D(Basis(), Vector3(0, 0, -0.2))))
			var grip := BoxMesh.new()
			grip.size = Vector3(0.075, 0.055, 0.16)
			root.add_child(_mesh(grip, Color(0.85, 0.2, 0.2), Transform3D(Basis(), Vector3(0, 0, 0.2))))
		Tool.GRABBER:
			var stick := CylinderMesh.new()
			stick.top_radius = 0.025
			stick.bottom_radius = 0.03
			stick.height = 0.6
			root.add_child(_mesh(stick, Color(0.95, 0.6, 0.15),
					Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, -0.05))))
			var claw := BoxMesh.new()
			claw.size = Vector3(0.035, 0.035, 0.14)
			for i in 3:
				var angle := TAU * i / 3.0
				root.add_child(_mesh(claw, Color(0.3, 0.3, 0.35),
						Transform3D(Basis(Vector3.FORWARD, angle) * Basis(Vector3.RIGHT, -0.35),
						Vector3(cos(angle), sin(angle), 0) * 0.04 + Vector3(0, 0, -0.38))))
			var trigger := BoxMesh.new()
			trigger.size = Vector3(0.05, 0.09, 0.1)
			root.add_child(_mesh(trigger, Color(0.3, 0.3, 0.35), Transform3D(Basis(), Vector3(0, -0.05, 0.2))))
	return root


static func _mesh(mesh: Mesh, color: Color, transform: Transform3D) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.6
	node.material_override = material
	node.transform = transform
	return node
