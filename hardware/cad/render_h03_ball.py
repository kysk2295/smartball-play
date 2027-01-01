#!/usr/bin/env python3
"""Render exported H0.3 solids with Blender (mm, ball-centre coordinates).

blender -b -P render_h03_ball.py -- [export_dir] [preview_dir]
"""
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from render_h02_case import (COLORS, material, light, camera, floor,  # noqa: E402
                             scene_setup)

ROOT = Path(__file__).resolve().parents[1]
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
EXPORT = Path(argv[0]) if argv else ROOT / "exports" / "H0.3"
OUT = Path(argv[1]) if len(argv) > 1 else ROOT / "previews" / "H0.3"
OUT.mkdir(parents=True, exist_ok=True)
COLORS.update({
    "driver_dummy": ((0.10, 0.36, 0.22), 0.5),
    "liner_bottom": ((0.97, 0.80, 0.42), 0.95), "liner_top": ((0.97, 0.80, 0.42), 0.95),
    "skin_bottom": ((0.13, 0.30, 0.52), 0.6), "skin_top": ((0.13, 0.30, 0.52), 0.6),
    "led_top_dummy": ((0.97, 0.97, 0.97), 0.3), "led_bottom_dummy": ((0.97, 0.97, 0.97), 0.3),
})
for _n in ("liner_bottom", "liner_top", "skin_bottom", "skin_top"):
    COLORS[_n + "_cut"] = COLORS[_n]
CASE = ["base", "shelf", "lid", "connector_holder", "board_envelope", "battery_dummy",
        "jst_dummy", "motor_dummy", "connector_dummy", "counterweight_dummy", "driver_dummy",
        "led_top_dummy", "led_bottom_dummy"]
BALL = ["liner_bottom", "liner_top", "skin_bottom", "skin_top"]


def render(scene, name):
    scene.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)


def load(name, offset=(0, 0, 0), rot=None):
    src = EXPORT / "preview_only" if name.endswith("_cut") else EXPORT
    bpy.ops.wm.stl_import(filepath=str(src / f"{name}.stl"))
    obj = bpy.context.object
    obj.name = name
    color, rough = COLORS[name]
    obj.data.materials.append(material(name, color, rough))
    if rot:
        obj.rotation_euler = rot
    obj.location = offset
    return obj


def lights():
    light("Key", (90, -150, 170), 420000, 120)
    light("Fill", (-140, -60, 60), 220000, 120)
    light("Rim", (40, 120, 170), 220000, 90)


# 1. Whole-ball cutaway: liner and skin cut at y = 0, closed case inside.
scene = scene_setup()
for n in CASE:
    load(n)
for n in BALL:
    load(n + "_cut")
floor(-50.2)
light("Key", (-60, 170, 140), 420000, 120)
light("Fill", (140, 90, 40), 200000, 120)
light("Rim", (40, -80, 170), 160000, 90)
camera(scene, (-30, 170, 80), (0, 0, 0), 122)
render(scene, "H0.3_ball_cutaway")

# 2. Exploded ball along Z.
scene = scene_setup()
offsets = {"skin_bottom": -70, "liner_bottom": -35, "liner_top": 35, "skin_top": 70}
for n in CASE:
    load(n)
for n in BALL:
    load(n, (0, 0, offsets[n]))
floor(-121)
lights()
camera(scene, (150, -170, 90), (0, 0, 0), 250)
render(scene, "H0.3_ball_exploded")

# 3. Open core: case without lid, lid flipped alongside to show ribs and window.
scene = scene_setup()
for n in CASE:
    if n not in ("lid", "connector_holder", "connector_dummy", "led_top_dummy"):
        load(n)
load("lid", (0, 52, 22.8), (3.14159265, 0, 0))
floor(-11.6)
light("Key", (60, -110, 180), 380000, 110, (0, 20, 0))
light("Fill", (-110, -30, 110), 200000, 100, (0, 20, 0))
light("Rim", (20, 140, 160), 220000, 85, (0, 20, 0))
camera(scene, (80, -100, 160), (0, 22, 0), 125)
render(scene, "H0.3_core_open")
print("Rendered", OUT)
