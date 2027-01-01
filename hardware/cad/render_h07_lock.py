#!/usr/bin/env python3
"""Render the H0.7 hidden-screw lock from the exported CAD meshes.

Every visible solid is imported from hardware/exports/H0.7.  The exploded view
uses translation only; it does not redraw or reinterpret any part.

blender -b -P hardware/cad/render_h07_lock.py -- \
  hardware/exports/H0.7 hardware/previews/H0.7
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
EXPORT = Path(argv[0]) if argv else ROOT / "exports" / "H0.7"
OUT = Path(argv[1]) if len(argv) > 1 else ROOT / "previews" / "H0.7"
OUT.mkdir(parents=True, exist_ok=True)

PALETTE = {
    "skin": (0.36, 0.62, 0.86, 1), "liner": (0.93, 0.72, 0.30, 1),
    "case": (0.24, 0.39, 0.57, 1), "shelf": (0.47, 0.62, 0.75, 1),
    "board": (0.06, 0.36, 0.20, 1), "battery": (0.94, 0.53, 0.09, 1),
    "speaker": (0.08, 0.09, 0.11, 1), "coil": (0.75, 0.39, 0.10, 1),
    "metal": (0.50, 0.52, 0.56, 1), "brass": (0.80, 0.56, 0.13, 1),
    "led": (0.96, 0.96, 0.96, 1), "dock": (0.82, 0.85, 0.87, 1),
    "post": (0.92, 0.18, 0.16, 1), "screw": (0.78, 0.79, 0.82, 1), "plug": (0.10, 0.75, 0.70, 1),
}


def category(name):
    if name.startswith("screw_post"): return "post"
    if name.startswith(("lock_screw", "lock_washer")): return "screw"
    if name.startswith("screw_plug"): return "plug"
    if name.startswith("skin_") or name.startswith("shell_"): return "skin"
    if name.startswith("liner_"): return "liner"
    if name in ("base", "lid", "coil_holder", "coil_cap"): return "case"
    if name == "shelf": return "shelf"
    if name in ("board_envelope", "driver_dummy", "amp_dummy", "rx_board_dummy", "tx_board_dummy", "jst_dummy"): return "board"
    if name == "battery_dummy": return "battery"
    if name == "speaker_dummy": return "speaker"
    if "coil_dummy" in name: return "coil"
    if "magnet" in name or name == "motor_dummy": return "metal"
    if name == "counterweight_dummy": return "brass"
    if name.startswith("led_"): return "led"
    if name.startswith("dock_"): return "dock"
    return "case"


def material(name, alpha=1.0, emission=None):
    cat = category(name)
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    color = PALETTE[cat]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = 0.28 if cat in ("skin", "metal", "screw") else 0.48
    if cat == "screw":
        bsdf.inputs["Metallic"].default_value = 0.9
    if cat == "skin":
        bsdf.inputs["Coat Weight"].default_value = 0.25
        bsdf.inputs["Subsurface Weight"].default_value = 0.08
    if alpha < 1:
        bsdf.inputs["Alpha"].default_value = alpha
        mat.surface_render_method = "DITHERED"
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1)
        bsdf.inputs["Emission Strength"].default_value = 4.0
    return mat


def setup():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 0.001
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = scene.render.resolution_y = 1000
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = False
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.world = bpy.data.worlds.new("white studio")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.96, 0.97, 0.99, 1)
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.45
    return scene


def point_at(obj, target):
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()


def area(name, location, energy, size, target=(0, 0, 0)):
    data = bpy.data.lights.new(name, "AREA")
    data.energy, data.shape, data.size = energy, "DISK", size
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    point_at(obj, target)


def camera(scene, location, target, scale):
    bpy.ops.object.camera_add(location=location)
    cam = bpy.context.object
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = scale
    point_at(cam, target)
    scene.camera = cam


def load(name, offset=(0, 0, 0), cut=False, alpha=1.0, emission=None):
    src = EXPORT / "preview_only" / f"{name}_cut.stl" if cut else EXPORT / f"{name}.stl"
    if not src.exists():
        return None
    bpy.ops.wm.stl_import(filepath=str(src))
    obj = bpy.context.object
    obj.name = name + ("_cut" if cut else "")
    obj.location = offset
    obj.data.materials.append(material(name, alpha, emission))
    for poly in obj.data.polygons:
        poly.use_smooth = True
    return obj


def studio_lights(target=(0, 0, 0)):
    area("Key", (120, -160, 170), 180000, 110, target)
    area("Fill", (-150, -60, 80), 90000, 130, target)
    area("Rim", (40, 120, 190), 130000, 90, target)


def render(scene, filename):
    scene.render.filepath = str(OUT / filename)
    bpy.ops.render.render(write_still=True)



CORE = ["base", "shelf", "lid", "board_envelope", "battery_dummy", "jst_dummy", "motor_dummy",
        "haptic_dummy", "led_switch_dummy", "bulk_cap_dummy", "led_ring_dummy",
        "led_top_pos_dummy", "led_top_neg_dummy", "led_bottom_pos_dummy", "led_bottom_neg_dummy"]
MODULES = ["coil_holder", "coil_cap", "rx_coil_dummy", "rx_board_dummy", "ball_magnet_1", "ball_magnet_2",
           "ball_magnet_3", "ball_magnet_4", "speaker_cup", "speaker_dummy", "amp_dummy", "counterweight_dummy"]
LOCK = [1, 2, 3]


def exploded():
    """Upper half lifted, screws/washers and plugs above their bores, posts in place."""
    scene = setup()
    for name in ["liner_bottom", "skin_bottom"]:
        load(name, alpha=0.55)
    for name in CORE + MODULES:
        load(name)
    for i in LOCK:
        load(f"screw_post_{i}")
        load(f"lock_washer_{i}", (0, 0, 118))
        load(f"lock_screw_{i}", (0, 0, 118))
        load(f"screw_plug_{i}", (0, 0, 102))
    for name in ["liner_top", "skin_top"]:
        load(name, (0, 0, 62), alpha=0.45)
    studio_lights((0, 0, 45))
    camera(scene, (150, -210, 200), (0, 0, 45), 250)
    render(scene, "H0.7_lock_exploded.png")


def section(filename, scale, target):
    """Cut at y = 0: the 180 deg screw (x = -33) lies in the cut plane."""
    scene = setup()
    for name in ("skin_bottom", "skin_top", "liner_bottom", "liner_top", "base", "shelf", "lid",
                 "coil_holder", "coil_cap", "speaker_cup", "screw_post_2", "lock_screw_2",
                 "lock_washer_2", "screw_plug_2"):
        load(name, cut=True, alpha=0.72 if name.startswith(("skin", "liner")) else 1.0)
    for name in [n for n in CORE + MODULES if n not in ("base", "shelf", "lid", "coil_holder", "coil_cap", "speaker_cup")]:
        load(name)
    studio_lights(target)
    camera(scene, (target[0], 190, target[2] + 4), target, scale)
    render(scene, filename)


def closed_top():
    """Closed ball from above: the three plugs are the only marks on the skin."""
    scene = setup()
    load("skin_bottom")
    load("skin_top")
    for i in LOCK:
        load(f"screw_plug_{i}")
    bpy.ops.mesh.primitive_plane_add(size=500, location=(0, 0, -50.2))
    bpy.context.object.data.materials.append(material("dock_body"))
    studio_lights()
    camera(scene, (70, -95, 190), (0, 0, 0), 125)
    render(scene, "H0.7_lock_closed.png")


exploded()
section("H0.7_lock_section.png", 118, (0, 0, 0))
section("H0.7_lock_section_zoom.png", 62, (-30, 0, 14))
closed_top()
print("Rendered H0.7 lock views to", OUT)
