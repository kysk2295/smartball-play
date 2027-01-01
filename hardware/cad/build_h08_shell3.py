#!/usr/bin/env python3
"""H0.8 shell 3: the two halves close with a 20 degree twist instead of 3 screws.
Translucent PETG, Bambu A1. Core, speaker cup and coil cap stay; coil_holder2 as in shell 2.

Why it can turn now: everything (core, coil holder, speaker, boards) sits in the lower half
only. The upper half has no ribs or tubes, just the dome, a hold-down ring that is round
about Z, a speaker pad and a ledge. Every cut-out in it is swept over the twist angle.

  lower half: raised lip with 5 lugs on its outside + 2 spring fingers with a bump (click)
  upper half: ledge under the lugs, with 5 gaps (unequal spacing: goes on in one position)

Frame: ball coordinates of H0.8 (+X = receiver coil, seam at Z=0), upper half drawn closed.
Seen from above it goes on turned +TWIST (anticlockwise) and closes clockwise.
.venv-cad/bin/python hardware/cad/build_h08_shell3.py"""
import json
import math
from pathlib import Path

import cadquery as cq

import build_h03w_wireless as h3w
from build_h06_ball import build_speaker_module, span_box, zcyl
from build_h08_ball import load_params

HERE = Path(__file__).resolve().parent
EXP = HERE.parent / "exports"
BALL = EXP / "H0.8"
OUT = EXP / "H0.8_shell3"

R, WALL = 50.0, 2.0
TWIST = 20.0
LUGS, LUG_W = (60, 122, 188, 256, 298), 14.0          # azimuth of each lug, width in degrees
LIP_IN, LIP_OUT, LIP_H = 42.3, 44.8, 6.0
LEDGE_IN, LUG_OUT = 45.1, 47.2
LEDGE_Z, LUG_Z = 3.55, 3.6                              # closed: 0.05 mm between ledge and lug
RISE = 0.6                                              # the ledge climbs this much per TWIST
SLOPE = RISE/(46.2*math.radians(TWIST))
CLICKS = (90, 153)                                      # bumps on spring fingers
FINGER_T, BUMP_R, BUMP_OUT = 1.6, 1.2, 45.6
COIL_FRONT, COIL_R, COIL_T = 46.9, 12.5, 2.0
SPK_AZ, SPK_HALF = 225, 9.5
RIBS = (30, 160, 280)
MARK = 90                                               # line marks on the outside

sphere = lambda r: cq.Workplane("XY").sphere(r)
step = lambda n: cq.importers.importStep(str(BALL / f"{n}.step"))
vol = lambda s: sum(v.Volume() for v in s.vals())
over = lambda a, b: round(vol(a.intersect(b)), 3)
turn = lambda s, a: s.rotate((0, 0, 0), (0, 0, 1), a)


def ring(r0, r1, z0, z1):
    return cq.Workplane("XY").circle(r1).circle(r0).extrude(z1 - z0).translate((0, 0, z0))


def sector(a0, a1, z0, z1, r=60.0):
    """Wedge from azimuth a0 to a1 (less than 180 degrees)."""
    n = max(2, int((a1 - a0)/20) + 1)
    pts = [(0, 0)] + [(1.3*r*math.cos(math.radians(a0 + (a1 - a0)*i/n)), 1.3*r*math.sin(math.radians(a0 + (a1 - a0)*i/n)))
                      for i in range(n + 1)]
    return cq.Workplane("XY").polyline(pts).close().extrude(z1 - z0).translate((0, 0, z0))


def slope(az, z, up):
    """Half space above (or below) the lug / ledge plane that climbs towards +azimuth."""
    b = cq.Workplane("XY").box(30, 70, 20, centered=(True, True, False))
    b = b if up else b.translate((0, 0, -20))
    b = b.rotate((0, 0, 0), (1, 0, 0), math.degrees(math.atan(SLOPE)))
    return turn(b.translate((46.2, 0, z)), az)


def polar_cyl(r, z0, z1, rho, az):
    return zcyl(r, z0, z1, rho*math.cos(math.radians(az)), rho*math.sin(math.radians(az)))


def marks(p):
    mr, mw, md = p["orientation_mark_mm"]
    r0, r1 = mr - mw/2, mr + mw/2
    x_in = -math.sqrt((R - md)**2 - r1**2)
    return (cq.Workplane("XY").moveTo(-R - 1, r0).lineTo(x_in, r0).lineTo(x_in, r1)
            .lineTo(-R - 1, r1).close().revolve(360, (0, 0, 0), (1, 0, 0)))


def build_lower(p, bay=None):
    """bay: edits the H0.8 half first (shell 4 clears the old coil seat); the lip then runs all round."""
    s = step("shell_bottom").cut(span_box(-60, 60, -60, 60, 0, 20))
    for a in (60, 180, 300):                            # screw columns go
        s = s.cut(polar_cyl(5.02, -60, 1, 33, a).intersect(sphere(R - WALL)))
    if bay:
        s = bay(s, p)
    coil_in = h3w.x_cylinder(23.0, 38.9, 48.0).union(span_box(38.9, 60, -23.0, 23.0, 0, 12))
    spk_in = turn(h3w.x_cylinder(SPK_HALF, 30, 46.0).union(span_box(30, 60, -SPK_HALF - .1, SPK_HALF + .1, 0, 12)), SPK_AZ)
    collar = ring(43.2, 48.4, -4, 0).union(ring(LIP_IN, LIP_OUT, -0.5, LIP_H)).intersect(sphere(49))
    for a in RIBS:                                      # ribs go on up to the lip height, beside the core
        collar = collar.union(turn(span_box(20, 43, -1, 1, -0.5, LIP_H), a).intersect(ring(24.1, 43, -1, LIP_H + 1)))
    lugs = None
    for a in LUGS:
        prof = (cq.Workplane("XZ").polyline([(LIP_OUT - .3, 3.0), (LUG_OUT, 3.0), (LUG_OUT, LIP_H - .5),
                                             (LUG_OUT - .5, LIP_H), (LIP_OUT - .3, LIP_H)]).close().revolve(LUG_W, (0, 0, 0), (0, 1, 0)))
        lug = turn(prof, a - LUG_W/2).cut(slope(a, LUG_Z, False))
        lugs = lug if lugs is None else lugs.union(lug)
    # The two boards slide down past the lip: amp beside the 280 rib, LED switch beside the 160 rib.
    collar = collar.cut(turn(span_box(40, 43.2, -14.5, -1, -5, LIP_H + 1), 280)).cut(turn(span_box(40, 42.9, -8, -1, -5, LIP_H + 1), 160))
    s = s.union((collar if bay else collar.cut(coil_in)).cut(spk_in)).union(lugs)
    fingers = None
    for a in CLICKS:
        root, tip = a - 14, a + 2
        s = s.cut(ring(LIP_IN - 1, LIP_OUT + .25, -4.1, 1.2).intersect(sector(root, tip + 1.6, -5, 1.2)))
        s = s.cut(ring(LIP_IN - 1, LIP_OUT - FINGER_T, 0, LIP_H + 1).intersect(sector(root, tip + 1.6, -1, LIP_H + 1)))
        s = s.cut(ring(LIP_IN - 1, LIP_OUT + .25, 0, LIP_H + 1).intersect(sector(tip, tip + 1.6, -1, LIP_H + 1)))
        bump = polar_cyl(BUMP_R, 1.2, LIP_H, BUMP_OUT - BUMP_R, a).cut(ring(0, LIP_OUT - .4, -1, LIP_H + 1).union(zcyl(LIP_OUT - .4, -1, LIP_H + 1)))
        bump = bump.intersect(cq.Workplane("XY").circle(BUMP_OUT + .1).extrude(LIP_H - .6).faces(">Z").workplane()
                              .circle(BUMP_OUT + .1).workplane(offset=.6).circle(BUMP_OUT - .6).loft(combine=True))
        s = s.union(bump)
        f = ring(LIP_OUT - FINGER_T - .1, BUMP_OUT + .2, 1.1, LIP_H + 1).intersect(sector(root + 1, tip + .5, 1, LIP_H + 1))
        fingers = f if fingers is None else fingers.union(f)
    if not bay:
        s = s.cut(h3w.x_cylinder(COIL_R + .7, 43, COIL_FRONT + .1)).cut(marks(p))
    s = s.cut(turn(span_box(R - .5, R + 2, -.6, .6, -6, 1), MARK))
    return s, fingers


def build_upper(p, grille, side_coil=True, ring_z=14.8, ledge_z=LEDGE_Z, ledge_in=LEDGE_IN, hump=None):
    """hump (shell 6): radius of a small click just before closed; the spring bumps run free until there."""
    s = sphere(R).cut(sphere(R - WALL)).intersect(span_box(-60, 60, -60, 60, 0, 60))
    s = s.union(ring(ledge_in, 48.6, 0, 6.3).intersect(sphere(49)))
    pad = sphere(49).cut(sphere(46.1)).intersect(sector(SPK_AZ - TWIST - 14, SPK_AZ + 14, 0, 11.5))
    s = s.union(pad)
    s = s.cut(sphere(46.1).intersect(sector(SPK_AZ - TWIST - 13.2, SPK_AZ + 13.2, -1, 12)))
    # Above the lugs (they end at Z 6) the lanes must stay inside the 2 mm wall. Shells 3 to 5 cut them
    # straight up to Z 14, which left 0.4 mm of wall there: it split along that line (2026-12-27).
    room = sphere(R - WALL).union(span_box(-60, 60, -60, 60, -2, 6.6))
    free = ring(LEDGE_IN - 1, 47.62, -1, 14).intersect(room)
    lane = None                                         # ledge height outside the lug lanes
    high = ring(LEDGE_IN - 1, 47.62, ledge_z, 6.4)
    for a in LUGS:
        s = s.cut(free.intersect(sector(a - TWIST - LUG_W/2 - 1, a - TWIST + LUG_W/2 + 1, -1, 14)))
        s = s.cut(free.intersect(sector(a - TWIST - LUG_W/2 - 1, a + LUG_W/2 + .4, 0, 14)).intersect(slope(a, ledge_z, True)))
        stop = sector(a + LUG_W/2 + .4, a + LUG_W/2 + 3.4, -1, 14)
        lane = stop if lane is None else lane.union(stop)
    s = s.cut(high.cut(lane).cut(sector(SPK_AZ - TWIST - 14, SPK_AZ + 14, 0, 14)))
    for a in CLICKS:
        if hump:
            s = s.cut(ring(LEDGE_IN - 1, BUMP_OUT + .25, -1, 7).intersect(sector(a - TWIST - 2.5, a - 4, -1, 7)))
            s = s.cut(ring(LEDGE_IN - 1, hump, -1, 7).intersect(sector(a - 4.5, a + 2, -1, 7)))
        else:
            s = s.cut(polar_cyl(BUMP_R + .4, -1, 7, BUMP_OUT - BUMP_R, a - TWIST))
        s = s.cut(polar_cyl(BUMP_R + .1, -1, 7, BUMP_OUT - BUMP_R + .1, a))
    # Coil holder (sphere 48) and the coil itself pass here while turning.
    if side_coil:
        s = s.cut(sphere(48.25).intersect(sector(-31.5 - TWIST, 31.5, -1, 23.6)))
        s = s.cut(sphere(48.75).intersect(sector(-15.6 - TWIST, 15.6, -1, 13.1)))
    s = s.union(ring(10, 12, ring_z, 60).intersect(sphere(49)))
    s = s.cut(grille)
    s = s.cut(marks(p)) if side_coil else s
    s = s.cut(turn(span_box(R - .5, R + 2, -.6, .6, -1, 6), MARK))
    dot = turn(h3w.x_cylinder(1.5, R - .55, R + 2).rotate((0, 0, 0), (0, 1, 0), -4.0), MARK - TWIST)
    return s.cut(dot)


def fixed_parts():
    # Everything that stays in the lower half. The real boards stand below the seam (inball3d guide).
    skip = ("assembly", "ball_magnet", "dock", "tx_", "shell_", "screw_plug", "lock_", "counterweight", "rx_", "coil_")
    inside = {f.stem: step(f.stem) for f in sorted(BALL.glob("*.step")) if not f.stem.startswith(skip)}
    inside["coil_holder2"] = cq.importers.importStep(str(EXP / "H0.8_dock3" / "coil_holder2.step"))
    inside["coil"] = h3w.x_cylinder(COIL_R, COIL_FRONT - COIL_T, COIL_FRONT)
    inside["switch_board"] = turn(span_box(24.1, 41.9, -6, -1, -19.1, -1.3), 160)
    inside["amp_board"] = turn(span_box(24.5, 42.4, -4.6, -1, -20.6, -1.4).union(span_box(28.4, 38.4, -13.2, -4, -9.7, -2.3)), 280)
    inside["lid_screws"] = zcyl(1.9, 13.5, 14.75, 20.6, 0).union(zcyl(1.9, 13.5, 14.75, 0, 20.6)).union(zcyl(1.9, 13.5, 14.75, 0, -20.6))
    return inside


def run(lower, fingers, upper, inside, out, tag, drop, extra):
    """Checks (parts, lowering, turning, stops), report and export. extra(note) adds checks and report lines."""
    rigid = lower.cut(fingers)
    bad = {}

    def note(k, v):
        if v > 0.05:
            bad[k] = v
    for n, s in inside.items():
        note(f"{n} / lower", over(s, lower))
    pack = None
    for s in inside.values():
        pack = s if pack is None else pack.union(s, clean=False)
    for lift in (24, 16, 8, 3):                          # boards going down into the lower half
        for n in drop:
            note(f"{n} lowered {lift}", over(inside[n].translate((0, 0, lift)), lower))
    for lift in (14, 10, 7, 5, 3, 1.5, .5, 0):          # straight down, turned by TWIST
        u = turn(upper, TWIST).translate((0, 0, lift))
        note(f"lowering {lift}: parts", over(u, pack))
        note(f"lowering {lift}: lower half", over(u, rigid))
        note(f"lowering {lift}: fingers", over(u, lower.intersect(fingers)))
    click = {}
    for i in range(0, 21):                              # then clockwise to closed
        d = TWIST - i
        u = turn(upper, d)
        if i % 2 == 0:
            note(f"turned {i}: parts", over(u, pack))
        note(f"turned {i}: lower half", over(u, rigid))
        click[i] = over(u, lower.intersect(fingers))
    note("closed: fingers", click[20])
    hold = {a: over(upper.translate((0, 0, .5)), lower.intersect(sector(a - 8, a + 8, 1, 7))) for a in LUGS}
    past = over(turn(upper, -1.5), rigid)               # must hit the stops
    # Bearing area under each lug, and mass / balance
    bearing = {a: round(v/.45, 1) for a, v in hold.items()}
    rho = 1.25e-3
    mass = {n: round(vol(s)*rho, 1) for n, s in (("lower", lower), ("upper", upper))}
    report = {"twist_deg": TWIST, "turn_at_surface_mm": round(R*math.radians(TWIST), 1), **extra(note),
              "problems_mm3": bad, "finger_overlap_by_degree_mm3": click, "lug_bearing_area_mm2": bearing,
              "overlap_past_stop_mm3": past, "mass_g": mass,
              "solids": {"lower": len(lower.solids().vals()), "upper": len(upper.solids().vals())},
              "valid": {"lower": lower.val().isValid(), "upper": upper.val().isValid()}}
    print(json.dumps(report, indent=1))
    for d in ("print_stl", "preview_only"):
        (out / d).mkdir(parents=True, exist_ok=True)
    band = lambda z0, z1: ring(41, 60, z0, z1)
    prints = {f"shell_bottom{tag}": lower.rotate((0, 0, 0), (1, 0, 0), 180), f"shell_top{tag}": upper,
              "test_ring_bottom": lower.intersect(band(-2, 7)).rotate((0, 0, 0), (1, 0, 0), 180), "test_ring_top": upper.intersect(band(0, 6.4))}
    for n, s in prints.items():
        solids = sorted(s.solids().vals(), key=lambda v: -v.Volume())
        s = cq.Workplane("XY").add(solids[0]) if n.startswith("test") else s
        s = s.translate((0, 0, -s.val().BoundingBox().zmin))
        cq.exporters.export(s, str(out / "print_stl" / f"{n}.stl"), tolerance=.03, angularTolerance=.06)
    for n, s in (("lower", lower), ("upper", upper)):
        cq.exporters.export(s, str(out / f"shell_{'bottom' if n == 'lower' else 'top'}{tag}.step"))
        cq.exporters.export(s, str(out / "preview_only" / f"{n}.stl"), tolerance=.03, angularTolerance=.06)
    (out / "validation.json").write_text(json.dumps(report, indent=2) + "\n")
    if bad or past < 1 or min(hold.values()) < 1 or set(report["solids"].values()) != {1} or not all(report["valid"].values()):
        raise SystemExit("PROBLEMS")


def main():
    p = load_params(HERE / "h08_ball_parameters.json")
    sm, _ = build_speaker_module(p)
    lower, fingers = build_lower(p)
    upper = build_upper(p, sm["grille"])
    run(lower, fingers, upper, fixed_parts(), OUT, "3", ("amp_board", "switch_board", "coil_holder2", "speaker_cup", "base"), lambda note: {
        "coil_to_ball_surface_mm": R - COIL_FRONT, "coil_gap_with_dock3_mm": round(50.1 - COIL_FRONT, 2),
        "wall_min_at_coil_mm": {"upper": R - 48.75, "lower": round(math.sqrt(R*R - (COIL_R + .7)**2) - COIL_FRONT - .1, 2)}})


if __name__ == "__main__":
    main()
