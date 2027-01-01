#!/usr/bin/env python3
"""Core layout renders for H0.6 (Workbench).

blender -b -P render_h06_core_layout.py -- <export_dir> <preview_dir>
H0.6_core_upper.png: upper tier (XIAO, motor, haptic module under the lid) with the lid lifted.
H0.6_core_battery_tier.png: battery tier from above with the shelf removed (battery, LED switch, capacitor, JST).
"""
import sys
from pathlib import Path

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
EXPORT, OUT = Path(argv[0]), Path(argv[1])
OUT.mkdir(parents=True, exist_ok=True)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "BLENDER_WORKBENCH"
    sh = s.display.shading
    sh.light, sh.color_type = "STUDIO", "OBJECT"
    sh.show_cavity = sh.show_object_outline = True
    s.render.resolution_x, s.render.resolution_y = 1200, 900
    s.world = bpy.data.worlds.new("w")
    s.world.color = (0.97, 0.97, 0.98)
    s.view_settings.view_transform = "Standard"
    return s


def imp(name, color, offset=(0, 0, 0)):
    p = EXPORT / f"{name}.stl"
    if not p.exists():
        return None
    bpy.ops.wm.stl_import(filepath=str(p))
    o = bpy.context.object
    o.color = (*color, 1)
    o.location = Vector(offset)
    return o


def cam(s, loc, tgt, lens=55):
    cd = bpy.data.cameras.new("c")
    cd.lens = lens
    c = bpy.data.objects.new("c", cd)
    s.collection.objects.link(c)
    c.location = Vector(loc)
    c.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    s.camera = c


CORE = (0.72, 0.78, 0.88)
s = reset()
for n, c, off in [("base", CORE, (0, 0, 0)), ("shelf", (0.62, 0.70, 0.84), (0, 0, 0)),
                  ("board_envelope", (0.10, 0.55, 0.40), (0, 0, 0)), ("motor_dummy", (0.35, 0.35, 0.38), (0, 0, 0)),
                  ("lid", (0.47, 0.55, 0.72), (0, 0, 26)), ("haptic_dummy", (0.12, 0.30, 0.70), (0, 0, 26))]:
    imp(n, c, off)
cam(s, (-70, -95, 95), (0, 0, 14))
s.render.filepath = str(OUT / "H0.6_core_upper")
bpy.ops.render.render(write_still=True)

s = reset()
for n, c in [("base", CORE), ("battery_dummy", (0.95, 0.58, 0.22)), ("led_switch_dummy", (0.20, 0.50, 0.30)),
             ("bulk_cap_dummy", (0.15, 0.15, 0.18)), ("jst_dummy", (0.95, 0.95, 0.90))]:
    imp(n, c)
cam(s, (-35, -60, 110), (0, 0, -4))
s.render.filepath = str(OUT / "H0.6_core_battery_tier")
bpy.ops.render.render(write_still=True)
print("DONE")

# Lid underside: haptic module glued between the board press ribs.
s = reset()
piv = bpy.data.objects.new("p", None)
s.collection.objects.link(piv)
for n, c in [("lid", (0.47, 0.55, 0.72)), ("haptic_dummy", (0.12, 0.30, 0.70))]:
    o = imp(n, c)
    o.parent = piv
piv.rotation_euler = (3.14159, 0, 0)
cam(s, (-45, -70, 80), (0, 0, -12))
s.render.filepath = str(OUT / "H0.6_lid_underside")
bpy.ops.render.render(write_still=True)
print("DONE2")
