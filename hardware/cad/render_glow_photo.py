#!/usr/bin/env python3
"""Photo-style render of the ball in its dock on a workbench, LEDs on or off.

blender -b -P render_glow_photo.py -- <config> <state> <out.png>
config: G24 (24 LEDs, white opal skin, clear sparse liner) | A4 (current 4 LEDs, light-blue
        frosted skin, normal lattice)
state:  off (room lit) | red | blue (room dimmed, LEDs on)
Illustration, not a measurement: the lattice and opal shell are scattering volumes
with assumed densities; layer lines are a bump texture.
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
import os
EXPORT = ROOT / "exports" / os.environ.get("SB_EXPORT", "H0.5")
argv = sys.argv[sys.argv.index("--") + 1:]
CONFIG, STATE, OUT = argv[0], argv[1], argv[2]
LED = {"off": None, "red": (1.0, 0.09, 0.05), "blue": (0.10, 0.35, 1.0)}[STATE]
ROOM = 1.0 if LED is None else 0.14

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.scale_length = 0.001
scene.render.engine = "CYCLES"
scene.cycles.samples = 192
scene.cycles.use_denoising = True
scene.cycles.volume_bounces = 6
scene.cycles.max_bounces = 12
scene.render.resolution_x, scene.render.resolution_y = 1100, 1100
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Base Contrast"
w = bpy.data.worlds.new("w")
scene.world = w
w.use_nodes = True
w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.75, 0.76, 0.78, 1)
w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.35*ROOM


def node_mat(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    return m, m.node_tree, m.node_tree.nodes["Principled BSDF"]


def layer_bump(nt, bsdf, period_mm=0.25, strength=0.25, axis="Z"):
    """FDM layer lines: fine bands along the print axis (object Z = equator normal)."""
    tc = nt.nodes.new("ShaderNodeTexCoord")
    wave = nt.nodes.new("ShaderNodeTexWave")
    wave.bands_direction = axis
    wave.inputs["Scale"].default_value = 1.0/period_mm
    wave.inputs["Distortion"].default_value = 0.6
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = strength
    bump.inputs["Distance"].default_value = 0.05
    nt.links.new(tc.outputs["Object"], wave.inputs["Vector"])
    nt.links.new(wave.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])


def shell_material(name, tint, transmission, scatter_density):
    m, nt, b = node_mat(name)
    b.inputs["Base Color"].default_value = (*tint, 1)
    b.inputs["Roughness"].default_value = 0.42
    b.inputs["Transmission Weight"].default_value = transmission
    b.inputs["IOR"].default_value = 1.5
    layer_bump(nt, b)
    vol = nt.nodes.new("ShaderNodeVolumeScatter")
    vol.inputs["Density"].default_value = scatter_density
    vol.inputs["Color"].default_value = (1.0, 1.0, 1.0, 1) if scatter_density > 0.3 else (*tint, 1)
    vol.inputs["Anisotropy"].default_value = 0.25
    nt.links.new(vol.outputs[0], nt.nodes["Material Output"].inputs["Volume"])
    return m


def volume_only(name, density, color=(0.98, 0.98, 1.0)):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.remove(nt.nodes["Principled BSDF"])
    v = nt.nodes.new("ShaderNodeVolumeScatter")
    v.inputs["Density"].default_value = density
    v.inputs["Color"].default_value = (*color, 1)
    nt.links.new(v.outputs[0], nt.nodes["Material Output"].inputs["Volume"])
    return m


def simple(name, color, rough, bump=False):
    m, nt, b = node_mat(name)
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    if bump:
        layer_bump(nt, b, 0.2, 0.15, "X")
    return m


pivot = bpy.data.objects.new("pivot", None)
scene.collection.objects.link(pivot)
pivot.rotation_euler = (0, math.radians(90), 0)           # coil side (+X) down into the dock


def imp(name, mat):
    bpy.ops.wm.stl_import(filepath=str(EXPORT / f"{name}.stl"))
    o = bpy.context.object
    o.data.materials.append(mat)
    bpy.ops.object.shade_smooth()
    o.parent = pivot
    return o


if CONFIG in ("G24", "H6"):
    skin = shell_material("opal", (0.97, 0.97, 0.96), 0.85, 0.6)
    liner = volume_only("clear_lattice", 0.004)
else:
    skin = shell_material("frost_blue", (0.62, 0.74, 0.88), 0.9, 0.12)
    liner = volume_only("lattice", 0.05)
for n in ("skin_top", "skin_bottom"):
    imp(n, skin)
for n in ("liner_top", "liner_bottom"):
    imp(n, liner)
core = simple("petg_white", (0.88, 0.89, 0.90), 0.6)
for n in ("base", "lid", "shelf", "coil_holder"):
    imp(n, core)
dock = simple("dock_pla", (0.90, 0.90, 0.89), 0.5, bump=True)
for n in ("dock_body", "dock_bottom"):
    imp(n, dock)

# LEDs in ball coordinates (same layout as glow_study.py).
rep = json.loads((EXPORT / "validation.json").read_text())
L, W, H = rep["fit"].get("closed_case_mm", [46, 46, 23.8])


def centre(name):
    bpy.ops.wm.stl_import(filepath=str(EXPORT / f"{name}.stl"))
    o = bpy.context.object
    c = sum((v.co for v in o.data.vertices), Vector())/len(o.data.vertices)
    bpy.data.objects.remove(o)
    return c


leds = []
if CONFIG == "H6":
    ro, hc = rep["fit"]["core_cylinder_mm"]["diameter"]/2, rep["fit"]["core_cylinder_mm"]["height"]
    for k in range(12):
        a = 2*math.pi*(k + 0.5)/12
        d = Vector((math.cos(a), math.sin(a), 0))
        leds.append((d*(ro + 0.8) + Vector((0, 0, -4.5)), d))
    for sz in (1, -1):
        for x in (-10, 0, 10):
            for y in (-7.5, 7.5):
                leds.append((Vector((x, y, sz*(hc/2 + 1.0))), Vector((0, 0, sz))))
elif CONFIG == "A4":
    for n, d in (("led_top_dummy", (0, 0, 1)), ("led_bottom_dummy", (0, 0, -1)),
                 ("led_side_pos_dummy", (0, 1, 0)), ("led_side_neg_dummy", (0, -1, 0))):
        d = Vector(d)
        leds.append((centre(n) + d*1.5, d))
else:
    per = 2*(L + W)
    for k in range(12):
        t = (k + 0.5)*per/12
        if t < L:
            pos, d = Vector((-L/2 + t, W/2, 0)), Vector((0, 1, 0))
        elif t < L + W:
            pos, d = Vector((L/2, W/2 - (t - L), 0)), Vector((1, 0, 0))
        elif t < 2*L + W:
            pos, d = Vector((L/2 - (t - L - W), -W/2, 0)), Vector((0, -1, 0))
        else:
            pos, d = Vector((-L/2, -W/2 + (t - 2*L - W), 0)), Vector((-1, 0, 0))
        leds.append((pos + d*1.0, d))
    for sz in (1, -1):
        for x in (-L/3, 0, L/3):
            for y in (-W/4, W/4):
                leds.append((Vector((x, y, sz*(H/2 + 2.5))), Vector((0, 0, sz))))
if LED is not None:
    for i, (pos, d) in enumerate(leds):
        data = bpy.data.lights.new(f"led{i}", "SPOT")
        data.spot_size, data.spot_blend = math.radians(180), 1.0     # near-Lambertian LED
        data.energy = 320000/len(leds)
        data.color = LED
        data.shadow_soft_size = 1.0
        o = bpy.data.objects.new(f"led{i}", data)
        scene.collection.objects.link(o)
        o.location = pos
        o.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        o.parent = pivot

# Workbench: grey desk, pegboard wall.
FLOOR = -(rep["fit"]["dock"]["ball_bottom_above_table_mm"] + 50.0)
bpy.ops.mesh.primitive_plane_add(size=3000, location=(0, 0, FLOOR))
desk, nt, b = node_mat("desk")
b.inputs["Base Color"].default_value = (0.42, 0.40, 0.37, 1)
b.inputs["Roughness"].default_value = 0.8
noise = nt.nodes.new("ShaderNodeTexNoise")
noise.inputs["Scale"].default_value = 0.08
bump = nt.nodes.new("ShaderNodeBump")
bump.inputs["Strength"].default_value = 0.08
nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
bpy.context.object.data.materials.append(desk)

bpy.ops.mesh.primitive_plane_add(size=3000, location=(0, 260, 600), rotation=(math.radians(90), 0, 0))
wall, nt, b = node_mat("pegboard")
b.inputs["Base Color"].default_value = (0.55, 0.56, 0.58, 1)
b.inputs["Roughness"].default_value = 0.7
tc = nt.nodes.new("ShaderNodeTexCoord")
vor = nt.nodes.new("ShaderNodeTexVoronoi")
vor.inputs["Scale"].default_value = 0.04
vor.inputs["Randomness"].default_value = 0.0
ramp = nt.nodes.new("ShaderNodeValToRGB")
ramp.color_ramp.elements[0].position = 0.10
ramp.color_ramp.elements[0].color = (0.05, 0.05, 0.05, 1)
ramp.color_ramp.elements[1].position = 0.12
ramp.color_ramp.elements[1].color = (0.55, 0.56, 0.58, 1)
nt.links.new(tc.outputs["Object"], vor.inputs["Vector"])
nt.links.new(vor.outputs["Distance"], ramp.inputs["Fac"])
nt.links.new(ramp.outputs["Color"], b.inputs["Base Color"])
bpy.context.object.data.materials.append(wall)


def area(loc, power, size, target=(0, 0, -20)):
    d = bpy.data.lights.new("a", "AREA")
    d.energy, d.size = power*ROOM, size
    o = bpy.data.objects.new("a", d)
    scene.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()


area((-300, -250, 380), 700000, 400)
area((350, -150, 200), 250000, 300)
area((0, 150, 500), 200000, 300)

cd = bpy.data.cameras.new("cam")
cd.lens = 60
cam = bpy.data.objects.new("cam", cd)
scene.collection.objects.link(cam)
cam.location = (95, -330, 70)
cam.rotation_euler = (Vector((0, 0, -12)) - cam.location).to_track_quat("-Z", "Y").to_euler()
scene.camera = cam

scene.render.filepath = OUT[:-4] if OUT.endswith(".png") else OUT
bpy.ops.render.render(write_still=True)
print("Saved", OUT)
