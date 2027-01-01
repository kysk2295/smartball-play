#!/usr/bin/env python3
"""Three closing steps with labels. compose_h08_shell3_sheet.py <folder with 1.png 2.png 3.png>"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
SRC = Path(sys.argv[1]); OUT = Path(__file__).resolve().parent.parent/"previews"/"H0.8_shell3"/"돌려_닫기.png"
F = lambda s, i=6: ImageFont.truetype("/System/Library/Fonts/AppleSDGothicNeo.ttc", s, index=i)
T = [("1. 점을 아래 선에 맞춰 내리기", "부품은 모두 아래쪽에 담겨 있음"), ("2. 위쪽을 시계 방향으로", "위에서 볼 때, 약 17 mm"), ("3. 두 선이 만나면 끝", "딸깍 걸리는 느낌")]
im = Image.new("RGB", (3*640 + 80, 830), "white"); d = ImageDraw.Draw(im)
for i, (a, b) in enumerate(T):
    x = 20 + i*660
    im.paste(Image.open(SRC/f"{i+1}.png").convert("RGB").resize((640, 640)), (x, 150))
    d.text((x, 22), a, font=F(42), fill="#1d2429"); d.text((x, 84), b, font=F(32, 0), fill="#4a5560")
im.save(OUT); print(OUT)
