#!/usr/bin/env python3
"""H0.8 coil holder 2: no front wall and no magnet pockets, so the receiver coil lies
directly against the inside of the shell. Same outside as the H0.8 holder; the printed
coil_cap is reused. Ball coordinates, +X = receiver coil side, units mm.

.venv-cad/bin/python hardware/cad/build_h08_coil_holder2.py"""
import json
import math
from pathlib import Path

import cadquery as cq

import build_h03w_wireless as h3w
from build_h06_ball import build_receiver, span_box
from build_h08_ball import load_params

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "exports" / "H0.8_dock3"
BALL = HERE.parent / "exports" / "H0.8"

p = load_params(HERE / "h08_ball_parameters.json")
front = json.loads((HERE / "h08_dock3_parameters.json").read_text())["rx_coil_front_x_mm"]
rx, info = build_receiver(p)
r_in = p["ball_diameter_mm"]/2 - p["skin_thin_at_coil_mm"]
rp = p["rx_coil_mm"][0]/2 + p["side_clearance_mm"]
back = rx["holder_back"]
shift = front - info["coil_front_x_mm"]

holder = h3w.capped_cylinder(rx["rh"], back, r_in).cut(h3w.x_cylinder(30, front, 60))
holder = holder.cut(h3w.x_cylinder(rp, back - 1, front + 1))
cap_back = info["coil_back_x_mm"] - p["coil_tape_mm"] - p["coil_cap_mm"] + shift
gd, gw = p["coil_glue_groove_mm"]
holder = holder.cut(h3w.x_cylinder(rp + gd, cap_back + (p["coil_cap_mm"] - gw)/2, cap_back + (p["coil_cap_mm"] + gw)/2))

moved = {n: rx[n].translate((shift, 0, 0)) for n in ("coil", "cap", "board")}
shells = {n: cq.importers.importStep(str(BALL / f"{n}.step")) for n in ("shell_bottom", "shell_top")}
vol = lambda a, b: round(sum(s.Volume() for s in a.intersect(b).vals()), 3)
hits = {f"{a} / {b}": vol(x, y) for a, x in {"holder": holder, **moved}.items() for b, y in
        {**shells, **({"holder": holder} if a != "holder" else {})}.items()}
report = {"coil_front_x_mm": front, "coil_centre_to_ball_surface_mm": round(p["ball_diameter_mm"]/2 - front, 2),
          "was_mm": info["coil_centre_to_ball_surface_mm"],
          "coil_edge_to_shell_mm": round(math.sqrt(r_in**2 - (p["rx_coil_mm"][0]/2)**2) - front, 2),
          "overlap_mm3": hits, "valid": holder.val().isValid(), "solids": len(holder.solids().vals())}
(OUT / "print_stl").mkdir(parents=True, exist_ok=True)
(OUT / "preview_only").mkdir(exist_ok=True)
cq.exporters.export(holder, str(OUT / "coil_holder2.step"))
flat = holder.rotate((0, 0, 0), (0, 1, 0), -90)       # back face on the bed, opening up
b = flat.val().BoundingBox()
cq.exporters.export(flat.translate((0, 0, -b.zmin)), str(OUT / "print_stl" / "coil_holder2.stl"), tolerance=.03, angularTolerance=.08)
half = span_box(-80, 80, -80, 0, -80, 80)
for n, s in {"coil_holder2": holder, "rx_coil2": moved["coil"], "coil_cap2": moved["cap"], "rx_board2": moved["board"]}.items():
    cq.exporters.export(s.intersect(half), str(OUT / "preview_only" / f"{n}_cut.stl"), tolerance=.04, angularTolerance=.08)
(OUT / "coil_holder2_validation.json").write_text(json.dumps(report, indent=2) + "\n")
print(json.dumps(report, indent=1))
if any(v > 0.05 for v in hits.values()) or not report["valid"] or report["solids"] != 1:
    raise SystemExit("PROBLEMS")
