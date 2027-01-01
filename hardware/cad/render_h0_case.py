#!/usr/bin/env python3
"""Render the exported H0.1 solids using Blender (all coordinates in mm)."""
import json
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
EXPORT = ROOT / "exports" / "H0.1"
OUT = ROOT / "previews" / "H0.1"
OUT.mkdir(parents=True, exist_ok=True)


def material(name, color, roughness=0.45):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def point_at(obj, target):
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()


def area(name, location, power, size):
    light = bpy.data.lights.new(name, "AREA")
    light.energy = power
    light.shape = "DISK"
    light.size = size
    obj = bpy.data.objects.new(name, light)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    point_at(obj, (0, 0, 20))


report = json.loads((EXPORT / "validation.json").read_text())
for layout in report["layouts"]:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 0.001
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 40
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1000
    scene.render.resolution_y = 1000
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.world = bpy.data.worlds.new("Studio")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.8, 0.85, 0.92, 1)
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.65
    mats = {
        "base": material("Case / pale blue", (0.35, 0.48, 0.63)),
        "lid": material("Lid / dark blue", (0.16, 0.28, 0.42)),
        "shelf": material("Removable shelf", (0.48, 0.61, 0.71)),
        "board_envelope": material("Board envelope / NOT actual PCB", (0.06, 0.48, 0.31)),
        "battery_dummy": material("Battery dummy / NOT selected cell", (0.98, 0.43, 0.09)),
    }
    stacked = layout["layout"].startswith("B")
    lift = ({"base": 0, "battery_dummy": 9, "shelf": 20,
             "board_envelope": 32, "lid": 50} if stacked else
            {"base": 0, "battery_dummy": 12, "board_envelope": 12, "lid": 36})
    objects = {}
    for name in layout["validation"]["solids"]:
        bpy.ops.wm.stl_import(filepath=str(EXPORT / layout["layout"] / f"{name}.stl"))
        obj = bpy.context.object
        obj.name = name
        obj.data.materials.append(mats[name])
        # Preserve exported geometry: explode with translation only.
        obj.location.z += lift[name]
        objects[name] = obj

    bpy.ops.mesh.primitive_plane_add(size=2000, location=(0, 0, -0.12))
    floor = bpy.context.object
    floor.name = "Studio floor"
    floor.data.materials.append(material("Backdrop", (0.88, 0.91, 0.94), 0.8))
    area("Key", (60, -100, 170), 300000, 110)
    area("Fill", (-100, -30, 100), 160000, 100)
    area("Rim", (20, 100, 150), 250000, 85)
    bpy.ops.object.camera_add(location=(105, -150, 135))
    camera = bpy.context.object
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = 117
    scene.camera = camera
    point_at(camera, (0, 0, 34 if stacked else 23))
    scene.render.filepath = str(OUT / f'{layout["layout"]}_exploded.png')
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT / f'{layout["layout"]}.blend'))
    bpy.ops.render.render(write_still=True)
    # Top-open assembled view: lid hidden, all other components at nominal locations.
    objects["lid"].hide_render = True
    for name, obj in objects.items():
        obj.location.z -= lift[name]
    camera.location = (95, -130, 155)
    camera.data.ortho_scale = 100
    point_at(camera, (0, 0, 7))
    scene.render.filepath = str(OUT / f'{layout["layout"]}_open.png')
    bpy.ops.render.render(write_still=True)
print("Rendered actual exported CAD to", OUT)
