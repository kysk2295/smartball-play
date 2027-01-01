#!/usr/bin/env python3
"""Check actual STL meshes, exchange assemblies, and one resized layout."""
from collections import Counter
import hashlib
import json
from pathlib import Path
import struct

import cadquery as cq
from build_h0_case import HERE, build_layout, validate_parameters, validate_parts

OUT = HERE.parent / "exports" / "H0.1"
report = json.loads((OUT / "validation.json").read_text())
p = json.loads((HERE / "h0_case_parameters.json").read_text())
for name, digest in report["source_hashes"].items():
    assert hashlib.sha256((HERE / name).read_bytes()).hexdigest() == digest, name
checks = {"source_hashes_match": True, "stl_meshes": {}, "step_assemblies": {}}
for path in sorted(OUT.rglob("*.stl")):
    data = path.read_bytes()
    triangles = struct.unpack_from("<I", data, 80)[0]
    assert len(data) == 84 + triangles * 50, path
    edges = Counter()
    directed = Counter()
    vertices = []
    for i in range(triangles):
        record = struct.unpack_from("<12fH", data, 84 + 50*i)
        v = [tuple(round(n, 5) for n in record[3+j*3:6+j*3]) for j in range(3)]
        assert len(set(v)) == 3, f"Degenerate triangle: {path}"
        vertices.extend(v)
        for a, b in ((v[0], v[1]), (v[1], v[2]), (v[2], v[0])):
            edges[tuple(sorted((a, b)))] += 1
            directed[(a, b)] += 1
    assert all(count == 2 for count in edges.values()), f"Open/non-manifold mesh: {path}"
    assert all(count == directed[(b, a)] for (a, b), count in directed.items()), path
    zmin = min(v[2] for v in vertices)
    if "print_stl" in path.parts:
        assert abs(zmin) < 1e-4, f"Print STL is not on bed: {path}"
    checks["stl_meshes"][str(path.relative_to(OUT))] = {
        "triangles": triangles, "closed_edge_check": True,
        "consistent_edge_winding": True, "min_z_mm": zmin}
for layout in report["layouts"]:
    shape = cq.importers.importStep(str(OUT / layout["layout"] / "assembly.step"))
    solids = shape.solids().vals()
    assert all(s.isValid() for s in solids)
    assert len(solids) == len(layout["validation"]["solids"])
    checks["step_assemblies"][layout["layout"]] = {"valid_solids": len(solids)}

changed = dict(p, battery_dummy_mm=[40, 28, 10])
validate_parameters(changed)
for stacked in (False, True):
    parts, metadata = build_layout(changed, stacked)
    validate_parts(parts)
checks["resized_battery_40x28x10_mm"] = "both layouts valid and collision-free"
try:
    validate_parameters(dict(p, wall_mm=-1))
except ValueError:
    checks["negative_wall_rejected"] = True
else:
    raise AssertionError("Invalid wall accepted")
(OUT / "export_checks.json").write_text(json.dumps(checks, indent=2) + "\n")
print(f"PASS: {len(checks['stl_meshes'])} closed STL meshes, 2 STEP assemblies, resized battery, invalid input")
