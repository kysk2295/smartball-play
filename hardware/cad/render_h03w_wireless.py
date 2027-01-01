#!/usr/bin/env python3
"""Render H0.3W (wireless-charging ball + dock) with Blender.

blender -b -P render_h03w_wireless.py -- [export_dir] [preview_dir]
The ball's +X (coil side) is turned to point down so it rests in the dock.
"""
import math
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from render_h02_case import (COLORS, material, light, camera, floor,  # noqa: E402
                             scene_setup)

ROOT = Path(__file__).resolve().parents[1]
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
EXPORT = Path(argv[0]) if argv else ROOT / "exports" / "H0.3W"
OUT = Path(argv[1]) if len(argv) > 1 else ROOT / "previews" / "H0.3W"
OUT.mkdir(parents=True, exist_ok=True)
COLORS.update({
    "coil_holder": ((0.30, 0.40, 0.52), 0.45), "driver_dummy": ((0.10, 0.36, 0.22), 0.5),
    "rx_coil_dummy": ((0.80, 0.45, 0.18), 0.25), "tx_coil_dummy": ((0.80, 0.45, 0.18), 0.25),
    "rx_board_dummy": ((0.06, 0.40, 0.22), 0.5), "tx_board_dummy": ((0.06, 0.40, 0.22), 0.5),
    "led_top_dummy": ((0.97, 0.97, 0.97), 0.3), "led_bottom_dummy": ((0.97, 0.97, 0.97), 0.3),
    "led_side_pos_dummy": ((0.97, 0.97, 0.97), 0.3), "led_side_neg_dummy": ((0.97, 0.97, 0.97), 0.3),
    "amp_dummy": ((0.10, 0.25, 0.55), 0.5), "speaker_dummy": ((0.12, 0.12, 0.14), 0.4),
    "usb_dummy": ((0.70, 0.70, 0.72), 0.3), "usb_plug": ((0.85, 0.90, 0.96), 0.5),
    **{n: ((0.97, 0.97, 0.97), 0.3) for n in ("led_ring_dummy", "led_top_pos_dummy", "led_top_neg_dummy",
                                                 "led_bottom_pos_dummy", "led_bottom_neg_dummy")},
    "liner_bottom": ((0.97, 0.80, 0.42), 0.95), "liner_top": ((0.97, 0.80, 0.42), 0.95),
    "skin_bottom": ((0.13, 0.30, 0.52), 0.6), "skin_top": ((0.13, 0.30, 0.52), 0.6),
    "dock_body": ((0.92, 0.92, 0.90), 0.5), "dock_bottom": ((0.70, 0.70, 0.68), 0.5),
})
import os  # noqa: E402
if os.environ.get("SB_SKIN", "opal" if EXPORT.name.startswith("H0.6") else "") == "opal":
    # H0.6: milky (opal) TPU skin over a clear-ish sparse lattice, white PETG inner parts.
    COLORS.update({"skin_bottom": ((0.86, 0.85, 0.81), 0.55), "skin_top": ((0.86, 0.85, 0.81), 0.55),
                   "liner_bottom": ((0.80, 0.88, 0.90), 0.9), "liner_top": ((0.80, 0.88, 0.90), 0.9)})
COLORS.update({
    "coil_cap": ((0.30, 0.40, 0.52), 0.45), "speaker_cup": ((0.30, 0.40, 0.52), 0.45),
    "haptic_dummy": ((0.10, 0.25, 0.55), 0.5), "led_switch_dummy": ((0.06, 0.40, 0.22), 0.5),
    "bulk_cap_dummy": ((0.10, 0.10, 0.12), 0.4), "counterweight_dummy": ((0.80, 0.62, 0.25), 0.3),
    **{f"{s}_magnet_{i}": ((0.62, 0.64, 0.68), 0.25) for s in ("ball", "dock") for i in range(1, 5)},
})
for _n in ("liner_bottom", "liner_top", "skin_bottom", "skin_top", "dock_body", "coil_holder"):
    COLORS[_n + "_cut"] = COLORS[_n]
CASE = ["base", "shelf", "lid", "board_envelope", "battery_dummy", "jst_dummy", "motor_dummy",
        "counterweight_dummy", "driver_dummy", "led_top_dummy", "led_bottom_dummy",
        "rx_coil_dummy", "rx_board_dummy"]
CASE += ["led_side_pos_dummy", "led_side_neg_dummy", "amp_dummy", "speaker_dummy", "usb_dummy", "usb_plug",
         "led_ring_dummy", "led_top_pos_dummy", "led_top_neg_dummy", "led_bottom_pos_dummy",
         "led_bottom_neg_dummy", "coil_cap", "speaker_cup", "haptic_dummy", "led_switch_dummy",
         "bulk_cap_dummy", "ball_magnet_1", "ball_magnet_2", "ball_magnet_3", "ball_magnet_4"]
CASE = [n for n in dict.fromkeys(CASE) if (EXPORT / f"{n}.stl").exists()]
DOCK_INNER = [n for n in ["tx_coil_dummy", "tx_board_dummy", "dock_magnet_1", "dock_magnet_2", "dock_magnet_3", "dock_magnet_4"] if (EXPORT / f"{n}.stl").exists()]
P = EXPORT.name                         # file-name prefix, e.g. H0.3W or H0.4
DOWN = (0, math.radians(90), 0)       # ball +X -> world -Z
import json  # noqa: E402
_fit = json.loads((EXPORT / "validation.json").read_text())["fit"]["dock"]
FLOOR_Z = -(_fit["ball_bottom_above_table_mm"] + 50.0)   # dock underside


def load(name, offset=(0, 0, 0)):
    src = EXPORT / "preview_only" if name.endswith("_cut") else EXPORT
    bpy.ops.wm.stl_import(filepath=str(src / f"{name}.stl"))
    obj = bpy.context.object
    obj.name = name
    color, rough = COLORS[name]
    obj.data.materials.append(material(name, color, rough))
    obj.rotation_euler = DOWN
    obj.location = offset
    return obj


def render(scene, name):
    scene.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)


# 1. Cutaway: ball resting in the dock, both cut at y = 0.
scene = scene_setup()
for n in CASE + DOCK_INNER + ["dock_bottom"]:
    load(n)
for n in ("liner_bottom", "liner_top", "skin_bottom", "skin_top", "dock_body", "coil_holder"):
    load(n + "_cut")
floor(FLOOR_Z)
light("Key", (-60, 170, 140), 420000, 130)
light("Fill", (140, 90, 0), 200000, 120)
light("Rim", (40, -80, 170), 160000, 90)
camera(scene, (-20, 180, -10), (0, 0, -8), 150)
render(scene, f"{P}_cutaway_on_dock")

# 2. Outside: closed ball on the dock.
scene = scene_setup()
for n in ("skin_bottom", "skin_top", "dock_body", "dock_bottom"):
    load(n)
floor(FLOOR_Z)
light("Key", (90, -150, 120), 420000, 130)
light("Fill", (-140, -60, 40), 200000, 120)
light("Rim", (40, 120, 170), 220000, 90)
camera(scene, (150, -170, 40), (0, 0, -10), 150)
render(scene, f"{P}_ball_on_dock")

# 3. Empty dock seen from above: the cup the ball sits in.
scene = scene_setup()
for n in ("dock_body", "dock_bottom"):
    load(n)
floor(FLOOR_Z)
light("Key", (90, -150, 120), 380000, 120, (0, 0, -50))
light("Fill", (-120, -40, 60), 200000, 110, (0, 0, -50))
light("Rim", (30, 120, 120), 220000, 90, (0, 0, -50))
camera(scene, (110, -130, 60), (0, 0, -48), 100)
render(scene, f"{P}_dock")

# 4. Dock from below: screw counterbores, rubber-foot recesses, USB slot, LED window.
scene = scene_setup()
for n in ("dock_body", "dock_bottom"):
    load(n)
light("Key", (90, -150, -160), 380000, 120, (0, 0, -55))
light("Fill", (-120, -40, -100), 200000, 110, (0, 0, -55))
light("Rim", (30, 120, 40), 220000, 90, (0, 0, -55))
camera(scene, (90, -110, -170), (0, 0, -55), 100)
render(scene, f"{P}_dock_underside")

# 5. Ball top in the dock: the orientation ring faces up.
scene = scene_setup()
for n in ("skin_bottom", "skin_top", "dock_body", "dock_bottom"):
    load(n)
floor(FLOOR_Z)
light("Key", (60, -120, 200), 420000, 130)
light("Fill", (-140, -60, 80), 200000, 120)
camera(scene, (40, -60, 220), (0, 0, 0), 120)
render(scene, f"{P}_orientation_mark")
print("Rendered", OUT)
