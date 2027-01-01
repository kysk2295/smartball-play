#!/usr/bin/env python3
"""H0.8 shell 4: shell 3 (20 degree twist lock) with the receiver coil flat at the bottom of the ball.

User tests 2026-12-26: iPhone and spare green receiver charge through 30 sheets of paper (3 mm) on
the bare transmitter; through the domed coil holder even 1 sheet stops it. So the coil now lies on a
flat floor behind a flat spot, and flat meets flat in the dock. The old side seat cannot be flat:
the upper half turns past it.

  flat spot   28 mm wide at the south pole (the ball also stands on it)
  coil well   coil (copper down), 1 mm foam, coil_press, receiver board on foam on top of the press
  coil_press  its legs end just under the core, so nothing in the well can come loose
Lugs, clicks and core supports are those of shell 3: the shell 3 test ring still counts.
Frame: ball coordinates, seam at Z=0. .venv-cad/bin/python hardware/cad/build_h08_shell4.py"""
import math

import cadquery as cq

import build_h03w_wireless as h3w
import build_h08_shell3 as S
from build_h06_ball import build_speaker_module, span_box, zcyl
from build_h08_ball import load_params

OUT = S.EXP / "H0.8_shell4"
FLAT, FLOOR = -48.0, -46.8                              # outside, inside: 1.2 mm of PETG
WELL_R, WELL_T, WELL_TOP = 13.2, 1.6, -34.0
COIL_R, COIL_T, FOAM = 12.5, 2.0, 1.0
CORE_GAP = 0.2                                          # core height is 27 mm; no LED strips under or over it
PRESS_R, PRESS_T, LEG_TOP = 12.9, 2.4, -14.1            # core underside is at -13.5
BOARD = (15.0, 18.0, 3.0)                               # green board; the black one is smaller
LEAD_AZ = -25                                           # open side, towards the coil slot of core 2


def bay(s, p):
    """Clear the old coil seat, restore a plain wall there, and add the well at the pole."""
    ribs = None
    for a in S.RIBS:
        q = S.turn(span_box(0, 60, -1, 1, -60, 0), a)
        ribs = q if ribs is None else ribs.union(q)
    old = S.sphere(48).intersect(S.sector(-80, 30, -60, 1)).cut(ribs)
    s = s.cut(old).union(S.sphere(50).cut(S.sphere(48)).intersect(S.sector(-79, 29, -60, 0)))
    mr, mw, _ = p["orientation_mark_mm"]                 # fill the old ring marks of the side coil
    s = s.union(h3w.x_cylinder(mr + mw, -60, 60).intersect(S.sphere(50).cut(S.sphere(48.5))).intersect(span_box(-60, 60, -60, 60, -60, 0)))
    s = s.union(zcyl(WELL_R + WELL_T, -49, WELL_TOP).intersect(S.sphere(49)))
    for a in S.RIBS:                                    # ribs reach the core underside
        s = s.union(S.turn(span_box(WELL_R + .3, 25, -1, 1, -20, -13.5 - CORE_GAP), a))
    s = s.cut(zcyl(WELL_R, FLOOR, 1)).cut(span_box(-60, 60, -60, 60, -60, FLAT))
    lead = (cq.Workplane("YZ").polyline([(-3, WELL_TOP + 1), (3, WELL_TOP + 1), (2, WELL_TOP - 3), (-2, WELL_TOP - 3)]).close().extrude(20))
    return s.cut(S.turn(lead, LEAD_AZ))


def press():
    z0 = FLOOR + COIL_T + FOAM
    s = zcyl(PRESS_R, z0, z0 + PRESS_T)
    s = s.cut(S.turn(span_box(9, 20, -3.5, 3.5, -60, 0), LEAD_AZ)).cut(zcyl(3, -60, 0))
    for a in (90, 180, 270):
        r0 = 10.4 if a != 180 else 10.4
        s = s.union(S.turn(span_box(r0, 20, -3, 3, z0, LEG_TOP), a + LEAD_AZ).intersect(zcyl(PRESS_R, z0, LEG_TOP)))
    return s, z0 + PRESS_T


def main(out=OUT, tag="4", after=None):
    """after(lower, upper): last edits of both halves (shell 5 thins the wall)."""
    p = load_params(S.HERE / "h08_ball_parameters.json")
    sm, _ = build_speaker_module(p)
    lower, fingers = S.build_lower(p, bay)
    upper = S.build_upper(p, sm["grille"], side_coil=False, ring_z=13.5 + CORE_GAP)   # the ring reaches the core lid
    if after:
        lower, upper = after(lower, upper)
    inside = S.fixed_parts()
    for n in ("coil_holder2", "coil", "lid_screws", "base", "shelf", "lid", "led_top_pos_dummy", "led_top_neg_dummy",
              "led_bottom_pos_dummy", "led_bottom_neg_dummy"):
        inside.pop(n, None)
    for n in ("base", "shelf", "lid"):
        inside[n] = cq.importers.importStep(str(S.EXP / "H0.8_core2" / f"core2_{n}.step"))
    pr, z1 = press()
    bx, by, bt = BOARD
    well = {"coil": zcyl(COIL_R, FLOOR, FLOOR + COIL_T), "press": pr,
            "receiver board": S.turn(span_box(-bx/2, bx/2, -by/2, by/2, z1 + 1, z1 + 1 + bt).translate((1.0, 0, 0)), LEAD_AZ)}
    print({n: [round(v, 1) for v in (lambda b: (b.xmin, b.xmax, b.ymin, b.ymax, b.zmin, b.zmax))(s.val().BoundingBox())] for n, s in inside.items()})
    inside.update(well)

    def extra(note):
        for n, q in well.items():
            for m, o in inside.items():
                if m != n and (m not in well or m > n):
                    note(f"{n} / {m}", S.over(q, o))
            for lift in (2, 6, 12, 20, 32):
                note(f"{n} lowered {lift}", S.over(q.translate((0, 0, lift)), lower))
        corner = math.sqrt(50**2) - math.hypot(WELL_R, FLOOR)
        return {"coil_to_flat_outside_mm": round(FLOOR - FLAT, 2), "flat_diameter_mm": round(2*math.sqrt(2500 - FLAT**2), 1),
                "wall_at_well_corner_mm": round(corner, 2), "press_leg_to_core_mm": round(-13.5 - LEG_TOP, 2)}

    out.mkdir(exist_ok=True)
    cq.exporters.export(pr, str(out / "coil_press.step"))
    for d in ("print_stl", "preview_only"):
        (out / d).mkdir(exist_ok=True)
    cq.exporters.export(pr.translate((0, 0, -pr.val().BoundingBox().zmin)), str(out / "print_stl" / "coil_press.stl"), tolerance=.03, angularTolerance=.08)
    for n, s in inside.items():
        cq.exporters.export(s, str(out / "preview_only" / f"part_{n.replace(' ', '_')}.stl"), tolerance=.04, angularTolerance=.1)
    if len(pr.solids().vals()) != 1:
        raise SystemExit("press is not one solid")
    S.run(lower, fingers, upper, inside, out, tag, ("amp_board", "switch_board", "speaker_cup", "base"), extra)


if __name__ == "__main__":
    main()
