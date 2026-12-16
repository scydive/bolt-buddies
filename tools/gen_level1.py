#!/usr/bin/env python3
"""Writes scenes/level_1.tscn (Meadow Run). Usage: gen_level1.py <repo>

The route is made like a turtle drawing: straights and arcs, a point every
10 m, with the road's height a function of the distance. Pieces are placed by
distance along it (RoutePiece), so they follow the curve."""
import math, sys
repo = sys.argv[1]

START = (0.0, 0.0, 60.0)
# (length, turn in degrees: + is right)
SEGMENTS = [
    (230, 0), (80, 45), (60, 0), (160, 0), (100, -60), (140, 0), (80, 30),
    (150, 0), (80, -40), (120, 0), (60, 30), (140, 0),
]
STEP = 10.0

def smooth(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)

def road_height(s):
    # A hill: up 10 m over 370..440, over the top, down by 530.
    return 10.0 * (smooth(370, 440, s) - smooth(460, 530, s))

pts = []
x, z = START[0], START[2]
heading = 0.0
s = 0.0
pts.append((x, road_height(0), z))
for length, turn in SEGMENTS:
    n = int(round(length / STEP))
    for i in range(n):
        heading += math.radians(turn) / n * 0.5
        x += math.sin(heading) * STEP
        z -= math.cos(heading) * STEP
        heading += math.radians(turn) / n * 0.5
        s += STEP
        pts.append((x, road_height(s), z))
TOTAL = s

def f(v): return ("%.3f" % v).rstrip("0").rstrip(".") if abs(v) > 1e-6 else "0"

# Catmull-Rom handles.
curve = []
for i, p in enumerate(pts):
    a = pts[max(i - 1, 0)]
    b = pts[min(i + 1, len(pts) - 1)]
    t = [(b[k] - a[k]) / 6.0 for k in range(3)]
    if i == 0 or i == len(pts) - 1:
        t = [0, 0, 0]
    curve += [-t[0], -t[1], -t[2], t[0], t[1], t[2], p[0], p[1], p[2]]
curve_points = ", ".join(f(v) for v in curve)
tilts = ", ".join("0" for _ in pts)

# --- Pieces -------------------------------------------------------------------
nodes = []
def node(name, parent, typ="Node3D", script=None, props=None):
    out = f'\n[node name="{name}" type="{typ}" parent="{parent}"]\n'
    if script:
        out += f'script = ExtResource("{script}")\n'
    for k, v in (props or {}).items():
        out += f"{k} = {v}\n"
    nodes.append(out)

def piece(name, parent, distance, typ="Node3D", **props):
    p = {"distance": f(distance)}
    for k, v in props.items():
        p[k] = v if isinstance(v, str) else (("true" if v else "false") if isinstance(v, bool) else f(v))
    node(name, parent, typ, "2_piece", p)

GATES = [255, 745, 1030]
GAP, GAP_LEN = 700, 20
DITCH, DITCH_LEN = 1300, 12
BRIDGE, BRIDGE_LEN = 1120, 16
FINISH = 1375

piece("StartLine", ".", 40)
nodes.append('''
[node name="Stripe" type="MeshInstance3D" parent="StartLine"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.02, 0)
mesh = SubResource("BoxMesh_line")
surface_material_override/0 = SubResource("StandardMaterial3D_line")

[node name="Sign" type="Label3D" parent="StartLine"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 6, 0)
billboard = 1
modulate = Color(1, 0.95, 0.6, 1)
pixel_size = 0.015
text = "MEADOW RUN"
font_size = 160
outline_size = 32
''')
piece("StartSpot", ".", 8, yaw=180, height=1)

node("Obstacles", ".")
piece("Logs", "Obstacles", 150, kind=2, length=50, count=6)
piece("TheGap", "Obstacles", GAP, kind=1, length=GAP_LEN, canyon_width=240)
piece("RockGarden", "Obstacles", 870, kind=3, length=90, count=46, rock_seed=3)
piece("Bridge", "Obstacles", BRIDGE, kind=4, length=BRIDGE_LEN, canyon_width=240)
piece("Ditch", "Obstacles", DITCH, kind=1, length=DITCH_LEN, canyon_width=240)

node("Checkpoints", ".")
for i, d in enumerate(GATES):
    piece(f"Gate{i+1}", "Checkpoints", d)

# Spare parts and a toolbox just past each checkpoint, off to the side.
# Part types: 0 Block, 1 Wheel, 2 Ramp, 3 Booster, 4 Panel, 5 Big Wheel, 6 Turbo.
node("Supplies", ".")
CRATES = [
    ("PartCrate", "contents = PackedInt32Array(0, 0, 0, 1, 1, 4, 4)", "repairs = 2"),
    ("PartCrate", "contents = PackedInt32Array(0, 0, 2, 3, 5, 5)", "repairs = 2"),
    ("PartCrate", "contents = PackedInt32Array(0, 0, 1, 1, 5, 5, 4)", "repairs = 1"),
]
for i, (d, (_, contents, repairs)) in enumerate(zip(GATES, CRATES)):
    piece(f"Spares{i+1}", "Supplies", d + 8, snap_to_ground=True, side=13)
    node("Crate", f"Supplies/Spares{i+1}", "StaticBody3D", "3_crate", {"contents": contents.split(" = ")[1]})
    piece(f"Toolbox{i+1}", "Supplies", d + 8, snap_to_ground=True, side=16)
    node("Crate", f"Supplies/Toolbox{i+1}", "StaticBody3D", "3_crate", {"repairs": repairs.split(" = ")[1]})

# Loot: kind 0 gold bar, 1 crate, 2 gem, 3 treasure chest, 4 statue (heavy). The first three wait in the garage.
node("Loot", ".", "Node3D", "4_lootmgr")
for name, x, y, zz, k in [("GoldBar1", -3.0, 0.3, 61.0, 0), ("GoldBar2", -3.6, 0.3, 60.0, 0),
                          ("Crate1", 3.5, 0.5, 60.0, 1)]:
    node(name, "Loot", "RigidBody3D", "5_loot",
         {"transform": f"Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {f(x)}, {f(y)}, {f(zz)})", "kind": k})
KIND_NAMES = ["GoldBar", "Crate", "Gem", "Chest", "Statue"]
HEIGHTS = [0.3, 0.5, 0.5, 0.42, 0.8]
ROUTE_LOOT = [
    (120, -6, 0), (230, 7, 1), (300, 34, 2), (450, -5, 0), (485, -40, 2), (600, 6, 1),
    (740, -8, 0), (820, 30, 2), (905, 4, 0), (985, -6, 1), (1060, 9, 0), (1165, -30, 2),
    (1250, 5, 1), (1340, -5, 0), (210, 10, 3), (1085, -10, 4),
]
counts = [3, 2, 1, 0, 0]
for d, lateral, k in ROUTE_LOOT:
    counts[k] += 1
    name = f"{KIND_NAMES[k]}{counts[k]}"
    piece(f"At{name}", "Loot", d, side=lateral, snap_to_ground=True)
    node(name, f"Loot/At{name}", "RigidBody3D", "5_loot",
         {"transform": f"Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, {f(HEIGHTS[k])}, 0)", "kind": k})

piece("Finish", ".", FINISH)
nodes.append('''
[node name="Pad" type="MeshInstance3D" parent="Finish"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.03, 0)
mesh = SubResource("BoxMesh_pad")
surface_material_override/0 = SubResource("StandardMaterial3D_pad")

[node name="PostLeft" type="MeshInstance3D" parent="Finish"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -6.5, 2.5, 6)
mesh = SubResource("BoxMesh_post")
surface_material_override/0 = SubResource("StandardMaterial3D_post")

[node name="PostRight" type="MeshInstance3D" parent="Finish"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 6.5, 2.5, 6)
mesh = SubResource("BoxMesh_post")
surface_material_override/0 = SubResource("StandardMaterial3D_post")

[node name="Bar" type="MeshInstance3D" parent="Finish"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 5, 6)
mesh = SubResource("BoxMesh_bar")
surface_material_override/0 = SubResource("StandardMaterial3D_post")

[node name="Label" type="Label3D" parent="Finish"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 7, 6)
billboard = 1
modulate = Color(1, 0.95, 0.6, 1)
pixel_size = 0.012
text = "FINISH"
font_size = 140
outline_size = 28
''')

out = f"""[gd_scene format=3]

[ext_resource type="Script" path="res://scripts/level.gd" id="1_level"]
[ext_resource type="Script" path="res://scripts/route_piece.gd" id="2_piece"]
[ext_resource type="Script" path="res://scripts/part_crate.gd" id="3_crate"]
[ext_resource type="Script" path="res://scripts/loot_manager.gd" id="4_lootmgr"]
[ext_resource type="Script" path="res://scripts/loot.gd" id="5_loot"]
[ext_resource type="Script" path="res://scripts/route_terrain.gd" id="6_terrain"]
[ext_resource type="Script" path="res://scripts/scatter.gd" id="7_scatter"]

[sub_resource type="Curve3D" id="Curve3D_route"]
bake_interval = 2.0
_data = {{
"points": PackedVector3Array({curve_points}),
"tilts": PackedFloat32Array({tilts})
}}
point_count = {len(pts)}

[sub_resource type="BoxMesh" id="BoxMesh_line"]
size = Vector3(16, 0.04, 1)

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_line"]
albedo_color = Color(0.95, 0.95, 0.95, 1)

[sub_resource type="BoxMesh" id="BoxMesh_pad"]
size = Vector3(12, 0.06, 12)

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_pad"]
albedo_color = Color(1, 0.85, 0.2, 1)
emission_enabled = true
emission = Color(1, 0.75, 0.1, 1)
emission_energy_multiplier = 0.4

[sub_resource type="BoxMesh" id="BoxMesh_post"]
size = Vector3(0.5, 5, 0.5)

[sub_resource type="BoxMesh" id="BoxMesh_bar"]
size = Vector3(13.5, 0.6, 0.5)

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_post"]
albedo_color = Color(0.9, 0.2, 0.25, 1)

[node name="Level1" type="Node3D"]
script = ExtResource("1_level")
level_name = "Meadow Run"
hint = "Too slow for The Gap? Put a Booster on the back and hold Shift. Big wheels roll over rocks."

[node name="Route" type="Path3D" parent="."]
curve = SubResource("Curve3D_route")

[node name="Terrain" type="Node3D" parent="."]
script = ExtResource("6_terrain")

[node name="Scatter" type="Node3D" parent="."]
script = ExtResource("7_scatter")
{"".join(nodes)}"""
open(f"{repo}/scenes/level_1.tscn", "w").write(out)
print("route length", TOTAL, "points", len(pts), "end", (round(x), round(z)))
