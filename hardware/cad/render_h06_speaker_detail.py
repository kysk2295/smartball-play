#!/usr/bin/env python3
"""Speaker-module detail renders for H0.6 (Workbench).

blender -b -P render_h06_speaker_detail.py -- <export_dir> <preview_dir> [azimuth_deg]
H0.6_speaker_cutaway.png: ball cut through the speaker axis (vertical plane), seen face-on.
H0.6_speaker_exploded.png: amp, speaker, cup pulled apart along the speaker axis.
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
EXPORT, OUT = Path(argv[0]), Path(argv[1])
PSI = math.radians(float(argv[2]) if len(argv) > 2 else 225.0)
OUT.mkdir(parents=True, exist_ok=True)
U = Vector((math.cos(PSI), math.sin(PSI), 0))          # speaker axis (outward)
N = Vector((-math.sin(PSI), math.cos(PSI), 0))         # normal of the cut plane


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "BLENDER_WORKBENCH"
    sh = s.display.shading
    sh.light, sh.color_type = "STUDIO", "OBJECT"
    sh.show_cavity = sh.show_object_outline = True
    s.render.resolution_x, s.render.resolution_y = 1300, 950
    s.world = bpy.data.worlds.new("w")
    s.world.color = (0.97, 0.97, 0.98)
    s.view_settings.view_transform = "Standard"
    return s


def imp(name, color, offset=Vector()):
    path = EXPORT / f"{name}.stl"
    if not path.exists():
        return None
    bpy.ops.wm.stl_import(filepath=str(path))
    o = bpy.context.object
    o.color = (*color, 1)
    o.location = offset
    return o


def cut(o):
    bpy.ops.mesh.primitive_cube_add(size=400)
    c = bpy.context.object
    c.location = N*200
    c.rotation_euler = N.to_track_quat("Z", "Y").to_euler()
    m = o.modifiers.new("cut", "BOOLEAN")
    m.operation, m.solver, m.object = "DIFFERENCE", "EXACT", c
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier="cut")
    bpy.data.objects.remove(c)


def camera(s, loc, target, ortho=None, lens=60):
    cd = bpy.data.cameras.new("c")
    if ortho:
        cd.type, cd.ortho_scale = "ORTHO", ortho
    cd.lens = lens
    cam = bpy.data.objects.new("c", cd)
    s.collection.objects.link(cam)
    cam.location = Vector(loc)
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    s.camera = cam


SHELL, PETG, CORE = (0.93, 0.93, 0.90), (0.47, 0.55, 0.72), (0.70, 0.76, 0.86)
s = reset()
for n, col in [("shell_top", SHELL), ("shell_bottom", SHELL), ("base", CORE), ("lid", CORE), ("shelf", CORE),
               ("speaker_cup", PETG), ("speaker_dummy", (0.12, 0.12, 0.14)), ("amp_dummy", (0.10, 0.30, 0.70)),
               ("battery_dummy", (0.95, 0.58, 0.22)), ("board_envelope", (0.10, 0.55, 0.40))]:
    o = imp(n, col)
    if o:
        cut(o)
mid = U*30
camera(s, mid + N*300, mid, ortho=70)
s.render.filepath = str(OUT / "H0.6_speaker_cutaway")
bpy.ops.render.render(write_still=True)

s = reset()
for n, col, k in [("amp_dummy", (0.10, 0.30, 0.70), -14), ("speaker_dummy", (0.12, 0.12, 0.14), -6),
                  ("speaker_cup", PETG, 6)]:
    imp(n, col, U*k)
tgt = U*38
camera(s, tgt + (-N*0.9 + U*0.5 + Vector((0, 0, 0.6))).normalized()*120, tgt)
s.render.filepath = str(OUT / "H0.6_speaker_exploded")
bpy.ops.render.render(write_still=True)
print("DONE")
