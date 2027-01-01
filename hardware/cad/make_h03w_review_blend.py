#!/usr/bin/env python3
"""Build an interactive review scene of H0.3W (wireless ball + dock) for Blender.

blender -b -P make_h03w_review_blend.py -- [export_dir] [out.blend]

Parts are imported in mm, named in Korean, coloured and grouped. The ball is
turned so its coil side (+X) points down and it sits in the dock.
"""
import math
import sys
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[1]
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
EXPORT = Path(argv[0]) if argv else ROOT / "exports" / "H0.3W"
OUT = Path(argv[1]) if len(argv) > 1 else ROOT / "previews" / "H0.3W" / "H0.3W_review.blend"

GROUPS = {
    "1 외피": [
        ("skin_top", "외피_위", (0.36, 0.53, 0.72, 0.45)),
        ("skin_bottom", "외피_아래", (0.36, 0.53, 0.72, 0.45)),
    ],
    "2 완충재": [
        ("liner_top", "완충재_위", (0.93, 0.86, 0.68, 0.55)),
        ("liner_bottom", "완충재_아래", (0.93, 0.86, 0.68, 0.55)),
    ],
    "3 케이스 (출력할 것)": [
        ("lid", "케이스_뚜껑", (0.62, 0.74, 0.86, 1)),
        ("shelf", "케이스_선반", (0.55, 0.68, 0.82, 1)),
        ("base", "케이스_바닥", (0.66, 0.77, 0.88, 1)),
    ],
    "4 부품 더미 (사서 넣을 것)": [
        ("board_envelope", "XIAO보드", (0.45, 0.78, 0.62, 1)),
        ("battery_dummy", "배터리_502030", (0.85, 0.35, 0.30, 1)),
        ("jst_dummy", "JST커넥터", (0.95, 0.95, 0.95, 1)),
        ("motor_dummy", "진동모터", (0.80, 0.80, 0.82, 1)),
        ("driver_dummy", "구동기판", (0.15, 0.45, 0.28, 1)),
        ("counterweight_dummy", "황동추", (0.80, 0.62, 0.25, 1)),
        ("led_top_dummy", "LED_위", (1.0, 0.95, 0.55, 1)),
        ("led_bottom_dummy", "LED_아래", (1.0, 0.95, 0.55, 1)),
        ("led_side_pos_dummy", "LED_옆_+Y", (1.0, 0.95, 0.55, 1)),
        ("led_side_neg_dummy", "LED_옆_-Y", (1.0, 0.95, 0.55, 1)),
        ("amp_dummy", "앰프기판", (0.10, 0.25, 0.55, 1)),
        ("speaker_dummy", "스피커", (0.15, 0.15, 0.17, 1)),
        ("usb_dummy", "USB-C단자", (0.70, 0.70, 0.72, 1)),
        ("usb_plug", "USB-C마개", (0.85, 0.90, 0.96, 1)),
        ("led_ring_dummy", "LED띠_둘레", (1.0, 0.95, 0.55, 1)),
        ("led_top_pos_dummy", "LED띠_위1", (1.0, 0.95, 0.55, 1)),
        ("led_top_neg_dummy", "LED띠_위2", (1.0, 0.95, 0.55, 1)),
        ("led_bottom_pos_dummy", "LED띠_아래1", (1.0, 0.95, 0.55, 1)),
        ("led_bottom_neg_dummy", "LED띠_아래2", (1.0, 0.95, 0.55, 1)),
    ],
    "5 무선 충전 수신 (공 안)": [
        ("coil_holder", "코일홀더", (0.55, 0.68, 0.82, 1)),
        ("rx_coil_dummy", "수신코일", (0.85, 0.50, 0.20, 1)),
        ("rx_board_dummy", "수신기판", (0.15, 0.45, 0.28, 1)),
    ],
    "6 충전 받침대": [
        ("dock_body", "받침대_몸체", (0.92, 0.92, 0.90, 0.85)),
        ("dock_bottom", "받침대_바닥판", (0.75, 0.75, 0.73, 1)),
        ("tx_coil_dummy", "송신코일", (0.85, 0.50, 0.20, 1)),
        ("tx_board_dummy", "송신기판", (0.15, 0.45, 0.28, 1)),
    ],
}

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
scene.unit_settings.length_unit = "MILLIMETERS"
scene.unit_settings.scale_length = 0.001

for coll_name, parts in GROUPS.items():
    coll = bpy.data.collections.new(coll_name)
    scene.collection.children.link(coll)
    for stl, label, rgba in parts:
        if not (EXPORT / f"{stl}.stl").exists():
            continue
        bpy.ops.wm.stl_import(filepath=str(EXPORT / f"{stl}.stl"))
        obj = bpy.context.object
        obj.name = f"{label} ({stl})"
        obj.color = rgba
        obj.rotation_euler = (0, math.radians(90), 0)   # coil side down, dock below
        for c in obj.users_collection:
            c.objects.unlink(obj)
        coll.objects.link(obj)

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

bpy.ops.wm.save_as_mainfile(filepath=str(OUT))
print("Saved", OUT)
