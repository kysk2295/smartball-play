#!/usr/bin/env python3
"""Non-destructive H0.5 size study; geometry/mass only, NOT an impact solver.

Run with .venv-cad/bin/python hardware/cad/impact_geometry_study.py.
Reuses the builder through its validated geometry/mass stage and stops before
exports. Surface modules follow the larger surface; central electronics do not
scale. No original parameters or production exports are written.
"""
import copy
import hashlib
import inspect
import json
import math
from pathlib import Path
import shutil
import sys

import build_h05_ball as h05

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "analysis" / "impact_geometry"


class GeometryReady(Exception):
    pass


def build(diameter):
    original_loader = h05.load_params
    p = original_loader(HERE / "h05_ball_parameters.json")
    baseline = copy.deepcopy(p)
    dr = (diameter - p["ball_diameter_mm"]) / 2
    p["ball_diameter_mm"] = diameter
    p["speaker_front_radius_mm"] += dr
    p["liner_align_ring_mm"][0] += dr
    # Keep cup depth and rim wall thickness; a larger ball needs a larger dock.
    cup0 = baseline["ball_diameter_mm"] / 2 + p["dock_cup_clearance_mm"]
    wall = p["dock_radius_mm"] - math.sqrt(cup0**2 - p["dock_rim_x_mm"]**2)
    p["dock_rim_x_mm"] += dr
    p["dock_radius_mm"] = math.sqrt((cup0 + dr)**2 - p["dock_rim_x_mm"]**2) + wall
    changes = {k: v for k, v in p.items() if baseline.get(k) != v}
    source, start = inspect.getsourcelines(h05.main)
    stop = start + next(i for i, line in enumerate(source) if line.strip() == "out = args.output")
    captured = {}

    def trace(frame, event, arg):
        if frame.f_code is h05.main.__code__ and event == "line" and frame.f_lineno == stop:
            captured.update(frame.f_locals)
            raise GeometryReady()
        return trace

    argv = sys.argv[:]
    old_trace = sys.gettrace()
    try:
        h05.load_params = lambda path: copy.deepcopy(p)
        sys.argv = [str(HERE / "build_h05_ball.py")]
        sys.settrace(trace)
        try:
            h05.main()
        except GeometryReady:
            pass
    finally:
        sys.settrace(old_trace)
        sys.argv = argv
        h05.load_params = original_loader
    if not captured:
        raise RuntimeError("Builder did not reach the analysis capture point")
    parts = captured["parts"]
    radius = diameter / 2
    clearance = {name: round(radius - h05.h02.max_radius(shape), 3)
                 for name, shape in parts.items()}
    central = [n for n in parts if n not in
               ("connector_holder", "rx_coil_dummy", "rx_board_dummy", "speaker_dummy", "usb_dummy")]
    limiting = min(central, key=clearance.get)
    report = captured["report"]
    mass_kg = report["mass"]["ball_total_g"] / 1000
    return {
        "diameter_mm": diameter, "parameter_overrides": changes,
        "mass": report["mass"], "fit": report["fit"], "validation": report["validation"],
        "shell_region_volumes_cm3": captured["vol"],
        "outer_sphere_clearance_mm": clearance,
        "central_limiting_part": limiting,
        "central_min_outer_sphere_clearance_mm": clearance[limiting],
        "central_min_nominal_inner_skin_clearance_mm": round(clearance[limiting] - p["assumed_skin_mm"], 3),
        "energy_examples_J": {"drop_1m": round(mass_kg * 9.81, 3),
                              "drop_2m": round(mass_kg * 9.81 * 2, 3),
                              "speed_10m_s": round(0.5 * mass_kg * 10**2, 3)},
    }


def main():
    files = sorted(set(HERE.glob("build_h0*.py")) | set(HERE.glob("h0*_parameters.json")))
    hashes = {f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in files}
    variants = []
    for diameter in (100, 120, 125):
        print(f"Building {diameter} mm study...", flush=True)
        result = build(diameter)
        variants.append(result)
        print(json.dumps({"diameter_mm": diameter, "mass_g": result["mass"]["ball_total_g"],
                          "central_clearance_mm": result["central_min_outer_sphere_clearance_mm"]}), flush=True)
    if hashes != {f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in files}:
        raise RuntimeError("CAD sources changed during study; rerun for a consistent result")
    result = {
        "kind": "static CAD geometry and planning mass; no dynamic FEA performed",
        "source_hashes_sha256": hashes,
        "assumptions": [
            "Original 100mm wireless-only H0.5; fixed central electronics and case sizes.",
            "Speaker moves outward by radius increase; receiver follows existing builder formula.",
            "Alignment ring and dock rim adapted for size; these are study variants, not released designs.",
            "Clearance = R minus maximum tessellated part radius (0.02mm tessellation tolerance).",
            "Clearance includes voids and skin, not continuous cushioning material or crush stroke.",
            "Grille openings have zero skin over the hole; no global positive minimum skin thickness claimed.",
            "Mass uses TPU density 1.21g/cm3, liner effective fill 12%, skin 45%; not slicer or measured mass.",
            "Builder CG describes core/parts only; do not read it as whole-ball CG.",
            "Energy examples omit air drag/rotation and are not pass/fail limits or force predictions.",
        ],
        "tools_on_PATH": {name: shutil.which(name) for name in
                          ("ccx", "gmsh", "FreeCAD", "febio4", "radioss", "starter", "engine")},
        "blender_app_present": Path("/Applications/Blender.app").exists(),
        "variants": variants,
    }
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "results.json").write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n")
    print(f"Saved {OUT / 'results.json'}", flush=True)


if __name__ == "__main__":
    main()
