#!/usr/bin/env python3
"""H0.8 shell 6: a new upper half for the shell 5 lower half that is already printed (user, 2026-12-27:
the ball stopped after about 2 of the 20 degrees, and the upper wall had split along two lines).

Against the upper half of shell 5:
 - the wall over the lug lanes is whole again (it was 0.4 mm at Z 14)
 - the two spring bumps run free and click only over the last 4 degrees, 0.2 mm high instead of 0.5
 - 0.25 mm of height is left when closed instead of 0.05, and 0.5 mm round the lip instead of 0.3
Outside, speaker holes and marks are the same.
.venv-cad/bin/python hardware/cad/build_h08_shell6.py [build | <angle> ...]"""
import sys

import cadquery as cq

import build_h08_shell3 as S
import build_h08_shell4 as S4
import build_h08_shell5 as S5
from build_h06_ball import build_speaker_module
from build_h08_ball import load_params

OUT = S.EXP / "H0.8_shell6"
LEDGE_Z, LEDGE_IN, HUMP = 3.35, 45.3, 45.4
RING_H = 6.4                                            # test ring: only the closing part


def fingers():
    f = None
    for a in S.CLICKS:
        g = S.ring(S.LIP_OUT - S.FINGER_T - .1, S.BUMP_OUT + .2, 1.1, S.LIP_H + 1).intersect(S.sector(a - 13, a + 2.5, 1, S.LIP_H + 1))
        f = g if f is None else f.union(g)
    return f


def build():
    p = load_params(S.HERE / "h08_ball_parameters.json")
    sm, _ = build_speaker_module(p)
    u = S.build_upper(p, sm["grille"], side_coil=False, ring_z=13.5 + S4.CORE_GAP, ledge_z=LEDGE_Z, ledge_in=LEDGE_IN, hump=HUMP)
    u = S5.thin(u, False)
    for d in ("print_stl", "preview_only"):
        (OUT / d).mkdir(parents=True, exist_ok=True)
    cq.exporters.export(u, str(OUT / "shell_top6.step"))
    test = sorted(u.intersect(S.ring(41, 60, 0, RING_H)).solids().vals(), key=lambda v: -v.Volume())
    for n, s in (("print_stl/shell_top6", u), ("preview_only/upper", u), ("print_stl/test_ring_top6", cq.Workplane("XY").add(test[0]))):
        cq.exporters.export(s, str(OUT / f"{n}.stl"), tolerance=.03, angularTolerance=.06)
    print("solids", len(u.solids().vals()), "valid", u.val().isValid(), "mass g", round(S.vol(u)*1.24e-3, 1), "ring pieces", len(test))


def check(angles):
    """Overlap in mm3 with the printed lower half at each angle still to turn (20: just put on, 0: closed)."""
    lower = cq.importers.importStep(str(S.EXP / "H0.8_shell5" / "shell_bottom5.step"))
    u = cq.importers.importStep(str(OUT / "shell_top6.step"))
    near = S.ring(40, 60, -5, 8)
    lower, u, f = lower.intersect(near), u.intersect(near), fingers()
    rigid, spring = lower.cut(f), lower.intersect(f)
    for a in angles:
        t = S.turn(u, a)
        print(f"{a:5.1f} deg: rigid {S.over(t, rigid):.3f} spring {S.over(t, spring):.3f}"
              f" | upper held 0.2 mm high: {S.over(t.translate((0, 0, .2)), rigid):.3f}", flush=True)


if __name__ == "__main__":
    build() if sys.argv[1:] in ([], ["build"]) else check([float(a) for a in sys.argv[1:]])
