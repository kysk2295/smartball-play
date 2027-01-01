#!/usr/bin/env python3
"""Build an interactive review scene of H0.3 for opening in Blender (not for rendering).

blender -b -P make_h03_review_blend.py -- [export_dir] [out.blend]

Every exported part is imported in mm at ball-centre coordinates, named in Korean,
coloured, and grouped into collections so layers can be hidden one at a time.
"""
import sys
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[1]
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
EXPORT = Path(argv[0]) if argv else ROOT / "exports" / "H0.3"
OUT = Path(argv[1]) if len(argv) > 1 else ROOT / "previews" / "H0.3" / "H0.3_review.blend"

# collection -> [(stl name, display name, RGBA)]
GROUPS = {
    "1 외피": [
        ("skin_top", "외피_위", (0.36, 0.53, 0.72, 0.35)),
        ("skin_bottom", "외피_아래", (0.36, 0.53, 0.72, 0.35)),
    ],
    "2 완충재": [
        ("liner_top", "완충재_위", (0.93, 0.86, 0.68, 0.55)),
        ("liner_bottom", "완충재_아래", (0.93, 0.86, 0.68, 0.55)),
    ],
    "3 케이스 (출력할 것)": [
        ("lid", "케이스_뚜껑", (0.62, 0.74, 0.86, 1)),
        ("shelf", "케이스_선반", (0.55, 0.68, 0.82, 1)),
        ("base", "케이스_바닥", (0.66, 0.77, 0.88, 1)),
        ("connector_holder", "충전단자_홀더", (0.55, 0.68, 0.82, 1)),
    ],
    "4 부품 더미 (사서 넣을 것)": [
        ("board_envelope", "XIAO보드", (0.45, 0.78, 0.62, 1)),
        ("battery_dummy", "배터리_502030", (0.85, 0.35, 0.30, 1)),
        ("jst_dummy", "JST커넥터", (0.95, 0.95, 0.95, 1)),
        ("motor_dummy", "진동모터", (0.80, 0.80, 0.82, 1)),
        ("driver_dummy", "구동기판", (0.15, 0.45, 0.28, 1)),
        ("connector_dummy", "마그네틱단자", (0.15, 0.15, 0.17, 1)),
        ("counterweight_dummy", "황동추", (0.80, 0.62, 0.25, 1)),
        ("led_top_dummy", "LED_위", (1.0, 0.95, 0.55, 1)),
        ("led_bottom_dummy", "LED_아래", (1.0, 0.95, 0.55, 1)),
    ],
}

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
scene.unit_settings.length_unit = "MILLIMETERS"
scene.unit_settings.scale_length = 0.001  # 1 Blender unit = 1 mm, so the measure tool reads mm

for coll_name, parts in GROUPS.items():
    coll = bpy.data.collections.new(coll_name)
    scene.collection.children.link(coll)
    for stl, label, rgba in parts:
        bpy.ops.wm.stl_import(filepath=str(EXPORT / f"{stl}.stl"))
        obj = bpy.context.object
        obj.name = f"{label} ({stl})"
        obj.color = rgba
        for c in obj.users_collection:
            c.objects.unlink(obj)
        coll.objects.link(obj)

# Viewport: solid shading with per-object colours and see-through outer layers.
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type != "VIEW_3D":
            continue
        for space in area.spaces:
            if space.type == "VIEW_3D":
                space.shading.type = "SOLID"
                space.shading.color_type = "OBJECT"
                space.clip_start = 0.1
                space.clip_end = 5000
                space.overlay.grid_scale = 0.001

bpy.ops.wm.save_as_mainfile(filepath=str(OUT))
print("Saved", OUT)
