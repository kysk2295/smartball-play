#!/usr/bin/env python3
"""Labelled pictures of core 2. compose_h08_core2_sheet.py <folder with 1.png .. 5.png>"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
SRC = Path(sys.argv[1]); OUT = Path(__file__).resolve().parent.parent/"previews"/"H0.8_core2"; OUT.mkdir(parents=True, exist_ok=True)
F = lambda s, i=6: ImageFont.truetype("/System/Library/Fonts/AppleSDGothicNeo.ttc", s, index=i)
INK, SUB = "#1d2429", "#4a5560"
T = [("1. 배터리와 모음판 넣기", "선은 통 윗변 밖으로 넘겨 두기"), ("2. 선반 내리기", "트인 홈에 선을 옆으로 끼우며"),
     ("3. 위층 부품, 선 눕히기", "선은 위에서 홈 세 곳에 넣기"), ("4. 뚜껑 눌러 끼우기", "세모가 코일 쪽을 보게")]
im = Image.new("RGB", (2*760 + 60, 2*920 + 20), "white"); d = ImageDraw.Draw(im)
for i, (a, b) in enumerate(T):
    x, y = 20 + (i % 2)*780, 10 + (i//2)*920
    d.text((x, y + 8), a, font=F(46), fill=INK); d.text((x, y + 72), b, font=F(36, 0), fill=SUB)
    im.paste(Image.open(SRC/f"{i+1}.png").convert("RGB"), (x, y + 135))
im.save(OUT/"조립_순서.png")
im = Image.new("RGB", (800, 990), "white"); d = ImageDraw.Draw(im)
d.text((20, 18), "헌 하우징에서 자르는 곳", font=F(46), fill=INK)
d.text((20, 82), "빨간 선 세 곳, 윗변에서 구멍까지", font=F(36, 0), fill=SUB)
d.text((20, 926), "배터리를 먼저 뺀 다음에 자르기", font=F(36), fill="#b32020")
im.paste(Image.open(SRC/"5.png").convert("RGB"), (20, 145)); im.save(OUT/"헌_하우징_자르는_곳.png")
print(*OUT.iterdir(), sep="\n")
