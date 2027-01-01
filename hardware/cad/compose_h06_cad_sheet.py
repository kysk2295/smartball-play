#!/usr/bin/env python3
"""Compose exact H0.6 CAD renders into a Korean review sheet."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
PARTS = ROOT / "previews" / "H0.6" / "cad_sheet_parts"
OUT = ROOT / "previews" / "H0.6" / "H0.6_current_CAD_structure.png"
FONT = "/System/Library/Fonts/AppleSDGothicNeo.ttc"


def font(size, bold=False):
    # AppleSDGothicNeo TTC index 0 renders Korean reliably; weight is simulated below.
    return ImageFont.truetype(FONT, size, index=0)


def text(draw, xy, value, size, fill, anchor=None, bold=False):
    f = font(size, bold)
    draw.text(xy, value, font=f, fill=fill, anchor=anchor, stroke_width=1 if bold else 0,
              stroke_fill=fill)


W, H = 2400, 1500
navy, blue, ink, muted = "#12365A", "#287AC1", "#19324A", "#63788E"
canvas = Image.new("RGB", (W, H), "#F7FAFD")
draw = ImageDraw.Draw(canvas)

draw.rounded_rectangle((45, 35, 2355, 150), radius=32, fill=navy)
text(draw, (85, 91), "SMARTBALL H0.6 · 현재 CAD 구조", 48, "white", anchor="lm", bold=True)
text(draw, (2305, 91), "실제 STEP/STL 형상 기준", 28, "#DDEBFA", anchor="rm")

titles = ["제품 외관", "분해 구조", "내부 단면"]
files = ["01_product.png", "02_exploded.png", "03_section.png"]
lefts = [45, 830, 1615]
for x, title, filename in zip(lefts, titles, files):
    draw.rounded_rectangle((x, 190, x + 740, 1060), radius=24, fill="white", outline="#CAD9E7", width=3)
    draw.rounded_rectangle((x + 22, 210, x + 260, 266), radius=24, fill=navy)
    text(draw, (x + 141, 238), title, 28, "white", anchor="mm", bold=True)
    im = Image.open(PARTS / filename).convert("RGB")
    im.thumbnail((700, 750), Image.Resampling.LANCZOS)
    canvas.paste(im, (x + (740 - im.width)//2, 285 + (730 - im.height)//2))

# Exact design callouts; no generated or inferred geometry.
callouts = [
    (70, 1100, "외피·완충", "유백색 TPU 외피 4mm · 코일부 2mm\n투명 저밀도 TPU 격자\n중앙 코어 최소 완충 20.1mm"),
    (650, 1100, "전자 코어", "PETG 원통 코어 Ø46×23.8mm\nXIAO nRF52840 Sense\n702030 배터리 · 모터 · 구동기판"),
    (1230, 1100, "빛·소리", "둘레 LED 약 12개 + 위·아래 12개\n총 약 24개 RGB LED\n스피커 16×4.5mm + 앰프"),
    (1810, 1100, "충전·규격", "25mm 무선 수신 코일 + 정렬 자석 4개\n외부 USB-C 구멍 없음\n지름 100mm · 예상 약 158g"),
]
for x, y, head, body in callouts:
    draw.rounded_rectangle((x, y, x + 520, y + 310), radius=22, fill="#EAF3FB")
    text(draw, (x + 28, y + 38), head, 29, navy, bold=True)
    yy = y + 98
    for line in body.splitlines():
        text(draw, (x + 28, yy), line, 23, ink)
        yy += 54

draw.line((45, 1455, 2355, 1455), fill="#A9BED2", width=2)
text(draw, (60, 1478), "주의: 무전원 배치 설계안. 실제 TPU 경도·채움·광확산·충격 내구성은 시편과 낙하 시험으로 검증 필요.",
     20, muted, anchor="lm")

OUT.parent.mkdir(parents=True, exist_ok=True)
canvas.save(OUT, quality=95)
print(OUT)
