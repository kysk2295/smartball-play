#!/usr/bin/env python3
"""Coil-holder detail renders for H0.6 (Workbench, fast, flat colours).

blender -b -P render_h06_coil_detail.py -- <export_dir> <preview_dir>
Writes H0.6_coil_cutaway.png (ball + dock cut through the coil axis at 45 deg so two
magnets show) and H0.6_coil_exploded.png (holder stack pulled apart along the coil axis).
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
EXPORT, OUT = Path(argv[0]), Path(argv[1])
OUT.mkdir(parents=True, exist_ok=True)

COL = {"shell": (0.93, 0.93, 0.90), "coil_holder": (0.45, 0.58, 0.78), "coil_cap": (0.30, 0.42, 0.66),
       "rx_coil_dummy": (0.80, 0.45, 0.18), "rx_board_dummy": (0.15, 0.50, 0.28),
       "magnet": (0.55, 0.57, 0.62), "dock_body": (0.82, 0.82, 0.80), "tx_coil_dummy": (0.80, 0.45, 0.18),
       "tx_board_dummy": (0.15, 0.50, 0.28), "core": (0.70, 0.76, 0.86), "counterweight_dummy": (0.85, 0.66, 0.20),
       "battery_dummy": (0.95, 0.58, 0.22), "board_envelope": (0.10, 0.55, 0.40), "speaker_dummy": (0.22, 0.22, 0.24),
       "amp_dummy": (0.12, 0.28, 0.58)}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "BLENDER_WORKBENCH"
    s.display.shading.light = "STUDIO"
    s.display.shading.color_type = "OBJECT"
    s.display.shading.show_cavity = True
    s.display.shading.show_object_outline = True
    s.display.shading.show_shadows = True
    s.render.resolution_x, s.render.resolution_y = 1400, 1000
    s.render.film_transparent = False
    s.world = bpy.data.worlds.new("w")
    s.world.color = (0.97, 0.97, 0.98)
    s.view_settings.view_transform = "Standard"
    return s


def imp(name, color, offset=(0, 0, 0)):
    path = EXPORT / f"{name}.stl"
    if not path.exists():
        return None
    bpy.ops.wm.stl_import(filepath=str(path))
    o = bpy.context.object
    o.name = name
    o.color = (*color, 1)
    o.location = Vector(offset)
    return o


def cut(o, normal):
    """Keep the half on the -normal side (boolean with a big cube)."""
    bpy.ops.mesh.primitive_cube_add(size=400)
    c = bpy.context.object
    n = Vector(normal).normalized()
    c.location = n*200
    c.rotation_euler = n.to_track_quat("Z", "Y").to_euler()
    m = o.modifiers.new("cut", "BOOLEAN")
    m.operation, m.solver, m.object = "DIFFERENCE", "EXACT", c
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier="cut")
    bpy.data.objects.remove(c)


def camera(s, loc, target, lens=50, ortho=None):
    cd = bpy.data.cameras.new("c")
    if ortho:
        cd.type, cd.ortho_scale = "ORTHO", ortho
    cd.lens = lens
    cam = bpy.data.objects.new("c", cd)
    s.collection.objects.link(cam)
    cam.location = Vector(loc)
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    s.camera = cam


def render(s, name):
    s.render.filepath = str(OUT / name)
    bpy.ops.render.render(write_still=True)
    print("Saved", OUT / f"{name}.png")


# 1) Cutaway through the coil axis, in the plane holding magnets 1 and 3 (45 / 225 deg).
s = reset()
normal = (0, -math.sqrt(0.5), math.sqrt(0.5))           # plane spanned by +X and (0, .707, .707)
objs = []
for n in ("shell_top", "shell_bottom"):
    objs.append(imp(n, COL["shell"]))
for n in ("base", "lid", "shelf"):
    objs.append(imp(n, COL["core"]))
for n in ("coil_holder", "coil_cap", "rx_coil_dummy", "rx_board_dummy", "dock_body", "tx_coil_dummy",
          "tx_board_dummy", "counterweight_dummy", "battery_dummy", "board_envelope", "speaker_dummy", "amp_dummy"):
    objs.append(imp(n, COL.get(n, COL["core"])))
for i in range(1, 5):
    objs.append(imp(f"ball_magnet_{i}", COL["magnet"]))
    objs.append(imp(f"dock_magnet_{i}", COL["magnet"]))
for o in objs:
    if o is not None:
        cut(o, normal)
# Look straight at the cut face; coil (+X) points down like on the dock.
pivot = bpy.data.objects.new("pivot", None)
s.collection.objects.link(pivot)
for o in objs:
    if o is not None:
        o.parent = pivot
pivot.rotation_euler = (math.radians(45), 0, 0)        # bring the cut plane to XZ
bpy.context.view_layer.update()
pivot.rotation_euler = (math.radians(45), math.radians(90), 0)
camera(s, (0, -400, -8), (0, 0, -8), ortho=185)
render(s, "H0.6_coil_cutaway")

# 2) Exploded holder stack along the coil axis (+X shown upward).
s = reset()
gap = {"coil_holder": 0, "rx_coil_dummy": -14, "coil_cap": -26, "rx_board_dummy": -36}
items = [(n, COL[n], (d, 0, 0)) for n, d in gap.items()]
items += [(f"ball_magnet_{i}", COL["magnet"], (8, 0, 0)) for i in range(1, 5)]
objs = [imp(n, c, off) for n, c, off in items]
pivot = bpy.data.objects.new("pivot", None)
s.collection.objects.link(pivot)
for o in objs:
    if o is not None:
        o.parent = pivot
pivot.rotation_euler = (0, math.radians(-90), 0)       # +X up
camera(s, (-90, -130, 75), (0, 0, 28), lens=60)
render(s, "H0.6_coil_exploded")
