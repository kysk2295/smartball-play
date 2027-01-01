#!/usr/bin/env python3
"""Render every H0.6 print STL as its own tile (for the review PDF print page).

blender -b -P render_h06_print_parts.py -- <print_stl_dir> <out_dir>
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = Path(argv[0]), Path(argv[1])
OUT.mkdir(parents=True, exist_ok=True)
PETG = (0.92, 0.92, 0.90)   # opaque white PETG
TPU = (0.70, 0.83, 0.93)    # milky translucent TPU, tinted so the two read apart
PARTS = [("rigid_PETG/" + n, PETG, False) for n in
         ("base", "shelf", "lid", "coil_holder", "coil_cap", "speaker_cup", "dock_body", "dock_bottom")]
PARTS += [("TPU_opal_shell/shell_top", TPU, True), ("TPU_opal_shell/shell_bottom", TPU, True)]


def render(rel, color, open_up):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "BLENDER_WORKBENCH"
    s.display.shading.light = "STUDIO"
    s.display.shading.color_type = "MATERIAL"
    s.display.shading.show_cavity = True
    s.display.shading.cavity_type = "BOTH"
    s.display.shading.show_shadows = True
    s.render.resolution_x, s.render.resolution_y = 900, 640
    s.render.film_transparent = False
    s.world = bpy.data.worlds.new("w")
    s.world.color = (1, 1, 1)
    s.view_settings.view_transform = "Standard"
    s.view_settings.exposure = 1.1
    bpy.ops.wm.stl_import(filepath=str(SRC / f"{rel}.stl"))
    ob = bpy.context.selected_objects[0]
    mat = bpy.data.materials.new("m")
    mat.diffuse_color = (*color, 1)
    ob.data.materials.append(mat)
    bpy.ops.object.origin_set(type="ORIGIN_GEOMETRY", center="BOUNDS")
    ob.location = (0, 0, 0)
    if open_up:
        # look into the hemisphere's open (cut) face so the lattice shows
        zs = [v.co.z for v in ob.data.vertices]
        if abs(max(zs)) < abs(min(zs)):
            ob.rotation_euler = (math.pi, 0, 0)
    dims = ob.dimensions
    r = max(dims) * 0.5
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    s.collection.objects.link(cam)
    s.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = max(dims) * 1.55
    d = Vector((1.0, -1.25, 1.05)).normalized() * (r * 6 + 50)
    cam.location = d
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    s.render.filepath = str(OUT / (Path(rel).name + ".png"))
    bpy.ops.render.render(write_still=True)


for rel, color, open_up in PARTS:
    render(rel, color, open_up)
print("done", OUT)
