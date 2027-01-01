#!/usr/bin/env python3
"""Parametric, unpowered SmartBall layout studies. All model units are mm."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path

import cadquery as cq

HERE = Path(__file__).resolve().parent
DEFAULT_OUTPUT = HERE.parent / "exports" / "H0.1"
EPS = 0.01


def box(size, xyz=(0, 0, 0)):
    return cq.Workplane("XY").box(*size, centered=(True, True, False)).translate(xyz)


def rounded_box(length, width, height, radius):
    return box((length, width, height)).edges("|Z").fillet(radius)


def cylinder(radius, height, xyz):
    return cq.Workplane("XY").circle(radius).extrude(height).translate(xyz)


def bbox(shape):
    b = shape.val().BoundingBox()
    return [round(b.xlen, 4), round(b.ylen, 4), round(b.zlen, 4)]


def positive_volume_intersection(a, b):
    result = a.intersect(b)
    return sum(s.Volume() for s in result.solids().vals())


def validate_parameters(p):
    for name in ("board_envelope_mm", "battery_dummy_mm"):
        if len(p[name]) != 3 or any(not math.isfinite(v) or v <= 0 for v in p[name]):
            raise ValueError(f"{name} must contain three finite positive dimensions")
    for name, value in p.items():
        if name.endswith("_mm") and isinstance(value, (int, float)):
            if not math.isfinite(value) or value <= 0:
                raise ValueError(f"{name} must be finite and positive")
    if p["corner_radius_mm"] <= p["wall_mm"]:
        raise ValueError("Outer corner radius must exceed wall thickness")
    if p["screw_clearance_diameter_mm"] >= 2 * p["boss_radius_mm"]:
        raise ValueError("Screw hole removes the entire boss")


def build_layout(p, stacked=False):
    bl, bw, bh = p["board_envelope_mm"]
    dl, dw, dh = p["battery_dummy_mm"]
    wall, floor, lid_t = p["wall_mm"], p["floor_mm"], p["lid_mm"]
    c, gutter = p["side_clearance_mm"], p["end_gutter_mm"]
    board_well, battery_well = bl + 2*c, dl + 2*c
    length = (max(board_well, battery_well) if stacked else
              board_well + battery_well + p["divider_mm"]) + 2*(wall + gutter)
    width = max(bw, dw) + 2*c + 2*(wall + p["side_gutter_mm"])
    if stacked:
        tray_z = floor + dh + p["stack_airgap_mm"]
        board_z = tray_z + p["tray_mm"]
        height = board_z + bh + p["headroom_mm"]
        board_x = -length/2 + wall + gutter + c + bl/2
        battery_x = 0
    else:
        height = floor + max(bh, dh) + p["headroom_mm"]
        board_z = floor
        board_x = -length/2 + wall + gutter + board_well/2
        battery_x = length/2 - wall - gutter - battery_well/2
    inner_l, inner_w = length - 2*wall, width - 2*wall
    radius = p["corner_radius_mm"]
    base = rounded_box(length, width, height, radius).cut(
        rounded_box(inner_l, inner_w, height, radius-wall).translate((0, 0, floor)))
    bosses = [(sx*(length/2-p["boss_inset_mm"]), sy*(width/2-p["boss_inset_mm"]))
              for sx in (-1, 1) for sy in (-1, 1)]
    for x, y in bosses:
        base = base.union(cylinder(p["boss_radius_mm"], height, (x, y, 0)))

    parts = {}
    if not stacked:
        partition_x = board_x + board_well/2 + p["divider_mm"]/2
        base = base.union(box((p["divider_mm"], inner_w, max(bh, dh)),
                              (partition_x, 0, floor-EPS)))
    else:
        # Removable shelf. Side ledges carry it; no load is placed on the cell.
        ledge_width = 2.0
        for sign in (-1, 1):
            y = sign*(inner_w/2-ledge_width/2)
            base = base.union(box((inner_l, ledge_width, tray_z-floor),
                                  (0, y, floor-EPS)))
        tray = rounded_box(inner_l-2*c, inner_w-2*c, p["tray_mm"],
                           max(0.5, radius-wall-c)).translate((0, 0, tray_z))
        for x, y in bosses:
            tray = tray.cut(cylinder(p["boss_radius_mm"]+c, p["tray_mm"]+2,
                                     (x, y, tray_z-1)))
        # Cable relief slot in the shelf, away from the board envelope.
        tray = tray.cut(box((5, 6, p["tray_mm"]+2),
                            (inner_l/2-3, 0, tray_z-1)))
        parts["shelf"] = tray

    usb_top = board_z + p["usb_passage_height_mm"]
    if p["usb_passage_width_mm"] >= inner_w - 2*p["boss_radius_mm"]:
        raise ValueError("USB passage is too wide for this case")
    if usb_top >= height:
        raise ValueError("USB passage would remove the top of the wall")
    board_left = board_x-bl/2
    cut_length = board_left - (-length/2) + 1.0
    usb_cut = box((cut_length+2, p["usb_passage_width_mm"],
                   p["usb_passage_height_mm"]),
                  (-length/2-1+(cut_length+2)/2, 0, board_z))
    base = base.cut(usb_cut)

    lid = rounded_box(length, width, lid_t, radius).translate((0, 0, height))
    # Two shallow alignment ribs: removable lid, no snap or seal claim.
    for sign in (-1, 1):
        lid = lid.union(box((12, 1, 1.2+EPS),
                            (0, sign*(inner_w/2-0.9), height-1.2)))
    for x, y in bosses:
        drill = cylinder(p["screw_clearance_diameter_mm"]/2,
                         height+lid_t+2, (x, y, -1))
        base = base.cut(drill)
        lid = lid.cut(drill)
    parts = {"base": base, "lid": lid, **parts,
             "board_envelope": box((bl, bw, bh), (board_x, 0, board_z)),
             "battery_dummy": box((dl, dw, dh), (battery_x, 0, floor))}
    return parts, {
        "layout": "B_stacked" if stacked else "A_side_by_side",
        "case_outer_mm": [round(length, 3), round(width, 3), round(height+lid_t, 3)],
        "base_height_mm": round(height, 3),
        "board_origin_mm": [board_x, 0, board_z],
        "battery_origin_mm": [battery_x, 0, floor],
        "usb_passage_provisional_mm": [p["usb_passage_width_mm"],
                                        p["usb_passage_height_mm"]],
        "boss_centers_xy_mm": bosses,
        "sphere_checks": [
            {"ball_diameter_mm": d,
             "conservative_core_diagonal_mm": round(math.sqrt(length**2+width**2+(height+lid_t)**2), 3),
             "space_after_assumed_skin_and_liner_mm": d-2*(p["assumed_skin_mm"]+p["assumed_liner_mm"]),
             "fits_centered_bbox": math.sqrt(length**2+width**2+(height+lid_t)**2)
                 <= d-2*(p["assumed_skin_mm"]+p["assumed_liner_mm"])}
            for d in p["ball_diameter_candidates_mm"]
        ],
    }


def validate_parts(parts):
    report = {"solids": {}, "intersections_mm3": {}}
    for name, part in parts.items():
        shape = part.val()
        solids = part.solids().vals()
        if not shape.isValid() or len(solids) != 1 or shape.Volume() <= 0:
            raise ValueError(f"{name}: invalid or disconnected CAD solid")
        report["solids"][name] = {"valid": True, "count": len(solids),
                                 "volume_mm3": round(shape.Volume(), 4),
                                 "bbox_mm": bbox(part)}
    names = list(parts)
    for i, a in enumerate(names):
        for b in names[i+1:]:
            volume = positive_volume_intersection(parts[a], parts[b])
            report["intersections_mm3"][f"{a}/{b}"] = round(volume, 8)
            if volume > 1e-4:
                raise ValueError(f"Collision {a}/{b}: {volume:.6f} mm^3")
    return report


def make_coupon(clearance):
    # A separate gauge block plus a matching open socket; one-side XY gap.
    outer = rounded_box(18+2*clearance, 14+2*clearance, 6, 1.5)
    socket = outer.cut(box((10+2*clearance, 6+2*clearance, 5), (0, 0, 2)))
    block = box((10, 6, 4))
    return socket, block


def export_part(part, folder, name):
    cq.exporters.export(part, str(folder / f"{name}.step"))
    cq.exporters.export(part, str(folder / f"{name}.stl"), tolerance=0.05,
                        angularTolerance=0.1)
    # Verify the actual exchange file rather than only the source object.
    imported = cq.importers.importStep(str(folder / f"{name}.step"))
    expected = part.val().Volume()
    if not imported.val().isValid() or abs(imported.val().Volume()-expected) > max(0.01, expected*1e-6):
        raise ValueError(f"STEP round-trip failed: {name}")


def export_print_stl(part, folder, name):
    """Put the broad flat face on Z=0; assembly exports retain their coordinates."""
    oriented = part.rotate((0, 0, 0), (1, 0, 0), 180) if name == "lid" else part
    # Every H0 part has a planar horizontal bottom. Geometric vertices avoid
    # the tolerance padding in OCC's bounding box after STL tessellation.
    lowest_z = min(v.Center().z for v in oriented.vertices().vals())
    oriented = oriented.translate((0, 0, -lowest_z))
    folder.mkdir(parents=True, exist_ok=True)
    cq.exporters.export(oriented, str(folder / f"{name}.stl"), tolerance=0.05,
                        angularTolerance=0.1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--params", type=Path, default=HERE / "h0_case_parameters.json")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    p = json.loads(args.params.read_text())
    validate_parameters(p)
    args.output.mkdir(parents=True, exist_ok=True)
    report = {"revision": p["revision"], "units": "mm",
              "status": p["status"], "physical_measurements_verified": False,
              "powered_use_approved": False, "layouts": [], "coupons": []}
    colors = {"base": (0.60,0.68,0.80), "lid": (0.42,0.50,0.66),
              "shelf": (0.70,0.77,0.85), "board_envelope": (0.10,0.61,0.43),
              "battery_dummy": (0.98,0.59,0.22)}
    for stacked in (False, True):
        parts, metadata = build_layout(p, stacked)
        metadata["validation"] = validate_parts(parts)
        folder = args.output / metadata["layout"]
        folder.mkdir(exist_ok=True)
        assembly = cq.Assembly(name=metadata["layout"])
        for name, part in parts.items():
            export_part(part, folder, name)
            export_print_stl(part, folder / "print_stl", name)
            assembly.add(part, name=name, color=cq.Color(*colors[name]))
        assembly.export(str(folder / "assembly.step"))
        metadata["files"] = [f"{name}.step" for name in parts]
        metadata["print_stl"] = {"directory": "print_stl", "units": "mm",
                                  "bed_z": 0, "lid": "flat outer face down"}
        report["layouts"].append(metadata)
        print(metadata["layout"], metadata["case_outer_mm"], "solid/collision/STEP checks passed", flush=True)
    folder = args.output / "fit_coupons"
    folder.mkdir(exist_ok=True)
    for gap in p["coupon_clearances_mm"]:
        socket, block = make_coupon(gap)
        for name, part in (("socket", socket), ("block", block)):
            export_part(part, folder, f"{name}_{gap:.1f}mm")
        placed = block.translate((0, 0, 2))
        if positive_volume_intersection(socket, placed) > 1e-4:
            raise ValueError("Fit coupon collision")
        report["coupons"].append({"one_side_clearance_mm": gap, "socket_valid": socket.val().isValid()})
    report["source_hashes"] = {
        path.name: hashlib.sha256(path.read_bytes()).hexdigest()
        for path in (Path(__file__), args.params)
    }
    (args.output / "validation.json").write_text(json.dumps(report, indent=2)+"\n")
    print("Validation report:", args.output / "validation.json", flush=True)


if __name__ == "__main__":
    main()
