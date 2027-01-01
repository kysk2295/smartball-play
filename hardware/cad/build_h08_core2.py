#!/usr/bin/env python3
"""H0.8 core 2: cup, shelf and lid that go round parts that are already soldered together.
White PLA, no screws, no glue. Inside layout and outside size as the H0.8 core, for shell 3.

  cup    the three wire holes are slots open to the rim, so wires are laid in from above
  shelf  the wire openings are open to its edge
  lid    pressed in: 4 skirts with thin crush ribs; the ring in the upper shell keeps it down
Only the LED strip round the side is used, so the grooves for lid and floor strips are filled.
Frame: ball coordinates, +X = receiver coil, -X = USB. Units mm.
.venv-cad/bin/python hardware/cad/build_h08_core2.py"""
import json
import math
from pathlib import Path

import cadquery as cq

from build_h06_ball import build_core, span_box, zcyl
from build_h08_ball import load_params

HERE = Path(__file__).resolve().parent
EXP = HERE.parent / "exports"
OUT = EXP / "H0.8_core2"
SLOTS = {"led": (45, 4.4), "speaker": (225, 5.4), "coil": (16, 4.4)}     # azimuth, width
SLOT_Z = 1.4                                                               # just above the shelf
SKIRTS = ((66, 18), (120, 22), (247, 20), (325, 18))                       # azimuth, width in degrees
SKIRT_R, SKIRT_T, SKIRT_H, CRUSH = 20.35, 1.6, 4.0, 0.12
TUBE_D = 3.5                                                               # thickest shrink tube to pass

vol = lambda s: sum(v.Volume() for v in s.vals())
over = lambda a, b: round(vol(a.intersect(b)), 3)
turn = lambda s, a: s.rotate((0, 0, 0), (0, 0, 1), a)
ring = lambda r0, r1, z0, z1: zcyl(r1, z0, z1).cut(zcyl(r0, z0 - 1, z1 + 1))


def sector(a, w, z0, z1):
    pts = [(0, 0)] + [(60*math.cos(math.radians(a - w/2 + w*i/4)), 60*math.sin(math.radians(a - w/2 + w*i/4))) for i in range(5)]
    return cq.Workplane("XY").polyline(pts).close().extrude(z1 - z0).translate((0, 0, z0))


def main():
    p = load_params(HERE / "h08_ball_parameters.json")
    parts, g = build_core(p)
    ri, ro, lid_bot, top, zb = g["ri"], g["ro"], g["lid_bot"], g["hc"]/2, g["zb"]
    shelf_top = g["shelf_top"]
    shelf_bot = shelf_top - p["shelf_disc_mm"]

    base = parts["base"].union(zcyl(ri + .5, zb, zb + p["core_floor_mm"]))           # floor grooves and holes filled
    for x, y in g["bosses"]:                                                        # screw pilots filled
        base = base.union(zcyl(1.2, 0, lid_bot, x, y))
    sz, sdp = p["side_strip_z"], p["side_strip_mm"][1]
    base = base.union(ring(ri, ro - sdp, sz - 3, sz + 3).intersect(sector(45, 14, sz - 3, sz + 3)))   # old LED hole
    cone = (cq.Workplane("XZ").polyline([(ri + .1, shelf_bot - 3.1), (ri - 1.5, shelf_bot - 1.5), (ri + .1, shelf_bot - 1.5)])
            .close().revolve(360, (0, 0, 0), (0, 1, 0)))
    base = base.union(cone)                                                          # ledge prints without support
    jx, jy = p["jst_xy"]
    sx, sy = p["led_switch_xy"]
    ups = {"battery lead": (jx, -17.6), "hub to XIAO": (sx + 0, 16.0),
           "wires 1, 2": (17.4*math.cos(math.radians(45)), 17.4*math.sin(math.radians(45)))}
    for n, (x, y) in ups.items():                                                    # ledge open where wires come up
        if n != "hub to XIAO":
            base = base.cut(zcyl(2.4, shelf_bot - 3.2, shelf_bot + .5, x, y))
    for a, w in SLOTS.values():
        s = span_box(ri - 2, ro + 2, -w/2, w/2, SLOT_Z, lid_bot + 1)
        mouth = (cq.Workplane("YZ").polyline([(-w/2 - 1.2, lid_bot + .01), (w/2 + 1.2, lid_bot + .01), (w/2, lid_bot - 1.2), (-w/2, lid_bot - 1.2)])
                 .close().extrude(6).translate((ri - 2, 0, 0)))
        base = base.cut(turn(s.union(mouth), a))
    base = base.cut(turn(span_box(ro - 1.2, ro + 1, -4, 4, lid_bot - 1, lid_bot + 1), 95))   # fingernail notch

    shelf = zcyl(ri - .3, shelf_bot, shelf_top)
    for x, y in g["bosses"]:
        shelf = shelf.cut(zcyl(p["core_boss_radius_mm"] + .4, shelf_bot - 1, shelf_top + 1, x, y))
    shelf = shelf.cut(zcyl(3.5, shelf_bot - 1, shelf_top + 1, jx, jy)).cut(span_box(jx - 2.2, jx + 2.2, -30, jy, shelf_bot - 1, shelf_top + 1))
    shelf = shelf.cut(zcyl(2.6, shelf_bot - 1, shelf_top + 1, sx, sy + 1)).cut(span_box(sx - 2.2, sx + 2.2, sy, 30, shelf_bot - 1, shelf_top + 1))
    shelf = shelf.cut(turn(span_box(15.3, 30, -2.2, 2.2, shelf_bot - 1, shelf_top + 1), 45))  # wires 1, 2 come up here

    lid = parts["lid"].union(zcyl(ro, lid_bot, top))
    for a, w in SKIRTS:
        lid = lid.union(ring(SKIRT_R - SKIRT_T, SKIRT_R, lid_bot - SKIRT_H, lid_bot + .01).intersect(sector(a, w, 0, 20)))
    key = ring(SKIRT_R - SKIRT_T, SKIRT_R, lid_bot - 1.4, lid_bot + .01).intersect(sector(180, 24, 0, 20))
    lid = lid.union(key)                                                             # only fits one way round
    crush = None
    for a, w in SKIRTS:
        for s in (-.3, .3):
            r = ri + CRUSH - .6
            b = a + s*w
            c = zcyl(.6, lid_bot - SKIRT_H + .8, lid_bot, r*math.cos(math.radians(b)), r*math.sin(math.radians(b)))
            crush = c if crush is None else crush.union(c)
    lid = lid.union(crush)
    lid = lid.cut(cq.Workplane("XY").polyline([(21, 0), (10, 2.6), (10, -2.6)]).close().extrude(1).translate((0, 0, top - .5)))

    # --- checks, in assembly order ---
    bad = {}

    def note(k, v):
        if v > .02:
            bad[k] = v
    box = lambda x, y, z, dx, dy, dz: span_box(x - dx/2, x + dx/2, y - dy/2, y + dy/2, z - dz/2, z + dz/2)
    # Real parts as fitted (positions of the inball3d guide).
    real = {"battery": parts["battery_dummy"], "power hub": box(0, 14.1, -8.6, 13.6, 6, 2.6),
            "XIAO": box(-4.5, 0, 2.5, 21, 17.8, 1.2).union(box(-4.5, 0, 1.4, 20, 16, 1)).union(box(-1.4, 0, 3.9, 11.5, 12, 1.7)).union(box(-12.8, 0, 4.7, 7.4, 8.9, 3.2)),
            "battery connector": box(5.8, -14, 3.1, 8.4, 6.6, 4.4), "motor": parts["motor_dummy"],
            "haptic board": box(-5, 0, 10, 17.8, 15.2, 1.6).union(box(-5, 0, 8.7, 3.4, 3.4, 1))}
    low, high = ("battery", "power hub"), ("XIAO", "battery connector", "motor")
    for n in low:
        for dz in (0, 6, 14, 24):
            note(f"1 {n} down {dz}", over(real[n].translate((0, 0, dz)), base))
    for dz in (0, 1, 4, 10, 16):
        note(f"2 shelf down {dz}", over(shelf.translate((0, 0, dz)), base))
    for n in low:
        note(f"2 shelf / {n}", over(shelf, real[n]))
    for n in high:
        for dz in (0, 6, 14):
            note(f"3 {n} down {dz}", over(real[n].translate((0, 0, dz)), base.union(shelf)))
    tubes = {}
    for n, (a, w) in SLOTS.items():                 # thick shrink tubes laid in from above, one on another
        for k in range(2):
            t = turn(cq.Workplane("XY").add(cq.Solid.makeCylinder(TUBE_D/2, 12, cq.Vector(17.5, 0, SLOT_Z + TUBE_D/2 + .05 + k*TUBE_D), cq.Vector(1, 0, 0))), a)
            tubes[f"{n}{k}"] = t
            for dz in (0, 3, 6, 12):
                note(f"4 tube {n}{k} down {dz}", over(t.translate((0, 0, dz)), base))
            note(f"4 tube {n}{k} / shelf", over(t, shelf))
    for n, (x, y) in ups.items():
        note(f"4 {n} past the shelf", over(zcyl(TUBE_D/2, shelf_bot - 3, shelf_top + 3, x, y), base.union(shelf)))
    smooth = lid.cut(crush.cut(zcyl(SKIRT_R, 0, 20)))
    for dz in (0, 1, 2, 3, 5, 9):
        note(f"5 lid down {dz}", over(smooth.translate((0, 0, dz)), base.union(shelf)))
    for n in high + ("haptic board",):
        note(f"5 lid / {n}", over(lid, real[n]))
    for n, t in tubes.items():
        note(f"5 lid / tube {n}", over(lid, t))
    wrong = min(over(turn(smooth, a), base) for a in (90, 180, 270))
    sh = {n: cq.importers.importStep(str(EXP / "H0.8_shell3" / f"shell_{n}3.step")) for n in ("bottom", "top")}
    core = {"base": base, "lid": lid, "shelf": shelf}
    for n, s in core.items():
        for dz in (0, 4, 12, 24):
            note(f"6 {n} into shell {dz}", over(s.translate((0, 0, dz)), sh["bottom"]))
        for d in (0, 10, 20):
            note(f"7 {n} / upper shell turned {d}", over(s, turn(sh["top"], d)))
    report = {"problems_mm3": bad, "slots": {n: {"azimuth": a, "width_mm": w} for n, (a, w) in SLOTS.items()},
              "slot_depth_from_rim_mm": round(lid_bot - SLOT_Z, 2), "largest_tube_checked_mm": TUBE_D,
              "crush_interference_mm3": over(lid, base), "wrong_way_round_overlap_mm3": wrong,
              "volume_cm3": {n: round(vol(s)/1000, 1) for n, s in core.items()},
              "solids": {n: len(s.solids().vals()) for n, s in core.items()}, "valid": {n: s.val().isValid() for n, s in core.items()}}
    print(json.dumps(report, indent=1))
    for d in ("print_stl", "preview_only"):
        (OUT / d).mkdir(parents=True, exist_ok=True)
    for n, s in core.items():
        cq.exporters.export(s, str(OUT / f"core2_{n}.step"))
        cq.exporters.export(s, str(OUT / "preview_only" / f"{n}.stl"), tolerance=.03, angularTolerance=.08)
        f = s.rotate((0, 0, 0), (1, 0, 0), 180) if n == "lid" else s
        cq.exporters.export(f.translate((0, 0, -f.val().BoundingBox().zmin)), str(OUT / "print_stl" / f"core2_{n}.stl"), tolerance=.03, angularTolerance=.08)
    for n, q in {**real, "led strip": parts["led_ring_dummy"]}.items():
        cq.exporters.export(q, str(OUT / "preview_only" / f"part_{n.replace(' ', '_')}.stl"), tolerance=.05, angularTolerance=.1)
    (OUT / "validation.json").write_text(json.dumps(report, indent=2) + "\n")
    if bad or wrong < 1 or set(report["solids"].values()) != {1} or not all(report["valid"].values()):
        raise SystemExit("PROBLEMS")


if __name__ == "__main__":
    main()
