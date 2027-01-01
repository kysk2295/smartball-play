#!/usr/bin/env python3
"""Build the H0.7 review scene for Blender, with every exported part grouped and named in Korean.

blender -b -P make_h07_review_blend.py -- <export_dir> <out.blend>
Any STL in the export folder that is not listed below is still imported into "9 기타" so nothing is missed.
"""
import sys
from pathlib import Path

import bpy

argv = sys.argv[sys.argv.index("--") + 1:]
EXPORT, OUT = Path(argv[0]), Path(argv[1])

GROUPS = {
    "1 외피·완충재 (TPU, 반구 2개로 출력)": [
        ("shell_top", "TPU반구_위 (외피+격자)", (0.95, 0.95, 0.92, 0.35)),
        ("shell_bottom", "TPU반구_아래 (외피+격자)", (0.95, 0.95, 0.92, 0.35)),
        ("skin_top", "참고_외피영역_위", (0.97, 0.97, 0.96, 0.25)),
        ("skin_bottom", "참고_외피영역_아래", (0.97, 0.97, 0.96, 0.25)),
        ("liner_top", "참고_격자영역_위", (0.80, 0.90, 0.92, 0.25)),
        ("liner_bottom", "참고_격자영역_아래", (0.80, 0.90, 0.92, 0.25)),
    ],
    "2 코어 케이스 (PETG 출력)": [
        ("base", "코어_바닥통", (0.66, 0.77, 0.88, 1)),
        ("shelf", "코어_선반", (0.55, 0.68, 0.82, 1)),
        ("lid", "코어_뚜껑 (보드 누름 리브·모터 누름 기둥)", (0.47, 0.55, 0.72, 1)),
    ],
    "3 코어 속 부품 (사서 넣을 것)": [
        ("board_envelope", "XIAO보드", (0.45, 0.78, 0.62, 1)),
        ("battery_dummy", "배터리_TW-802030", (0.95, 0.58, 0.22, 1)),
        ("jst_dummy", "배터리커넥터_1.25mm", (0.95, 0.95, 0.95, 1)),
        ("motor_dummy", "진동모터_10mm", (0.80, 0.80, 0.82, 1)),
        ("haptic_dummy", "햅틱드라이버_DRV2605L (뚜껑 아래)", (0.12, 0.30, 0.70, 1)),
        ("led_switch_dummy", "LED전원스위치_만능기판", (0.20, 0.50, 0.30, 1)),
        ("bulk_cap_dummy", "콘덴서_220uF", (0.15, 0.15, 0.18, 1)),
        ("led_ring_dummy", "LED띠_둘레", (1.0, 0.95, 0.55, 1)),
        ("led_top_pos_dummy", "LED띠_위1", (1.0, 0.95, 0.55, 1)),
        ("led_top_neg_dummy", "LED띠_위2", (1.0, 0.95, 0.55, 1)),
        ("led_bottom_pos_dummy", "LED띠_아래1", (1.0, 0.95, 0.55, 1)),
        ("led_bottom_neg_dummy", "LED띠_아래2", (1.0, 0.95, 0.55, 1)),
    ],
    "4 스피커 모듈 (적도 225도)": [
        ("speaker_cup", "스피커컵_PETG (앞 보호판 1.2mm 포함)", (0.47, 0.55, 0.72, 1)),
        ("speaker_dummy", "스피커_FQ-074", (0.15, 0.15, 0.17, 1)),
        ("amp_dummy", "앰프_MAX98357A (컵 뒤 뚜껑)", (0.10, 0.30, 0.70, 1)),
    ],
    "5 무선 수신 (공 안, +X)": [
        ("coil_holder", "코일홀더_PETG", (0.55, 0.68, 0.82, 1)),
        ("coil_cap", "코일뒷판_PETG (기판 받침 포함)", (0.47, 0.55, 0.72, 1)),
        ("rx_coil_dummy", "수신코일_25mm", (0.85, 0.50, 0.20, 1)),
        ("rx_board_dummy", "수신기판_15x18", (0.15, 0.45, 0.28, 1)),
        ("ball_magnet_1", "정렬자석_공1", (0.62, 0.64, 0.68, 1)),
        ("ball_magnet_2", "정렬자석_공2", (0.62, 0.64, 0.68, 1)),
        ("ball_magnet_3", "정렬자석_공3", (0.62, 0.64, 0.68, 1)),
        ("ball_magnet_4", "정렬자석_공4", (0.62, 0.64, 0.68, 1)),
    ],
    "6 균형": [
        ("counterweight_dummy", "황동추 (자동 계산)", (0.85, 0.66, 0.20, 1)),
    ],
    "7 충전 받침대 (PETG 출력)": [
        ("dock_body", "받침대_몸체", (0.92, 0.92, 0.90, 0.85)),
        ("dock_bottom", "받침대_바닥판", (0.75, 0.75, 0.73, 1)),
        ("tx_coil_dummy", "송신코일 (실측 전 가정)", (0.85, 0.50, 0.20, 1)),
        ("tx_board_dummy", "송신기판 (실측 전 가정)", (0.15, 0.45, 0.28, 1)),
        ("dock_magnet_1", "정렬자석_받침대1", (0.62, 0.64, 0.68, 1)),
        ("dock_magnet_2", "정렬자석_받침대2", (0.62, 0.64, 0.68, 1)),
        ("dock_magnet_3", "정렬자석_받침대3", (0.62, 0.64, 0.68, 1)),
        ("dock_magnet_4", "정렬자석_받침대4", (0.62, 0.64, 0.68, 1)),
    ],
    "8 반구 잠금 (숨은 나사 3개)": [
        *[(f"screw_post_{i}", f"나사기둥{i}_PETG ({d}도, 아래 반구 칸)", (0.92, 0.18, 0.16, 1)) for i, d in ((1, 60), (2, 180), (3, 300))],
        *[(f"lock_screw_{i}", f"잠금나사{i}_M2x12 ({d}도)", (0.78, 0.79, 0.82, 1)) for i, d in ((1, 60), (2, 180), (3, 300))],
        *[(f"lock_washer_{i}", f"와셔{i}_5mm ({d}도)", (0.70, 0.71, 0.73, 1)) for i, d in ((1, 60), (2, 180), (3, 300))],
        *[(f"screw_plug_{i}", f"마개{i}_TPU ({d}도)", (0.10, 0.75, 0.70, 1)) for i, d in ((1, 60), (2, 180), (3, 300))],
    ],
}

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
scene.unit_settings.scale_length = 0.001
scene.unit_settings.length_unit = "MILLIMETERS"
listed = set()


def add(stl, label, color, coll):
    bpy.ops.wm.stl_import(filepath=str(EXPORT / f"{stl}.stl"))
    obj = bpy.context.object
    obj.name = f"{label} ({stl})"
    obj.color = color
    for c in obj.users_collection:
        c.objects.unlink(obj)
    coll.objects.link(obj)
    # Reference skin/liner volumes start hidden: the merged shells are what gets printed.
    if stl.startswith(("skin_", "liner_")):
        obj.hide_set(True)
        obj.hide_render = True


for group, items in GROUPS.items():
    coll = bpy.data.collections.new(group)
    scene.collection.children.link(coll)
    for stl, label, color in items:
        listed.add(stl)
        if (EXPORT / f"{stl}.stl").exists():
            add(stl, label, color, coll)
        else:
            print("MISSING", stl)
extra = sorted(p.stem for p in EXPORT.glob("*.stl") if p.stem not in listed)
if extra:
    coll = bpy.data.collections.new("9 기타")
    scene.collection.children.link(coll)
    for stl in extra:
        add(stl, stl, (0.9, 0.3, 0.6, 1), coll)
print("EXTRA", extra)
print("OBJECTS", len(bpy.data.objects))
OUT.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(OUT))
print("Saved", OUT)
