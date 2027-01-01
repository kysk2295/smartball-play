#!/usr/bin/env python3
"""H0.8 shell 2 for reprinting in translucent PETG. The inside parts do not change.
Made from the H0.8 shells with only these cuts:
  - coil seat: the wall in front of the receiver coil is recessed so the coil moves outwards
  - the coil and speaker lead windows in the upper half are open down to the seam
    (they were closed by mistake in H0.8; the builder cut them by hand)

.venv-cad/bin/python hardware/cad/build_h08_shell2.py"""
import json
import math
from pathlib import Path

import cadquery as cq

import build_h03w_wireless as h3w
from build_h06_ball import span_box

HERE = Path(__file__).resolve().parent
BALL = HERE.parent / "exports" / "H0.8"
OUT = HERE.parent / "exports" / "H0.8_shell2"
R_OUT = 50.0
COIL_D, COIL_T = 25.0, 2.0
SEAT_R, SEAT_X = 13.2, 47.2          # recess radius and its flat floor
COIL_FRONT = 47.1                    # 0.1 mm for a layer of thin tape
DOCK_FRONT = -json.loads((HERE / "h08_dock3_parameters.json").read_text())["tx_front_z_mm"]
# (azimuth, r from, r to, tangential from, to, up to z): same places as inball3d/tools/mesh.py
NOTCHES = [(0, 36.2, 38.7, 4.3, 7.7, 3.6), (225, 32.1, 34.7, -1.7, 1.7, 3.2)]

step = lambda n: cq.importers.importStep(str(BALL / f"{n}.step"))
vol = lambda a, b: round(sum(s.Volume() for s in a.intersect(b).vals()), 3)
old = {n: step(n) for n in ("shell_top", "shell_bottom")}
seat = h3w.x_cylinder(SEAT_R, 43.0, SEAT_X)
shells = {n: s.cut(seat) for n, s in old.items()}
for az, r0, r1, t0, t1, z in NOTCHES:
    shells["shell_top"] = shells["shell_top"].cut(span_box(r0, r1, t0, t1, -0.5, z).rotate((0, 0, 0), (0, 0, 1), az))

coil = h3w.x_cylinder(COIL_D/2, COIL_FRONT - COIL_T, COIL_FRONT)
inside = {n: step(n) for n in ("base", "shelf", "lid", "speaker_cup", "led_ring_dummy", "lock_screw_1", "lock_screw_2", "lock_screw_3")}
inside["coil_holder2"] = cq.importers.importStep(str(HERE.parent / "exports" / "H0.8_dock3" / "coil_holder2.step"))
inside["coil"] = coil
hits = {f"{a} / {n}": vol(x, s) for a, x in inside.items() for n, s in shells.items()}
before = {f"{a} / {n}": vol(x, s) for a, x in inside.items() if not a.startswith("coil") for n, s in old.items()}
bad = {k: v for k, v in hits.items() if v > max(0.05, before.get(k, 0) + 0.01)}
report = {"coil_front_x_mm": COIL_FRONT, "coil_to_ball_surface_mm": round(R_OUT - COIL_FRONT, 2),
          "coil_to_coil_gap_with_dock3_mm": round(DOCK_FRONT - COIL_FRONT, 2),
          "thinnest_wall_at_coil_mm": round(math.sqrt(R_OUT**2 - SEAT_R**2) - SEAT_X, 2),
          "new_overlaps_mm3": bad,
          "solids": {n: len(s.solids().vals()) for n, s in shells.items()},
          "valid": {n: s.val().isValid() for n, s in shells.items()},
          "removed_mm3": {n: round(old[n].val().Volume() - s.val().Volume(), 1) for n, s in shells.items()},
          "volume_cm3": {n: round(s.val().Volume()/1000, 1) for n, s in shells.items()}}
print(json.dumps(report, indent=1))
for d in ("print_stl", "preview_only"):
    (OUT / d).mkdir(parents=True, exist_ok=True)
half = span_box(-80, 80, -80, 0, -80, 80)
for n, s in shells.items():
    cq.exporters.export(s, str(OUT / f"{n}2.step"))
    f = s.rotate((0, 0, 0), (1, 0, 0), 180) if n == "shell_bottom" else s      # equator on the bed
    f = f.translate((0, 0, -f.val().BoundingBox().zmin))
    cq.exporters.export(f, str(OUT / "print_stl" / f"{n}2.stl"), tolerance=.03, angularTolerance=.06)
    cq.exporters.export(s.intersect(half), str(OUT / "preview_only" / f"{n}2_cut.stl"), tolerance=.05, angularTolerance=.1)
cq.exporters.export(coil.intersect(half), str(OUT / "preview_only" / "rx_coil_cut.stl"), tolerance=.03, angularTolerance=.08)
cq.exporters.export(coil.translate((0, 0, 0)), str(OUT / "preview_only" / "rx_coil.stl"), tolerance=.03, angularTolerance=.08)
(OUT / "validation.json").write_text(json.dumps(report, indent=2) + "\n")
if bad or not all(report["valid"].values()) or set(report["solids"].values()) != {1}:
    raise SystemExit("PROBLEMS")
