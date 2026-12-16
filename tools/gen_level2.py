#!/usr/bin/env python3
"""Writes scenes/level_2.tscn (Dusty Canyon). Usage: gen_level2.py <repo>

The route is made like a turtle drawing: straights and arcs, a point every
10 m, with the road's height a function of the distance. Pieces are placed by
distance along it (RoutePiece), so they follow the curve."""
import math, sys
repo = sys.argv[1]

START = (0.0, 0.0, 60.0)
# (length, turn in degrees: + is right)
SEGMENTS = [
    (220, 0), (80, 50), (120, 0), (140, -70), (100, 0), (60, 30), (100, 0),
    (120, 0), (80, -45), (100, 0), (60, 40), (120, 0), (140, 0), (80, -20),
]
STEP = 10.0

def smooth(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)

PLATEAU = 12.0
def road_height(s):
    # Up onto the plateau over 380..480, along the cliff, back down by 790.
    return PLATEAU * (smooth(380, 480, s) - smooth(700, 790, s))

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

GATES = [300, 810, 1190]
FINISH = 1500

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
text = "DUSTY CANYON"
font_size = 160
outline_size = 32
''')
piece("StartSpot", ".", 8, yaw=180, height=1)

node("Obstacles", ".")
# Kinds: 1 GAP, 3 ROCKS, 4 BRIDGE, 5 SAND, 6 BUMPS, 7 LEDGE, 8 MESA.
piece("Washboard", "Obstacles", 60, kind=6, length=80, count=12)
piece("SoftSand", "Obstacles", 160, kind=5, length=55)
piece("CliffRoad", "Obstacles", 490, kind=7, length=110, ledge_side=1, canyon_width=55)
piece("MesaGap", "Obstacles", 615, kind=1, length=18, canyon_width=240)
piece("Boulders", "Obstacles", 850, kind=3, length=85, count=30, rock_seed=8)
piece("DeepSand", "Obstacles", 1030, kind=5, length=60)
piece("Bridge", "Obstacles", 1100, kind=4, length=18, canyon_width=240)
piece("Washboard2", "Obstacles", 1220, kind=6, length=60, count=9)
piece("TwinGap1", "Obstacles", 1330, kind=1, length=14, canyon_width=240)
piece("TwinGap2", "Obstacles", 1400, kind=1, length=10, canyon_width=240)


node("Checkpoints", ".")
for i, d in enumerate(GATES):
    piece(f"Gate{i+1}", "Checkpoints", d)

# Spare parts and a toolbox just past each checkpoint, off to the side.
# Part types: 0 Block, 1 Wheel, 2 Ramp, 3 Booster, 4 Panel, 5 Big Wheel, 6 Turbo.
node("Supplies", ".")
CRATES = [
    ("PartCrate", "contents = PackedInt32Array(0, 0, 1, 1, 3, 4, 4)", "repairs = 2"),
    ("PartCrate", "contents = PackedInt32Array(0, 0, 3, 5, 5, 9)", "repairs = 2"),
    ("PartCrate", "contents = PackedInt32Array(0, 0, 1, 1, 6, 4, 9)", "repairs = 2"),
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
# (distance, lateral, kind, height above the ground): mesa tops are up high.
ROUTE_LOOT = [
    (110, -6, 0, 0), (190, 6, 1, 0), (260, -22, 2, 0), (430, 5, 0, 0),
    (540, -7, 1, 0), (580, -20, 2, 0), (690, 6, 0, 0), (760, -8, 3, 0), (880, 5, 0, 0),
    (960, -24, 2, 0), (1060, 7, 1, 0), (1150, -6, 0, 0), 
    (1370, 6, 0, 0), (1460, -6, 1, 0),
]
counts = [3, 2, 1, 0, 0]
for d, lateral, k, up in ROUTE_LOOT:
    counts[k] += 1
    name = f"{KIND_NAMES[k]}{counts[k]}"
    piece(f"At{name}", "Loot", d, side=lateral, snap_to_ground=True, height=up)
    node(name, f"Loot/At{name}", "RigidBody3D", "5_loot",
         {"transform": f"Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, {f(HEIGHTS[k])}, 0)", "kind": k})

# Rock towers beside the road, with loot on top near the road-side edge: lasso
# it down. They're under Loot so the loot on them is the level's loot too; the
# loot's place is in the mesa's own space (+X is right of the road).
MESAS = [(335, 21, 4.0, 4.0, [4]), (1245, -22, 4.0, 4.5, [3, 2])]
for i, (d, lateral, h, r, kinds) in enumerate(MESAS):
    mesa = f"Mesa{i+1}"
    piece(mesa, "Loot", d, kind=8, side=lateral, snap_to_ground=True, mesa_height=h, mesa_radius=r)
    toward_road = -1 if lateral > 0 else 1
    for j, k in enumerate(kinds):
        counts[k] += 1
        name = f"{KIND_NAMES[k]}{counts[k]}"
        mx = toward_road * (r - 1.4)
        mz = (j - (len(kinds) - 1) * 0.5) * 1.6
        node(name, f"Loot/{mesa}", "RigidBody3D", "5_loot",
             {"transform": f"Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {f(mx)}, {f(h + HEIGHTS[k])}, {f(mz)})", "kind": k})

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

[node name="Level2" type="Node3D"]
script = ExtResource("1_level")
level_name = "Dusty Canyon"
hint = "Stuck in soft sand? Boost through it. Loot up on a mesa: lasso it down, then drag it with a friend or winch it in."
sky_top = Color(0.33, 0.53, 0.86, 1)
sky_horizon = Color(0.95, 0.84, 0.68, 1)
fog_color = Color(0.93, 0.82, 0.66, 1)
fog_density = 0.002
sun_color = Color(1, 0.89, 0.74, 1)
sun_energy = 1.3
glow_intensity = 0.3
sky_ground = Color(0.72, 0.52, 0.38, 1)

[node name="Route" type="Path3D" parent="."]
curve = SubResource("Curve3D_route")

[node name="Terrain" type="Node3D" parent="."]
script = ExtResource("6_terrain")
hill_height = 14.0
valley_slope = 0.16
noise_seed = 21
terrace_step = 3.0
grass = Color(0.88, 0.74, 0.52, 1)
grass_dry = Color(0.82, 0.62, 0.42, 1)
dirt = Color(0.62, 0.48, 0.37, 1)
rock = Color(0.72, 0.45, 0.33, 1)

[node name="Scatter" type="Node3D" parent="."]
script = ExtResource("7_scatter")
style = 1
trees = 320
bushes = 650
flowers = 4500
seed_ = 23
{"".join(nodes)}"""
open(f"{repo}/scenes/level_2.tscn", "w").write(out)
print("route length", TOTAL, "points", len(pts), "end", (round(x), round(z)))
