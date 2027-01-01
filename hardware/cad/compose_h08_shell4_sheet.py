#!/usr/bin/env python3
"""Labelled picture of the flat charging spot. compose_h08_shell4_sheet.py <folder with a.png b.png c.png>"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
SRC = Path(sys.argv[1]); OUT = Path(__file__).resolve().parent.parent/"previews"/"H0.8_shell4"/"평평한_충전면.png"; OUT.parent.mkdir(parents=True, exist_ok=True)
F = lambda s, i=6: ImageFont.truetype("/System/Library/Fonts/AppleSDGothicNeo.ttc", s, index=i)
INK, SUB = "#1d2429", "#4a5560"
im = Image.new("RGB", (1600, 2130), "white"); d = ImageDraw.Draw(im)
d.text((20, 14), "공 바닥을 평평하게, 코일은 바로 그 안쪽에", font=F(50), fill=INK)
b = Image.open(SRC/"b.png").convert("RGB"); im.paste(b, (20, 95))
px = 1100/52                                            # pixels per mm; picture centre is z -46.5
y = lambda z: 95 + 450 - (z + 46.5)*px
L = [(-39.8, "수신 기판", SUB), (-42.6, "코일 누르개", "#2f7d4f"), (-44.3, "폼 1 mm", "#8a6a00"), (-46.0, "수신 코일 (구리가 아래)", "#b3560f"),
     (-47.4, "공 바닥 벽 1.2 mm", "#2c6496"), (-49.9, "송신 코일 (흰 선)", "#6a4bb0"), (-51.8, "검은 판", SUB)]
ty = [150, 255, 345, 435, 525, 640, 740]
XE = {-39.8: 24.5, -42.6: 12.5, -44.3: 11.5, -46.0: 11.5, -47.4: 12, -49.9: 19.5, -51.8: 17}
XE[-39.8] = 10
for (z, t, c), v in zip(L, ty):
    x0 = 20 + 550 + XE[z]*px
    d.line((x0, y(z), 1112, v + 20, 1140, v + 20), fill="white", width=9); d.line((x0, y(z), 1112, v + 20, 1140, v + 20), fill=c, width=4)
    d.ellipse((x0 - 7, y(z) - 7, x0 + 7, y(z) + 7), fill=c, outline="white", width=2); d.text((1150, v - 2), t, font=F(36), fill=c)
d.text((1150, 850), "코일 사이 2.5 mm (계산)", font=F(36), fill=INK); d.text((1150, 902), "종이 약 25장 거리", font=F(34, 0), fill=SUB)
d.text((20, 1030), "받침대에 올린 모습", font=F(46), fill=INK); d.text((820, 1030), "코일 넣는 순서", font=F(46), fill=INK)
im.paste(Image.open(SRC/"a.png").convert("RGB"), (20, 1105))
c = Image.open(SRC/"c.png").convert("RGB"); im.paste(c, (820, 1105))
im.save(OUT); print(OUT)
