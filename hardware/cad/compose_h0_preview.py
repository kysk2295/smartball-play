#!/usr/bin/env python3
"""Place CAD renders on a labelled review sheet (Pillow installed with CadQuery)."""
from pathlib import Path
import json
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "previews" / "H0.1"
FONT = "/System/Library/Fonts/AppleSDGothicNeo.ttc"
report = json.loads((ROOT / "exports/H0.1/validation.json").read_text())
canvas = Image.new("RGB", (1800, 1320), "#F3F6FA")
draw = ImageDraw.Draw(canvas)


def text(x, y, value, size, color="#172C43"):
    draw.text((x, y), value, fill=color, font=ImageFont.truetype(FONT, size))


text(70, 45, "SMARTBALL  /  H0.1", 29, "#536E89")
text(67, 93, "공 안에 들어갈 첫 케이스", 64)
text(70, 177, "무전원 배치 검토 · 실제 CAD에서 만든 분해도 · 실측 전 임시 치수", 30, "#536E89")
for i, layout in enumerate(report["layouts"]):
    x = 60 + i * 870
    draw.rounded_rectangle((x, 257, x + 810, 1150), radius=24, fill="white")
    title = "A  나란히 배치" if i == 0 else "B  위아래 배치"
    text(x + 28, 279, title, 35)
    dims = " × ".join(f"{v:g}" for v in layout["case_outer_mm"])
    text(x + 28, 330, f"닫았을 때 {dims} mm", 28, "#536E89")
    render = Image.open(OUT / f'{layout["layout"]}_exploded.png').convert("RGB")
    render = render.resize((780, 780), Image.Resampling.LANCZOS)
    canvas.paste(render, (x + 15, 370))
draw.rounded_rectangle((76, 1200, 102, 1226), radius=4, fill="#30A77E")
text(119, 1195, "보드 공간 더미", 29)
draw.rounded_rectangle((403, 1200, 429, 1226), radius=4, fill="#E89B48")
text(446, 1195, "배터리 공간 더미 — 구매 부품 미선정", 29)
text(76, 1250, "케이스·덮개·분리 선반의 구조 검토용입니다. 외피·완충재·배선·실물 고정은 다음 설계에 반영합니다.", 25, "#536E89")
canvas.save(OUT / "SmartBall_H0.1_overview.png")
print(OUT / "SmartBall_H0.1_overview.png")
