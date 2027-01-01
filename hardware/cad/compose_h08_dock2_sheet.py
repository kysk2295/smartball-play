#!/usr/bin/env python3
"""Labelled overview sheet for dock 2 (from the rendered previews)."""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

P = Path(__file__).resolve().parents[1] / "previews" / "H0.8_dock2"
F = "/System/Library/Fonts/AppleSDGothicNeo.ttc"
B, R = (lambda s: ImageFont.truetype(F, s, index=6)), (lambda s: ImageFont.truetype(F, s, index=0))
INK, BLUE, ORG = (22, 28, 36), (16, 92, 176), (205, 74, 16)
W, PW, PH = 2000, 980, 702
sheet = Image.new("RGB", (W, 1660), "white")
d = ImageDraw.Draw(sheet)


def panel(img, x, y, title):
    im = Image.open(P / img).convert("RGB").resize((PW, PH), Image.LANCZOS)
    sheet.paste(im, (x, y))
    d.text((x + 6, y - 50), title, font=B(34), fill=INK)


def tag(text, box, target=None, color=BLUE):
    w = d.textlength(text, font=B(25))
    x, y = box
    if target:
        sx = min(max(target[0], x), x + w + 24); sy = y if target[1] < y else y + 42
        d.line([(sx, sy), target], fill=color, width=4)
        d.ellipse([target[0] - 7, target[1] - 7, target[0] + 7, target[1] + 7], fill=color)
    d.rounded_rectangle([x, y, x + w + 24, y + 42], 7, fill=color)
    d.text((x + 12, y + 6), text, font=B(25), fill="white")


s = PW/1200
panel("5_exploded.png", 10, 60, "1. 세 조각과 코일이 들어가는 차례")
o = lambda x, y: (10 + int(x*s), 60 + int(y*s))
tag("위판: 공이 앉는 곳", o(20, 30), o(345, 120))
tag("송신 코일 (직선 쪽이 USB 쪽)", o(640, 300), o(735, 440))
tag("기판", o(890, 520), o(680, 640))
tag("멈춤 조각 (기판 뒤)", o(20, 560), o(540, 612))
tag("아래판", o(60, 780), o(400, 740))
tag("5핀 구멍", o(900, 780), o(745, 735))
panel("3_base_with_coil.png", 1010, 60, "2. 코일을 넣은 모습")
o = lambda x, y: (1010 + int(x*s), 60 + int(y*s))
tag("스프링 팔 4개가 코일을 가운데로 밉니다", o(20, 770), o(458, 600))
tag("넘어가는 선은 USB 반대쪽", o(20, 30), o(495, 225))
tag("환기 틈", o(1000, 200), o(958, 325))
panel("6_section.png", 10, 850, "3. 반으로 자른 모습")
o = lambda x, y: (10 + int(x*s), 850 + int(y*s))
tag("공 안 수신 코일", o(440, 200), o(600, 410))
tag("송신 코일", o(20, 740), o(385, 515))
tag("코일 사이 5.5 mm (전에는 6.0 mm)", o(470, 740), o(690, 475), ORG)
tag("선 자리 홈", o(20, 150), o(300, 492))

x0, y0 = 1010, 850
d.text((x0 + 6, y0 - 50), "4. 출력 전에 자로 재 주세요", font=B(34), fill=INK)
d.rounded_rectangle([x0, y0, x0 + PW, y0 + PH], 12, fill=(240, 244, 248))


def dim(a, b, text, at):
    d.line([a, b], fill=ORG, width=4)
    v = a[0] == b[0]
    for q in (a, b):
        d.line([(q[0] - 12, q[1]), (q[0] + 12, q[1])] if v else [(q[0], q[1] - 12), (q[0], q[1] + 12)], fill=ORG, width=4)
    d.text(at, text, font=B(28), fill=ORG)


cx, cy, r = x0 + 250, y0 + 235, 150
d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(40, 45, 52))
d.rectangle([cx + 126, cy - r, cx + r + 2, cy + r], fill=(240, 244, 248))
d.ellipse([cx - 127, cy - 127, cx + 127, cy + 127], fill=(214, 208, 232))
d.ellipse([cx - 70, cy - 70, cx + 70, cy + 70], fill=(40, 45, 52))
d.ellipse([cx - 16, cy - 16, cx + 16, cy + 16], fill=(240, 244, 248))
d.text((cx + 142, cy - 20), "잘린 쪽", font=R(24), fill=INK)
dim((x0 + 65, cy - r), (x0 + 65, cy + r), "① 검은 판 지름 (지금 47)", (x0 + 40, cy + r + 18))
sx, sy = x0 + 580, y0 + 190
d.rectangle([sx, sy + 32, sx + 300, sy + 56], fill=(40, 45, 52)); d.rectangle([sx + 24, sy, sx + 276, sy + 32], fill=(214, 208, 232))
dim((sx + 335, sy), (sx + 335, sy + 56), "② 검은 판 + 흰 선 두께 (지금 3.5)", (sx - 40, sy + 84))
bx, by = x0 + 90, y0 + 490
d.rectangle([bx, by, bx + 520, by + 130], fill=(30, 122, 78)); d.rectangle([bx - 8, by + 28, bx + 62, by + 102], fill=(196, 202, 210))
dim((bx, by + 158), (bx + 520, by + 158), "③ 초록 기판 길이 (지금 46)", (bx + 90, by + 168))
dim((bx + 555, by), (bx + 555, by + 130), "④ 기판 폭 (지금 13)", (bx + 580, by + 46))

d.text((16, 1580), "치수 단위는 mm. 코일 지름 44.8~50, 기판 길이 40~52, 기판 폭 14.5 이하면 이 모양 그대로 들어갑니다. 두께는 0.5 넘게 다르면 다시 맞춥니다.",
       font=R(28), fill=INK)
sheet.save(P / "받침대2_한눈에.png")
