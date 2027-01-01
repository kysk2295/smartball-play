#!/usr/bin/env python3
"""Render dock 2 from its exported meshes.
blender -b -P hardware/cad/render_h08_dock2.py -- <export dir> <output dir>"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

EXP, OUT = (Path(a) for a in sys.argv[sys.argv.index("--") + 1:][:2])
OUT.mkdir(parents=True, exist_ok=True)
COL = {"dock2_base": (.9, .9, .885), "dock2_seat": (.9, .9, .885), "dock2_stop": (.9, .9, .885), "tx_ferrite": (.02, .023, .028),
       "tx_winding": (.62, .56, .8), "tx_lead": (.62, .56, .8), "tx_board": (.02, .27, .12), "tx_usb": (.6, .62, .66), "tx_chips": (.01, .01, .012),
       "shell_bottom": (.9, .9, .88), "shell_top": (.9, .9, .88), "rx_coil": (.75, .3, .06)}


def scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.samples = 20
    s.cycles.use_denoising = True
    s.render.resolution_x, s.render.resolution_y = 1200, 860
    s.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("w"); s.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (.55, .68, .84, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = .62
    for loc, e, size in (((150, -160, 220), 7.0e5, 110), ((-180, 80, 160), 2.4e5, 170)):
        l = bpy.data.lights.new("a", "AREA"); l.energy = e; l.size = size
        o = bpy.data.objects.new("a", l); o.location = loc
        o.rotation_euler = (Vector((0, 0, -50)) - o.location).to_track_quat("-Z", "Y").to_euler()
        s.collection.objects.link(o)
    return s


def put(name, dz=0.0, dy=0.0, rot=None, suffix=""):
    f = EXP / "preview_only" / f"{name}{suffix}.stl"
    bpy.ops.wm.stl_import(filepath=str(f))
    o = bpy.context.object
    if rot:
        o.rotation_euler = rot
    o.location = (0, dy, dz)
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*COL[name], 1)
    b.inputs["Roughness"].default_value = .62
    o.data.materials.clear(); o.data.materials.append(m)
    return o


def shot(s, name, eye, at, lens=60, ortho=None):
    c = bpy.data.cameras.new("c"); c.lens = lens; c.clip_end = 5000
    if ortho:
        c.type = "ORTHO"; c.ortho_scale = ortho
    o = bpy.data.objects.new("c", c); o.location = eye
    o.rotation_euler = (Vector(at) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    s.collection.objects.link(o); s.camera = o
    s.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)


TX = ("tx_ferrite", "tx_winding", "tx_lead", "tx_board", "tx_usb", "tx_chips")
s = scene(); [put(n) for n in ("dock2_base", "dock2_seat", "shell_bottom", "shell_top")]
shot(s, "1_ball_on_dock", (190, 270, 60), (0, 0, -6), 58)
s = scene(); [put(n) for n in ("dock2_base", "dock2_stop", *TX)]
shot(s, "3_base_with_coil", (75, 105, 80), (0, 0, -58))
s = scene(); put("dock2_seat", dz=-100, rot=(math.pi, 0, 0))
shot(s, "4_seat_underside", (70, 110, 90), (0, 0, -52))
s = scene(); [put(n) for n in ("dock2_base", "dock2_stop")]; put("dock2_seat", dz=62)
[put(n, dz=8) for n in ("tx_board", "tx_usb", "tx_chips")]; [put(n, dz=30) for n in ("tx_ferrite", "tx_winding", "tx_lead")]
shot(s, "5_exploded", (150, 230, 75), (0, 0, -24), 58)
s = scene(); [put(n, suffix="_cut") for n in ("dock2_base", "dock2_seat", "dock2_stop", *TX, "shell_bottom", "rx_coil")]
shot(s, "6_section", (300, 0, -46), (0, 0, -46), ortho=88)
