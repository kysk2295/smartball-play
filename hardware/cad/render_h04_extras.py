#!/usr/bin/env python3
"""Extra H0.4 renders: open core (side LED pods, motor post) and a glow concept
(red LEDs inside a translucent TPU ball). The glow image is an illustration of
the intent, not a light simulation of real TPU.

blender -b -P render_h04_extras.py -- [export_dir] [preview_dir]
"""
import math
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from render_h02_case import material, light, camera, floor, scene_setup  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
EXPORT = Path(argv[0]) if argv else ROOT / "exports" / "H0.4"
OUT = Path(argv[1]) if len(argv) > 1 else ROOT / "previews" / "H0.4"
OUT.mkdir(parents=True, exist_ok=True)
LEDS = ["led_top_dummy", "led_bottom_dummy", "led_side_pos_dummy", "led_side_neg_dummy"]


def imp(name, mat, loc=(0, 0, 0), rot=(0, 0, 0)):
    bpy.ops.wm.stl_import(filepath=str(EXPORT / f"{name}.stl"))
    obj = bpy.context.object
    obj.name = name
    obj.data.materials.append(mat)
    obj.rotation_euler = rot
    obj.location = loc
    return obj


def render(scene, name):
    scene.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)


# 1. Open core: lid lifted, side LED pods and the motor press post visible.
scene = scene_setup()
col = {"base": (0.35, 0.48, 0.63), "shelf": (0.48, 0.61, 0.71), "board_envelope": (0.06, 0.48, 0.31),
       "battery_dummy": (0.98, 0.43, 0.09), "jst_dummy": (0.92, 0.92, 0.88),
       "motor_dummy": (0.50, 0.50, 0.53), "driver_dummy": (0.10, 0.36, 0.22),
       "counterweight_dummy": (0.85, 0.62, 0.20)}
for n, c in col.items():
    imp(n, material(n, c, 0.45))
for n in LEDS[1:]:
    imp(n, material(n, (0.97, 0.97, 0.97), 0.3))
imp("lid", material("lid", (0.16, 0.28, 0.42), 0.45), (0, 0, 38), (0, 0, 0))
imp("led_top_dummy", material("lt", (0.97, 0.97, 0.97), 0.3), (0, 0, 38))
floor(-15.0)
light("Key", (70, -120, 170), 380000, 110, (0, 0, 10))
light("Fill", (-120, -40, 100), 200000, 100, (0, 0, 10))
light("Rim", (20, 130, 150), 220000, 85, (0, 0, 10))
camera(scene, (90, -120, 120), (4, 0, 14), 105)
render(scene, "H0.4_core_open")

# 2. Glow concept: translucent skin + liner, four red emissive LEDs, dim room.
scene = scene_setup()
scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.08
scene.cycles.samples = 96


def translucent(name, color, transmission, rough):
    mat = material(name, color, rough)
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Transmission Weight"].default_value = transmission
    bsdf.inputs["Subsurface Weight"].default_value = 0.6
    bsdf.inputs["Subsurface Radius"].default_value = (4.0, 4.0, 4.0)
    return mat


def emissive(name, color, strength):
    mat = material(name, color, 0.4)
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Emission Color"].default_value = (*color, 1)
    bsdf.inputs["Emission Strength"].default_value = strength
    return mat


down = (0, math.radians(90), 0)
skin = translucent("skin", (0.95, 0.96, 0.98), 0.55, 0.45)
liner = translucent("liner", (0.98, 0.98, 0.98), 0.75, 0.6)
for n in ("skin_top", "skin_bottom"):
    imp(n, skin, rot=down)
for n in ("liner_top", "liner_bottom"):
    imp(n, liner, rot=down)
for n in ("base", "lid", "shelf"):
    imp(n, material(n, (0.85, 0.88, 0.92), 0.5), rot=down)
red = emissive("led", (1.0, 0.08, 0.04), 2500)
for n in LEDS:
    imp(n, red, rot=down)
for n in LEDS:
    o = bpy.data.objects[n]
    bpy.ops.object.light_add(type="POINT", location=o.matrix_world @ o.data.vertices[0].co)
    pl = bpy.context.object
    pl.data.color, pl.data.energy, pl.data.shadow_soft_size = (1.0, 0.1, 0.05), 900, 6
floor(-50.2)
light("Room", (120, -160, 160), 40000, 140)
camera(scene, (150, -170, 60), (0, 0, 0), 128)
render(scene, "H0.4_glow_concept")
print("Rendered", OUT)
