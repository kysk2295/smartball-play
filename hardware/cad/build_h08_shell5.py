#!/usr/bin/env python3
"""H0.8 shell 5: shell 4 with a 1.2 mm wall instead of 2 mm, for white PLA (user, 2026-12-27: brighter
LED, the ball will not be thrown).

Only the inside of the wall is cut, away from the seam and the coil well. Outside, twist lock, core
supports, coil well and coil press are those of shell 4, so the dock and core 2 already printed fit.
.venv-cad/bin/python hardware/cad/build_h08_shell5.py"""
import json
import math
import sys

import cadquery as cq

import build_h08_shell3 as S
import build_h08_shell4 as S4
from build_h06_ball import span_box, zcyl

OUT = S.EXP / "H0.8_shell5"
WALL = 1.2                                              # three printed lines
STEPS = ((S.R - 1.6, -5.5, 7.0), (S.R - WALL, -7.0, 8.5))   # inside radius, from this Z down / up
WELL_KEEP = 15.6                                        # coil well and its floor stay as they are
IN = S.R - S.WALL


def keep(lower):
    """Feet of what stands on the wall: there the wall stays 2 mm."""
    if lower:
        k = zcyl(WELL_KEEP, -60, 0).union(S.sector(S.SPK_AZ - 14, S.SPK_AZ + 14, -12, 0))
        for a in S.RIBS:
            k = k.union(S.turn(span_box(0, 60, -1, 1, -60, 0), a))
        return k
    return S.sector(S.SPK_AZ - S.TWIST - 14.5, S.SPK_AZ + 14.5, 0, 12.5).union(S.ring(9.95, 12.1, 40, 60))


def thin(half, lower):
    gap = None
    for r, down, up in STEPS:
        zone = span_box(-60, 60, -60, 60, -60, down) if lower else span_box(-60, 60, -60, 60, up, 60)
        g = S.sphere(r).cut(S.sphere(IN - .3)).intersect(zone)
        gap = g if gap is None else gap.union(g)
    return half.cut(gap.cut(keep(lower)))


def wall(halves, az, el, z0=0.0):
    c, s = math.cos(math.radians(el)), math.sin(math.radians(el))
    d = (c*math.cos(math.radians(az)), c*math.sin(math.radians(az)), s)
    line = cq.Edge.makeLine(cq.Vector(*[46.2*x for x in d]), cq.Vector(*[52*x for x in d]))
    return round(sum(e.Length() for h in halves for e in h.val().intersect(line).Edges()), 2)


def after(lower, upper):
    new = thin(lower, True), thin(upper, False)
    rep = {}
    for n, a, b in (("lower", lower, new[0]), ("upper", upper, new[1])):
        gone = a.cut(b)
        bb = gone.val().BoundingBox()
        rep[n] = {"added_mm3": S.over(b, S.sphere(60).cut(a)), "removed_cm3": round(S.vol(gone)/1000, 1),
                  "removed_z": [round(bb.zmin, 1), round(bb.zmax, 1)],
                  "removed_outside_r": S.over(gone, S.sphere(60).cut(S.sphere(S.R - WALL + .01)))}
    grid = {e: [wall(new, a, e) for a in range(5, 365, 24)] for e in (-65, -50, -35, -20, -10, 12, 20, 35, 50, 65)}
    rep["wall_by_elevation_mm"] = grid
    rep["thinnest_mm"] = min(v for r in grid.values() for v in r if v > .3)   # 0: a speaker grille hole
    print(json.dumps(rep, indent=1))
    if any(rep[n]["added_mm3"] > .05 or rep[n]["removed_outside_r"] > .05 for n in ("lower", "upper")) or rep["thinnest_mm"] < 1.1:
        raise SystemExit("PROBLEMS in the thin wall")
    OUT.mkdir(exist_ok=True)
    (OUT / "wall.json").write_text(json.dumps(rep, indent=2) + "\n")
    return new


if __name__ == "__main__":
    if "--wall" in sys.argv:                            # quick: thin the exported shell 4 halves, no fit checks
        after(*(cq.importers.importStep(str(S.EXP / "H0.8_shell4" / f"shell_{n}4.step")) for n in ("bottom", "top")))
    else:
        S4.main(OUT, "5", after)
