#!/usr/bin/env python3
"""SmartBall H0.2: stacked case + floating magnetic-connector holder, in ball
coordinates (origin = ball centre, +X = charging connector side). Units: mm."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path

import cadquery as cq

HERE = Path(__file__).resolve().parent
DEFAULT_OUTPUT = HERE.parent / "exports" / "H0.2"
EPS = 0.01
PRINTED = ("base", "shelf", "lid", "connector_holder")


def box(size, xyz=(0, 0, 0)):
    return cq.Workplane("XY").box(*size, centered=(True, True, False)).translate(xyz)


def span_box(x0, x1, y0, y1, z0, z1):
    (x0, x1), (y0, y1), (z0, z1) = sorted((x0, x1)), sorted((y0, y1)), sorted((z0, z1))
    return box((x1-x0, y1-y0, z1-z0), ((x0+x1)/2, (y0+y1)/2, z0))


def rounded_box(length, width, height, radius):
    return box((length, width, height)).edges("|Z").fillet(radius)


def cylinder(radius, height, xyz):
    return cq.Workplane("XY").circle(radius).extrude(height).translate(xyz)


def bbox(shape):
    b = shape.val().BoundingBox()
    return [round(b.xlen, 3), round(b.ylen, 3), round(b.zlen, 3)]


def intersection_volume(a, b):
    return sum(s.Volume() for s in a.intersect(b).solids().vals())


def max_radius(part):
    """Farthest tessellated surface point from the ball centre."""
    verts, _ = part.val().tessellate(0.02, 0.1)
    return max(math.sqrt(v.x**2 + v.y**2 + v.z**2) for v in verts)


def validate_parameters(p):
    for name, value in p.items():
        values = value if isinstance(value, list) else [value]
        if name.endswith("_mm") and all(isinstance(v, (int, float)) for v in values):
            if any(not math.isfinite(v) or v <= 0 for v in values):
                raise ValueError(f"{name} must be finite and positive")
    if p["outer_vertical_radius_mm"] <= p["wall_mm"]:
        raise ValueError("Outer corner radius must exceed wall thickness")
    if p["screw_clearance_diameter_mm"] >= 2*p["boss_radius_mm"]:
        raise ValueError("Screw hole removes the entire boss")
    if p["board_rim_mm"][1] >= p["motor_mm"][1]:
        raise ValueError("Motor rim must be lower than the motor")


def build_case(p):
    """Case parts in case coordinates (floor underside at Z=0)."""
    c, wall, floor, lid_t = (p["side_clearance_mm"], p["wall_mm"],
                             p["floor_mm"], p["lid_mm"])
    g, sg = p["end_gutter_mm"], p["side_gutter_mm"]
    bl, bw, bh = p["board_envelope_mm"]
    cl, cw, ch = p["battery_mm"]
    f = p["battery_foam_mm"]
    jl, jw, jh = p["jst_bay_mm"]
    md, mt = p["motor_mm"]
    rib_t, rib_h = p["battery_rib_mm"]
    rim_w, rim_h = p["board_rim_mm"]

    # Lower tier (-X -> +X): foam-wrapped cell pocket, divider rib, JST bay.
    cav_l, cav_w = cl + 2*f, cw + 2*f
    lower_l = g + cav_l + rib_t + jl + g
    # Upper tier (-X -> +X): board (USB at -X end), motor, free wire space.
    upper_l = g + bl + 2*c + p["board_to_motor_gap_mm"] + md + 2*c + g
    inner_l = max(lower_l, upper_l)
    inner_w = max(cav_w, bw + 2*c, jw) + 2*sg
    L, W = inner_l + 2*wall, inner_w + 2*wall
    x0 = -inner_l/2

    cav_x0 = x0 + g
    cav_x1 = cav_x0 + cav_l
    jst_x0 = cav_x1 + rib_t
    tray_z = max(floor + f + ch + p["battery_swell_gap_mm"],
                 floor + jh + 0.5, floor + rib_h + 0.5)
    board_z = tray_z + p["shelf_mm"]
    height = board_z + bh + p["headroom_mm"]
    board_x0 = x0 + g + c
    motor_cx = board_x0 + bl + c + p["board_to_motor_gap_mm"] + c + md/2

    R, e = p["outer_vertical_radius_mm"], p["outer_edge_radius_mm"]
    base = (cq.Workplane("XY").box(L, W, height, centered=(True, True, False))
            .edges("|Z").fillet(R).faces("<Z").edges().fillet(e))
    base = base.cut(rounded_box(inner_l, inner_w, height, R - wall)
                    .translate((0, 0, floor)))

    bosses = [(sx*(L/2 - p["boss_inset_mm"]), sy*(W/2 - p["boss_inset_mm"]))
              for sx in (-1, 1) for sy in (-1, 1)]
    boss_solids = [cylinder(p["boss_radius_mm"], height - floor + EPS,
                            (x, y, floor - EPS)) for x, y in bosses]
    for b in boss_solids:
        base = base.union(b)

    # Cell locating ribs: the cell floats in foam, ribs only stop it sliding.
    rz0, rz1 = floor - EPS, floor + rib_h
    ry = cav_w/2
    for sign in (-1, 1):
        base = base.union(span_box(cav_x0 - rib_t, jst_x0, sign*ry,
                                   sign*(ry + rib_t), rz0, rz1))
    base = base.union(span_box(cav_x0 - rib_t, cav_x0, -ry, ry, rz0, rz1))
    lead_gap = 5.0  # cell lead / PCM exit towards the JST bay
    for sign in (-1, 1):
        base = base.union(span_box(cav_x1, jst_x0, sign*lead_gap/2, sign*ry, rz0, rz1))

    # Shelf ledges along both long walls.
    ledge = p["shelf_ledge_mm"]
    for sign in (-1, 1):
        y = sign*(inner_w/2 - ledge/2)
        base = base.union(box((inner_l, ledge, tray_z - floor + EPS),
                              (0, y, floor - EPS)))

    # Counterweight cup on the -X wall (opposite the charging connector).
    cwy, cwz, cwx = p["counterweight_mm"]
    cup_t = p["counterweight_cup_wall_mm"]
    cup_x0 = -L/2 - cwx - cup_t
    cup = span_box(cup_x0, -L/2 + wall/2, -(cwy/2 + c + cup_t), cwy/2 + c + cup_t,
                   0, cwz + cup_t)
    cup = cup.edges("|Z").fillet(1.0)
    base = base.union(cup)
    cw_pocket = span_box(-L/2 - cwx - c, -L/2, -(cwy/2 + c), cwy/2 + c,
                         cup_t, cwz + cup_t + 1)
    base = base.cut(cw_pocket)

    # Development USB-C access at -X (core removed from the ball).
    uw, uh = p["usb_passage_mm"]
    if uw >= inner_w - 2*(p["boss_radius_mm"] + 1):
        raise ValueError("USB passage collides with corner bosses")
    if board_z + uh >= height:
        raise ValueError("USB passage would remove the top of the wall")
    base = base.cut(span_box(-L/2 - 1, board_x0 + 1, -uw/2, uw/2,
                             board_z - 0.5, board_z + uh))
    # Wire port at +X for the magnetic-connector leads (upper tier).
    pw, ph = p["wire_port_mm"]
    base = base.cut(span_box(L/2 - wall - 1, L/2 + 1, -pw/2, pw/2,
                             board_z + 0.5, board_z + 0.5 + ph))

    # Removable shelf.
    shelf = rounded_box(inner_l - 2*c, inner_w - 2*c, p["shelf_mm"],
                        max(0.5, R - wall - c)).translate((0, 0, tray_z))
    for x, y in bosses:
        shelf = shelf.cut(cylinder(p["boss_radius_mm"] + c, p["shelf_mm"] + 2,
                                   (x, y, tray_z - 1)))
    top = tray_z + p["shelf_mm"] - EPS
    bx0, bx1 = board_x0 - c, board_x0 + bl + c
    by = bw/2 + c
    rim = (span_box(bx0 - rim_w, bx1 + rim_w, -(by + rim_w), by + rim_w, top, top + rim_h)
           .cut(span_box(bx0, bx1, -by, by, top - 1, top + rim_h + 1))
           .cut(span_box(bx0 - rim_w - 1, bx0 + 0.5, -(by + rim_w + 1), by + rim_w + 1,
                         top - 1, top + rim_h + 1)))   # USB end left open
    shelf = shelf.union(rim)
    ring_r = md/2 + c
    ring = (cq.Workplane("XY").circle(ring_r + rim_w).circle(ring_r).extrude(rim_h)
            .translate((motor_cx, 0, top)))
    shelf = shelf.union(ring)
    sx, sy = p["pigtail_slot_mm"]
    slot_cx = jst_x0 + jl/2
    shelf = shelf.cut(span_box(slot_cx - sy/2, slot_cx + sy/2, -sx/2, sx/2,
                               tray_z - 1, tray_z + p["shelf_mm"] + 1))

    lid = (cq.Workplane("XY").box(L, W, lid_t, centered=(True, True, False))
           .edges("|Z").fillet(R).faces(">Z").edges().fillet(min(e, lid_t - 0.4))
           .translate((0, 0, height)))
    for sign in (-1, 1):
        lid = lid.union(box((12, 1, 1.2 + EPS), (0, sign*(inner_w/2 - 0.9), height - 1.2)))
    for x, y in bosses:
        drill = cylinder(p["screw_clearance_diameter_mm"]/2, height + lid_t + 2, (x, y, -1))
        base, lid = base.cut(drill), lid.cut(drill)

    jst = box((jl - 1.0, jw - 2.0, jh - 0.5), (jst_x0 + jl/2, 0, floor))
    parts = {
        "base": base, "shelf": shelf, "lid": lid,
        "board_envelope": box((bl, bw, bh), (board_x0 + bl/2, 0, board_z)),
        "battery_dummy": box((cl, cw, ch), (cav_x0 + cav_l/2, 0, floor + f)),
        "jst_dummy": jst,
        "motor_dummy": cylinder(md/2, mt, (motor_cx, 0, board_z)),
        "counterweight_dummy": span_box(-L/2 - cwx, -L/2, -cwy/2, cwy/2,
                                        cup_t, cup_t + cwz),
    }
    geom = {"L": L, "W": W, "height": height, "closed_height": height + lid_t,
            "tray_z": tray_z, "board_z": board_z, "bosses": bosses,
            "boss_solids": boss_solids, "cup_x0": cup_x0,
            "inner_l": inner_l, "inner_w": inner_w, "board_x0": board_x0,
            "motor_cx": motor_cx, "jst_x0": jst_x0,
            "counterweight_center_x": -L/2 - cwx/2}
    return parts, geom


def build_connector(p):
    """Floating holder behind the skin; connector face flush at the corners."""
    r_out = p["ball_diameter_mm"]/2
    r_skin_in = r_out - p["assumed_skin_mm"]
    w, h, d = p["magnet_connector_mm"]
    c = p["side_clearance_mm"]
    back = p["connector_holder_back_x_mm"]
    # Revolved profile: flat back, outer face on the skin's inner sphere.
    hr = p["connector_holder_radius_mm"]
    edge_x = math.sqrt(r_skin_in**2 - hr**2)
    mid = math.radians(math.degrees(math.asin(hr/r_skin_in))/2)
    holder = (cq.Workplane("XY").moveTo(back, 0).lineTo(back, hr).lineTo(edge_x, hr)
              .threePointArc((r_skin_in*math.cos(mid), r_skin_in*math.sin(mid)), (r_skin_in, 0))
              .close().revolve(360, (0, 0, 0), (1, 0, 0)))
    front = math.sqrt(r_out**2 - (w/2)**2 - (h/2)**2)
    holder = holder.cut(span_box(back - 1, r_out + 1, -(w/2 + c), w/2 + c,
                                 -(h/2 + c), h/2 + c))
    connector = span_box(front - d, front, -w/2, w/2, -h/2, h/2)
    info = {"front_face_x_mm": round(front, 3),
            "centre_recess_from_ball_surface_mm": round(r_out - front, 3),
            "protrusion_beyond_ball_surface_mm": 0.0,
            "skin_hole_mm": [round(w + 2*c, 2), round(h + 2*c, 2)],
            "holder_back_x_mm": back, "skin_inner_radius_mm": r_skin_in}
    return holder, connector, info


def build_preview_shells(p, holder_radius):
    """Visual-only half shells (y <= 0) of the assumed skin and liner."""
    r_out = p["ball_diameter_mm"]/2
    r_skin = r_out - p["assumed_skin_mm"]
    r_core = r_skin - p["assumed_liner_mm"]
    w, h, _ = p["magnet_connector_mm"]
    c = p["side_clearance_mm"]
    half = span_box(-r_out - 1, r_out + 1, -r_out - 1, 0, -r_out - 1, r_out + 1)
    sphere = lambda r: cq.Workplane("XY").sphere(r)
    skin = (sphere(r_out).cut(sphere(r_skin))
            .cut(span_box(r_skin - 1, r_out + 1, -(w/2 + c), w/2 + c, -(h/2 + c), h/2 + c))
            .intersect(half))
    pocket = cq.Workplane("XY").add(cq.Solid.makeCylinder(
        holder_radius + 0.5, r_out, cq.Vector(r_core - 2, 0, 0), cq.Vector(1, 0, 0)))
    liner = sphere(r_skin).cut(sphere(r_core)).cut(pocket).intersect(half)
    return {"skin_half_preview": skin, "liner_half_preview": liner}


def validate_parts(parts):
    report = {"solids": {}, "intersections_mm3": {}}
    for name, part in parts.items():
        shape, solids = part.val(), part.solids().vals()
        if not shape.isValid() or len(solids) != 1 or shape.Volume() <= 0:
            raise ValueError(f"{name}: invalid or disconnected CAD solid")
        report["solids"][name] = {"valid": True, "volume_mm3": round(shape.Volume(), 3),
                                 "bbox_mm": bbox(part)}
    names = list(parts)
    for i, a in enumerate(names):
        for b in names[i+1:]:
            v = intersection_volume(parts[a], parts[b])
            report["intersections_mm3"][f"{a}/{b}"] = round(v, 6)
            if v > 1e-3:
                raise ValueError(f"Collision {a}/{b}: {v:.4f} mm^3")
    return report


def centroid(part):
    return part.val().Center()


def mass_balance(p, parts, cw_center_x):
    m = dict(p["mass_estimates_g"])
    rho = p["petg_density_g_cm3"]*p["petg_effective_fill"]/1000
    masses = {name: parts[name].val().Volume()*rho for name in PRINTED}
    masses.update({"board_envelope": m["board"], "battery_dummy": m["battery"],
                   "motor_dummy": m["motor"], "jst_dummy": m["jst"],
                   "connector_dummy": m["connector"]})
    total = sum(masses.values())
    moment = [sum(masses[n]*getattr(centroid(parts[n]), a) for n in masses) for a in "xyz"]
    cg = [v/total for v in moment]
    required = max(0.0, -moment[0]/cw_center_x) if cw_center_x else 0.0
    cap = parts["counterweight_dummy"].val().Volume()*p["brass_density_g_cm3"]/1000
    used = min(required, cap)
    total2 = total + used
    cg2 = [(moment[0] + used*cw_center_x)/total2, moment[1]/total2, moment[2]/total2]
    return {"assumption": "Planning estimate: PETG parts at density x effective fill, "
                          "electronics from mass_estimates_g. Not weighed.",
            "part_masses_g": {k: round(v, 2) for k, v in masses.items()},
            "total_without_counterweight_g": round(total, 2),
            "cg_without_counterweight_mm": [round(v, 2) for v in cg],
            "brass_needed_to_centre_x_g": round(required, 2),
            "brass_pocket_capacity_g": round(cap, 2),
            "cg_with_counterweight_mm": [round(v, 2) for v in cg2],
            "note": "Skin, liner foam, glue and wires are excluded; re-check by weighing."}


def export_part(part, folder, name):
    cq.exporters.export(part, str(folder / f"{name}.step"))
    cq.exporters.export(part, str(folder / f"{name}.stl"), tolerance=0.05, angularTolerance=0.1)
    imported = cq.importers.importStep(str(folder / f"{name}.step"))
    expected = part.val().Volume()
    if not imported.val().isValid() or abs(imported.val().Volume() - expected) > max(0.01, expected*5e-6):
        raise ValueError(f"STEP round-trip failed: {name}")


def export_print_stl(part, folder, name):
    if name == "lid":
        part = part.rotate((0, 0, 0), (1, 0, 0), 180)      # flat outer face down
    elif name == "connector_holder":
        part = part.rotate((0, 0, 0), (0, 1, 0), -90)      # flat back face down
    lowest = min(v.Center().z for v in part.vertices().vals())
    if name == "connector_holder":
        verts, _ = part.val().tessellate(0.02, 0.1)
        lowest = min(v.z for v in verts)
    part = part.translate((0, 0, -lowest))
    folder.mkdir(parents=True, exist_ok=True)
    cq.exporters.export(part, str(folder / f"{name}.stl"), tolerance=0.05, angularTolerance=0.1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--params", type=Path, default=HERE / "h02_case_parameters.json")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    p = json.loads(args.params.read_text())
    validate_parameters(p)

    case_parts, geom = build_case(p)
    cz = geom["closed_height"]/2          # ball centre = case bounding-box centre
    shift = (0, 0, -cz)
    parts = {n: s.translate(shift) for n, s in case_parts.items()}
    holder, connector, conn_info = build_connector(p)
    parts["connector_holder"] = holder
    parts["connector_dummy"] = connector

    report = {"revision": p["revision"], "units": "mm", "status": p["status"],
              "coordinates": "Origin = ball centre; +X = charging connector; case centred on its bounding box.",
              "physical_measurements_verified": False, "powered_use_approved": False}
    report["validation"] = validate_parts(parts)

    # Fastener vs cell: every boss must keep its distance from the cell envelope.
    cell = parts["battery_dummy"].val()
    boss_d = [round(b.translate(shift).val().distance(cell), 3) for b in geom["boss_solids"]]
    if min(boss_d) < p["min_screw_to_cell_mm"]:
        raise ValueError(f"Screw boss {min(boss_d)} mm from cell < {p['min_screw_to_cell_mm']} mm")
    holder_gap = round(parts["connector_holder"].val().distance(parts["base"].val()), 3)

    case_r = max(max_radius(parts[n]) for n in ("base", "lid"))
    checks = []
    for d in p["ball_diameter_candidates_mm"]:
        core_r = d/2 - p["assumed_skin_mm"] - p["assumed_liner_mm"]
        checks.append({"ball_diameter_mm": d, "core_radius_mm": core_r,
                       "case_max_radius_mm": round(case_r, 3),
                       "fits": case_r <= core_r,
                       "margin_mm": round(core_r - case_r, 3)})
    conn_r = max(max_radius(parts["connector_dummy"]), 0)
    holder_r = max_radius(parts["connector_holder"])
    if conn_r > p["ball_diameter_mm"]/2 + 0.02:
        raise ValueError("Connector protrudes beyond the ball surface")
    if holder_r > conn_info["skin_inner_radius_mm"] + 0.02:
        raise ValueError("Connector holder intrudes into the skin")

    report["case"] = {
        "closed_outer_mm": [round(geom["L"], 3), round(geom["W"], 3), round(geom["closed_height"], 3)],
        "counterweight_cup_extends_to_x_mm": round(geom["cup_x0"], 3),
        "shelf_z_case_mm": round(geom["tray_z"], 3),
        "board_z_case_mm": round(geom["board_z"], 3),
        "boss_to_cell_min_distance_mm": min(boss_d),
        "boss_length_mm": round(geom["height"] - p["floor_mm"], 3),
        "sphere_checks": checks,
    }
    report["connector"] = {**conn_info,
                           "connector_max_radius_mm": round(conn_r, 3),
                           "holder_max_radius_mm": round(holder_r, 3),
                           "holder_to_case_gap_mm": holder_gap,
                           "mount": "Holder floats in the liner behind the skin; joined to the case only by slack leads to the board 5V(VBUS) and GND pins."}
    report["mass_balance"] = mass_balance(p, parts, geom["counterweight_center_x"])

    out = args.output
    out.mkdir(parents=True, exist_ok=True)
    colors = {"base": (0.60, 0.68, 0.80), "lid": (0.42, 0.50, 0.66), "shelf": (0.70, 0.77, 0.85),
              "connector_holder": (0.55, 0.62, 0.72), "board_envelope": (0.10, 0.61, 0.43),
              "battery_dummy": (0.98, 0.59, 0.22), "jst_dummy": (0.95, 0.95, 0.92),
              "motor_dummy": (0.55, 0.55, 0.58), "connector_dummy": (0.15, 0.17, 0.20),
              "counterweight_dummy": (0.80, 0.64, 0.25)}
    assembly = cq.Assembly(name="H0.2_B_stacked_magnetic")
    for name, part in parts.items():
        export_part(part, out, name)
        if name in PRINTED:
            export_print_stl(part, out / "print_stl", name)
        assembly.add(part, name=name, color=cq.Color(*colors[name]))
    assembly.export(str(out / "assembly.step"))
    preview = out / "preview_only"
    preview.mkdir(exist_ok=True)
    for name, shell in build_preview_shells(p, p["connector_holder_radius_mm"]).items():
        cq.exporters.export(shell, str(preview / f"{name}.stl"), tolerance=0.1, angularTolerance=0.15)
    report["preview_only"] = "Half shells of the ASSUMED 4 mm skin and 8 mm liner for renders; not manufacturing files."
    report["files"] = [f"{n}.step" for n in parts]
    report["print_stl"] = {"directory": "print_stl", "parts": list(PRINTED),
                           "orientation": "base/shelf bottom down, lid outer face down, holder flat back down"}
    report["source_hashes"] = {path.name: hashlib.sha256(path.read_bytes()).hexdigest()
                               for path in (Path(__file__), args.params)}
    (out / "validation.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({k: report[k] for k in ("case", "connector", "mass_balance")},
                     indent=1, ensure_ascii=False))


if __name__ == "__main__":
    main()
