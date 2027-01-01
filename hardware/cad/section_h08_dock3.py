#!/usr/bin/env python3
"""Exact cross-sections of the coil area: now / new dock seat / new dock seat + new shell.
.venv-cad/bin/python hardware/cad/section_h08_dock3.py"""
import json
from pathlib import Path

import cadquery as cq
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
E = HERE.parent / "exports"
OUT = HERE.parent / "previews" / "H0.8_dock3"
K, W, TOP, BOT = 22, 60, -42.0, -58.5          # px/mm, width, z range in the dock frame
F = lambda s: ImageFont.truetype("/System/Library/Fonts/AppleSDGothicNeo.ttc", s, index=6)
WHITE, SEAT, HOLD, COPPER, FER, TXC, INK = "#bccad5", "#e3d6b4", "#8597a5", "#d9772b", "#343a40", "#7a5cc4", "#1d2429"


def tris(shape, ball):
    """Triangles of the cut face, as (right, up) in the dock frame."""
    slab = cq.Workplane("XY").box(300, .02, 300) if ball else cq.Workplane("XY").box(.02, 300, 300)
    out = []
    for s in shape.intersect(slab).vals():
        v, t = s.tessellate(.02, .1)
        for a in t:
            p = [v[i] for i in a]
            k = (lambda q: q.y) if ball else (lambda q: q.x)
            if max(map(k, p)) - min(map(k, p)) < 1e-6:
                out.append([(q.z, -q.x) if ball else (q.y, q.z) for q in p])
    return out


step = lambda f: cq.importers.importStep(str(E / f))
p = {n: json.loads((HERE / f"h08_dock{n}_parameters.json").read_text()) for n in (2, 3)}
under = -51.2
xc = lambda r, a, b: cq.Workplane("XY").add(cq.Solid.makeCylinder(r, b - a, cq.Vector(a, 0, 0), cq.Vector(1, 0, 0)))
zc = lambda r, a, b: cq.Workplane("XY").circle(r).extrude(b - a).translate((0, 0, a))


def tx(front, q):
    t, f = q["tx_coil_total_t_mm"], q["tx_ferrite_t_mm"]
    return [(zc(23.5, front - t, front - t + f), FER), (zc(20, front - t + f, front).cut(zc(11, -90, 0)), TXC)]


old = [(step("H0.8/shell_bottom.step"), WHITE), (step("H0.8/shell_top.step"), WHITE), (step("H0.8/coil_holder.step"), HOLD)]
new = [(step("H0.8_shell2/shell_bottom2.step"), WHITE), (step("H0.8_shell2/shell_top2.step"), WHITE), (step("H0.8_dock3/coil_holder2.step"), HOLD)]
rows = [("지금", 45.662, under, old, [(step("H0.8_dock2/dock2_seat.step"), SEAT)] + tx(under, p[2])),
        ("받침대 위판만 바꾸면", 45.662, p[3]["tx_front_z_mm"], old, [(step("H0.8_dock3/dock2_seat.step"), SEAT)] + tx(p[3]["tx_front_z_mm"], p[3])),
        ("위판 + 공 껍데기까지 바꾸면", 47.1, p[3]["tx_front_z_mm"], new, [(step("H0.8_dock3/dock2_seat.step"), SEAT)] + tx(p[3]["tx_front_z_mm"], p[3]))]
H = int((TOP - BOT)*K)
im = Image.new("RGB", (W*K + 60, 3*(H + 96) + 30), "white"); d = ImageDraw.Draw(im)
for i, (title, rx, front, ball, dock) in enumerate(rows):
    y0 = 20 + i*(H + 96)
    d.text((30, y0), title, font=F(40), fill=INK)
    gap = -front - rx
    d.text((30 + W*K, y0), f"코일 사이 {gap:.1f} mm", font=F(40), fill="#c02626" if i == 0 else "#17803d", anchor="ra")
    y0 += 60
    pane = Image.new("RGB", (W*K, H), "#f7f9fb"); g = ImageDraw.Draw(pane)
    P = lambda q: ((q[0] + W/2)*K, (TOP - q[1])*K)
    for shape, col, is_ball in [(s, c, True) for s, c in ball] + [(xc(12.5, rx - 2, rx), COPPER, True)] + [(s, c, False) for s, c in dock]:
        for t in tris(shape, is_ball):
            g.polygon([P(q) for q in t], fill=col, outline=col)
    xl = 15.5
    for z in (-rx, front):
        g.line([P((-xl, z)), P((xl, z))], fill="#c02626" if i == 0 else "#17803d", width=3)
    g.text(P((0, -rx + 1.0)), "공 안 코일", font=F(26), fill="white", anchor="mm")
    g.text(P((15.5, front - 1.0)), "송신 코일", font=F(26), fill="white", anchor="mm")
    g.text(P((0, -49.05)), "공 껍데기", font=F(26), fill=INK, anchor="mm")
    g.text(P((26, -48.2)), "받침대", font=F(26), fill=INK, anchor="mm")
    im.paste(pane, (30, y0)); d.rectangle((30, y0, 30 + W*K, y0 + H), outline="#c9d2da", width=2)
im.save(OUT / "코일_거리_비교.png")
