#!/usr/bin/env python3
"""Render exported H0.2 solids with Blender (mm, ball-centre coordinates).

blender -b -P render_h02_case.py -- [export_dir] [preview_dir]
"""
import json
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
EXPORT = Path(argv[0]) if argv else ROOT / "exports" / "H0.2"
OUT = Path(argv[1]) if len(argv) > 1 else ROOT / "previews" / "H0.2"
OUT.mkdir(parents=True, exist_ok=True)

COLORS = {
    "base": ((0.35, 0.48, 0.63), 0.45), "lid": ((0.16, 0.28, 0.42), 0.45),
    "shelf": ((0.48, 0.61, 0.71), 0.45), "connector_holder": ((0.30, 0.40, 0.52), 0.45),
    "board_envelope": ((0.06, 0.48, 0.31), 0.5), "battery_dummy": ((0.98, 0.43, 0.09), 0.5),
    "jst_dummy": ((0.92, 0.92, 0.88), 0.4), "motor_dummy": ((0.50, 0.50, 0.53), 0.3),
    "connector_dummy": ((0.05, 0.06, 0.07), 0.35), "counterweight_dummy": ((0.85, 0.62, 0.20), 0.25),
    "skin_half_preview": ((0.13, 0.30, 0.52), 0.6), "liner_half_preview": ((0.97, 0.80, 0.42), 0.95),
}


def material(name, color, roughness):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def point_at(obj, target):
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()


def light(name, location, power, size, target=(0, 0, 0)):
    data = bpy.data.lights.new(name, "AREA")
    data.energy, data.shape, data.size = power, "DISK", size
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    point_at(obj, target)


def scene_setup():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 0.001
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 48
    scene.cycles.use_denoising = True
    scene.render.resolution_x = scene.render.resolution_y = 1100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.world = bpy.data.worlds.new("Studio")
    scene.world.use_nodes = True
    bg = scene.world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.8, 0.85, 0.92, 1)
    bg.inputs["Strength"].default_value = 0.7
    return scene


def load(name, path, offset=(0, 0, 0)):
    bpy.ops.wm.stl_import(filepath=str(path))
    obj = bpy.context.object
    obj.name = name
    color, rough = COLORS[name]
    obj.data.materials.append(material(name, color, rough))
    obj.location = offset
    return obj


def camera(scene, location, target, scale):
    bpy.ops.object.camera_add(location=location)
    cam = bpy.context.object
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = scale
    point_at(cam, target)
    scene.camera = cam
    return cam


def floor(z):
    bpy.ops.mesh.primitive_plane_add(size=3000, location=(0, 0, z))
    plane = bpy.context.object
    plane.data.materials.append(material("Backdrop", (0.88, 0.91, 0.94), 0.8))


def render(scene, name):
    scene.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)


def main():
    report = json.loads((EXPORT / "validation.json").read_text())
    names = list(report["validation"]["solids"])

    # 1. Ball cutaway: assumed skin/liner half shells around the closed assembly.
    scene = scene_setup()
    for n in names:
        load(n, EXPORT / f"{n}.stl")
    for n in ("skin_half_preview", "liner_half_preview"):
        load(n, EXPORT / "preview_only" / f"{n}.stl")
    floor(-50.2)
    light("Key", (90, 160, 140), 420000, 120)
    light("Fill", (-140, 90, 40), 200000, 120)
    light("Rim", (40, -80, 170), 160000, 90)
    camera(scene, (-30, 170, 80), (0, 0, 0), 122)
    render(scene, "H0.2_ball_cutaway")

    # 2. Exploded case stack (translation only).
    scene = scene_setup()
    lift = {"base": 0, "counterweight_dummy": 0, "battery_dummy": 12, "jst_dummy": 12,
            "shelf": 26, "board_envelope": 40, "motor_dummy": 40, "lid": 60,
            "connector_holder": 0, "connector_dummy": 0}
    for n in names:
        load(n, EXPORT / f"{n}.stl", (0, 0, lift[n]))
    floor(-11.6)
    light("Key", (80, -150, 190), 420000, 120, (0, 0, 20))
    light("Fill", (-130, -40, 110), 220000, 110, (0, 0, 20))
    light("Rim", (30, 120, 170), 260000, 90, (0, 0, 20))
    camera(scene, (120, -160, 140), (8, 0, 24), 130)
    render(scene, "H0.2_exploded")

    # 3. Open case top view (lid hidden), connector side visible.
    scene = scene_setup()
    for n in names:
        if n != "lid":
            load(n, EXPORT / f"{n}.stl")
    floor(-11.6)
    light("Key", (60, -110, 180), 380000, 110)
    light("Fill", (-110, -30, 110), 200000, 100)
    light("Rim", (20, 110, 160), 220000, 85)
    camera(scene, (70, -110, 150), (8, 0, 0), 96)
    render(scene, "H0.2_open")
    print("Rendered", OUT)


if __name__ == "__main__":
    main()
