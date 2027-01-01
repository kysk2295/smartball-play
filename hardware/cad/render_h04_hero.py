#!/usr/bin/env python3
"""H0.4 product-style images. Illustration only: the TPU lattice is approximated
(scattering volume, or a banded transparency pattern on cut faces), not simulated.

blender -b -P render_h04_hero.py -- [mode] [export_dir] [out_dir]
mode: hero (blue LEDs, soft room) | day (LEDs off, bright room) |
      red (red LEDs, dim room) | cut (half section showing the inside)
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
MODE = argv[0] if argv else "hero"
EXPORT = Path(argv[1]) if len(argv) > 1 else ROOT / "exports" / "H0.4"
OUT = Path(argv[2]) if len(argv) > 2 else ROOT / "previews" / EXPORT.name
DOWN = (0, math.radians(90), 0)          # coil side (+X) down into the dock
LED = {"hero": (0.15, 0.55, 1.0), "red": (1.0, 0.07, 0.03), "cut": (0.15, 0.55, 1.0), "day": None}[MODE]
ROOM = {"hero": 1.0, "day": 2.0, "red": 0.12, "cut": 1.3}[MODE]
NAMES = {k: f"{EXPORT.name}_{v}" for k, v in
         {"hero": "hero", "day": "day", "red": "red_glow", "cut": "cutaway_real"}.items()}
CUT = MODE == "cut"

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.scale_length = 0.001
scene.render.engine = "CYCLES"
scene.cycles.samples = 160
scene.cycles.use_denoising = True
scene.cycles.volume_bounces = 4
scene.cycles.transparent_max_bounces = 64
scene.render.resolution_x, scene.render.resolution_y = 1400, 1050
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast"
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.78, 0.80, 0.84, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.25*ROOM


def mat(name, color, rough=0.5, **inputs):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    for k, v in inputs.items():
        b.inputs[k].default_value = v
    return m


def scatter_volume(name, density, color):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.remove(nt.nodes["Principled BSDF"])
    vol = nt.nodes.new("ShaderNodeVolumePrincipled")
    vol.inputs["Density"].default_value = density
    vol.inputs["Color"].default_value = (*color, 1)
    vol.inputs["Anisotropy"].default_value = 0.2
    nt.links.new(vol.outputs[0], nt.nodes["Material Output"].inputs["Volume"])
    return m


def lattice_surface(name):
    """Cut-face look of a gyroid-like lattice: wavy translucent bands with see-through gaps."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (0.95, 0.96, 0.99, 1)
    b.inputs["Roughness"].default_value = 0.45
    b.inputs["Subsurface Weight"].default_value = 0.4
    tc = nt.nodes.new("ShaderNodeTexCoord")
    wave = nt.nodes.new("ShaderNodeTexWave")
    wave.wave_type = "RINGS"
    wave.rings_direction = "SPHERICAL"
    wave.inputs["Scale"].default_value = 0.08
    wave.inputs["Distortion"].default_value = 9.0
    wave.inputs["Detail"].default_value = 1.5
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.80
    ramp.color_ramp.elements[1].position = 0.86
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(tc.outputs["Object"], wave.inputs["Vector"])
    nt.links.new(wave.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], mix.inputs["Fac"])
    nt.links.new(tr.outputs[0], mix.inputs[1])
    nt.links.new(b.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], nt.nodes["Material Output"].inputs["Surface"])
    return m


def imp(name, material, folder=None):
    bpy.ops.wm.stl_import(filepath=str((folder or EXPORT) / f"{name}.stl"))
    o = bpy.context.object
    o.data.materials.append(material)
    o.rotation_euler = DOWN
    bpy.ops.object.shade_smooth()
    return o


prev = EXPORT / "preview_only"
skin = mat("skin", (0.93, 0.95, 0.98), 0.42, **{
    "Transmission Weight": 0.25 if CUT else 0.55, "Subsurface Weight": 0.5,
    "Subsurface Radius": (3.0, 3.0, 3.0), "IOR": 1.5})
for n in ("skin_top", "skin_bottom"):
    imp(n + "_cut", skin, prev) if CUT else imp(n, skin)
if not CUT and (EXPORT / "usb_plug.stl").exists():
    imp("usb_plug", skin)
if CUT:
    lat = lattice_surface("lattice")
    for n in ("liner_top", "liner_bottom"):
        imp(n + "_cut", lat, prev)
else:
    liner = scatter_volume("lattice", 0.035, (0.97, 0.98, 1.0))
    for n in ("liner_top", "liner_bottom"):
        imp(n, liner)

core = mat("core", (0.86, 0.89, 0.93), 0.5)
for n in ("base", "lid", "shelf"):
    imp(n, core)
if CUT:
    inside = {"board_envelope": (0.06, 0.48, 0.31), "battery_dummy": (0.98, 0.43, 0.09),
              "motor_dummy": (0.55, 0.55, 0.58), "driver_dummy": (0.10, 0.36, 0.22),
              "counterweight_dummy": (0.85, 0.62, 0.20), "jst_dummy": (0.92, 0.92, 0.88),
              "rx_coil_dummy": (0.80, 0.45, 0.18), "rx_board_dummy": (0.06, 0.40, 0.22),
              "tx_coil_dummy": (0.80, 0.45, 0.18), "tx_board_dummy": (0.06, 0.40, 0.22),
              "amp_dummy": (0.10, 0.25, 0.55), "speaker_dummy": (0.12, 0.12, 0.14),
              "usb_dummy": (0.70, 0.70, 0.72), "usb_plug": (0.85, 0.90, 0.96)}
    for n, c in inside.items():
        if (EXPORT / f"{n}.stl").exists():
            imp(n, mat(n, c, 0.45))
    imp("coil_holder_cut", mat("holder", (0.55, 0.68, 0.82), 0.45), prev)

for n in ("led_top_dummy", "led_bottom_dummy", "led_side_pos_dummy", "led_side_neg_dummy"):
    if LED is None:
        imp(n, mat(n, (0.95, 0.95, 0.95), 0.3))
        continue
    o = imp(n, mat(n, LED, 0.3, **{"Emission Color": (*LED, 1), "Emission Strength": 60.0}))
    c = o.matrix_world @ (sum((v.co for v in o.data.vertices), Vector()) / len(o.data.vertices))
    bpy.ops.object.light_add(type="POINT", location=c)
    pl = bpy.context.object
    pl.data.color, pl.data.energy, pl.data.shadow_soft_size = LED, 2600 if not CUT else 900, 5

dock = mat("dock", (0.96, 0.96, 0.95), 0.35)
imp("dock_body_cut", dock, prev) if CUT else imp("dock_body", dock)
imp("dock_bottom", dock)

bpy.ops.mesh.primitive_plane_add(size=4000, location=(0, 0, -61.0))
bpy.context.object.data.materials.append(mat("table", (0.80, 0.78, 0.75), 0.55))


def area(loc, power, size, target=(0, 0, -10)):
    d = bpy.data.lights.new("a", "AREA")
    d.energy, d.size = power*ROOM, size
    o = bpy.data.objects.new("a", d)
    scene.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()


area((260, -220, 260), 450000, 260)
area((-260, -120, 120), 120000, 220)
area((0, 260, 220), 150000, 200)
if CUT:
    area((60, 320, 80), 260000, 220)

cd = bpy.data.cameras.new("cam")
cd.lens = 85
cam = bpy.data.objects.new("cam", cd)
scene.collection.objects.link(cam)
cam.location = (-150, 440, 90) if CUT else (300, -390, 110)
cam.rotation_euler = (Vector((0, 0, -8)) - cam.location).to_track_quat("-Z", "Y").to_euler()
scene.camera = cam

scene.render.filepath = str(OUT / f"{NAMES[MODE]}.png")
bpy.ops.render.render(write_still=True)
print("Saved", scene.render.filepath)
