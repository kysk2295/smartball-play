#!/usr/bin/env python3
"""SmartBall H0.3W: H0.3 ball with the magnetic connector replaced by an
inductive receiver coil under a closed skin, plus a charging dock (cradle).
Ball-centre coordinates, +X = coil side (rests down in the dock), units mm."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path

import cadquery as cq

import build_h02_case as h02
import build_h03_ball as h03
from build_h02_case import span_box

HERE = Path(__file__).resolve().parent
DEFAULT_OUTPUT = HERE.parent / "exports" / "H0.3W"
PRINTED_RIGID = ("base", "shelf", "lid", "coil_holder", "dock_body", "dock_bottom")
RENAME = {"connector_holder": "coil_holder"}


def load_params(path):
    q = json.loads(path.read_text())
    p = h03.load_params(path.parent / q["base_parameters"])
    p.update({k: v for k, v in q.items() if k != "provenance"})
    p["provenance"] = {**p.get("provenance", {}), **q.get("provenance", {})}
    return p


def x_cylinder(radius, x0, x1):
    return cq.Workplane("XY").add(cq.Solid.makeCylinder(
        radius, x1 - x0, cq.Vector(x0, 0, 0), cq.Vector(1, 0, 0)))


def capped_cylinder(radius, x0, sphere_r):
    """Cylinder along +X from x0, capped by the sphere of radius sphere_r (revolved, valid B-rep)."""
    edge_x = math.sqrt(sphere_r**2 - radius**2)
    mid = math.asin(radius/sphere_r)/2
    return (cq.Workplane("XY").moveTo(x0, 0).lineTo(x0, radius).lineTo(edge_x, radius)
            .threePointArc((sphere_r*math.cos(mid), sphere_r*math.sin(mid)), (sphere_r, 0))
            .close().revolve(360, (0, 0, 0), (1, 0, 0)))


def build_receiver(p):
    """Coil holder sitting in a thinned-skin pocket; coil face parallel to the dock."""
    r_out = p["ball_diameter_mm"]/2
    r_thin = r_out - p["skin_thin_at_coil_mm"]
    coil_d, coil_t = p["rx_coil_mm"]
    rc = coil_d/2
    c = p["side_clearance_mm"]
    rh = rc + p["coil_holder_side_wall_mm"]
    # The thinnest cover over the coil is at its rim, where the sphere is lowest.
    coil_front = math.sqrt(r_thin**2 - (rc + c)**2) - p["coil_cover_min_mm"]
    coil_back = coil_front - coil_t
    holder_back = coil_back - p["coil_holder_back_wall_mm"]
    bw, bh, bt = p["rx_board_mm"]
    board_back = holder_back - bt

    holder = capped_cylinder(rh, holder_back, r_thin)
    holder = holder.cut(x_cylinder(rc + c, coil_back, coil_front))
    holder = holder.cut(cq.Workplane("XY").add(cq.Solid.makeCylinder(
        1.0, coil_back - holder_back + 0.02, cq.Vector(holder_back - 0.01, 0, -bh/2 + 2),
        cq.Vector(1, 0, 0))))
    coil = x_cylinder(rc, coil_back, coil_front)
    board = span_box(board_back, holder_back, -bw/2, bw/2, -bh/2, bh/2)
    info = {"coil_front_x_mm": round(coil_front, 3), "coil_back_x_mm": round(coil_back, 3),
            "holder_radius_mm": rh, "holder_back_x_mm": round(holder_back, 3),
            "board_back_x_mm": round(board_back, 3),
            "skin_over_coil_mm": p["skin_thin_at_coil_mm"],
            "coil_centre_to_ball_surface_mm": round(r_out - coil_front, 3)}
    return holder, coil, board, info, rh, board_back


def build_dock(p):
    """Cradle along +X: spherical cup, floor, transmitter coil and board pocket."""
    r_out = p["ball_diameter_mm"]/2
    R = p["dock_radius_mm"]
    cup = r_out + p["dock_cup_clearance_mm"]
    rim = p["dock_rim_x_mm"]
    tx_d, tx_t = p["tx_coil_mm"]
    tw, th, tt = p["tx_board_mm"]
    c = p["side_clearance_mm"]
    coil_front = cup + p["dock_floor_mm"]
    coil_back = coil_front + tx_t
    open_x = coil_front + p["dock_pocket_depth_mm"]
    if coil_back + tt > open_x:
        raise ValueError("Dock pocket too shallow for the transmitter coil and board")
    rim_wall = R - math.sqrt(cup**2 - rim**2)
    if rim_wall < 2.0:
        raise ValueError(f"Dock rim wall {rim_wall:.2f} mm is too thin")

    # Revolved (x, r) profile: outer wall, flat underside, spherical cup.
    rim_r = math.sqrt(cup**2 - rim**2)
    mid = math.acos(rim/cup)/2
    body = (cq.Workplane("XY").moveTo(rim, R).lineTo(open_x, R).lineTo(open_x, 0)
            .lineTo(cup, 0).threePointArc((cup*math.cos(mid), cup*math.sin(mid)), (rim, rim_r))
            .close().revolve(360, (0, 0, 0), (1, 0, 0)))
    body = body.cut(x_cylinder(tx_d/2 + c, coil_front, open_x + 0.01))
    body = body.cut(span_box(coil_back, open_x + 0.01, -(tw/2 + c), tw/2 + c,
                             -(th/2 + c), th/2 + c))
    uw, uh = p["usb_slot_mm"]
    body = body.cut(span_box(open_x - uh - 0.5, open_x + 0.01, tw/2 - 1, R + 1, -uw/2, uw/2))
    plate = p["dock_bottom_plate_mm"]
    bottom = x_cylinder(R, open_x, open_x + plate)

    def at(radius, deg):
        a = math.radians(deg)          # angle in the Y-Z plane; 0 deg = +Y (USB side)
        return radius*math.cos(a), radius*math.sin(a)

    # Bottom plate: 3 self-tapping screws into pilot holes in the body,
    # counterbored from the table side so the heads sit below the feet.
    pilot_d, pilot_depth = p["dock_pilot_mm"]
    cb_d, cb_depth = p["dock_counterbore_mm"]
    for deg in p["dock_screw_angles_deg"]:
        y, z = at(p["dock_screw_radius_mm"], deg)
        body = body.cut(x_cylinder(pilot_d/2, open_x - pilot_depth, open_x + 0.01).translate((0, y, z)))
        bottom = bottom.cut(x_cylinder(p["dock_clearance_hole_mm"]/2, open_x - 0.01,
                                       open_x + plate + 0.01).translate((0, y, z)))
        bottom = bottom.cut(x_cylinder(cb_d/2, open_x + plate - cb_depth,
                                       open_x + plate + 0.01).translate((0, y, z)))
    # Shallow recesses for stick-on rubber feet.
    foot_d, foot_depth = p["dock_feet_mm"]
    for deg in p["dock_feet_angles_deg"]:
        y, z = at(p["dock_feet_radius_mm"], deg)
        bottom = bottom.cut(x_cylinder(foot_d/2, open_x + plate - foot_depth,
                                       open_x + plate + 0.01).translate((0, y, z)))
    # Side window so the transmitter board's status LED shows through.
    wy, wz = at(1.0, p["dock_window_angle_deg"])
    body = body.cut(cq.Workplane("XY").add(cq.Solid.makeCylinder(
        p["dock_window_mm"]/2, R, cq.Vector(coil_back + tt/2, wy*(tw/2 - 1), wz*(th/2 - 1)),
        cq.Vector(0, wy, wz))))
    if cb_depth >= plate - 0.8 or foot_depth >= plate - 0.8:
        raise ValueError("Dock bottom plate too thin for the counterbores / feet")

    tx_coil = x_cylinder(tx_d/2, coil_front, coil_back)
    tx_board = span_box(coil_back, coil_back + tt, -tw/2, tw/2, -th/2, th/2)
    info = {"cup_radius_mm": cup, "rim_x_mm": rim, "rim_wall_mm": round(rim_wall, 2),
            "bottom_fixing": f"{len(p['dock_screw_angles_deg'])} x M2 self-tapping, pilot "
                             f"{pilot_d} mm x {pilot_depth} mm, counterbore {cb_d} x {cb_depth} mm",
            "feet": f"{len(p['dock_feet_angles_deg'])} recesses {foot_d} x {foot_depth} mm",
            "status_window_mm": p["dock_window_mm"],
            "tx_coil_front_x_mm": round(coil_front, 3),
            "height_mm": round(open_x + p["dock_bottom_plate_mm"] - rim, 2),
            "diameter_mm": 2*R,
            "ball_bottom_above_table_mm": round(open_x + p["dock_bottom_plate_mm"] - r_out, 2)}
    return {"dock_body": body, "dock_bottom": bottom,
            "tx_coil_dummy": tx_coil, "tx_board_dummy": tx_board}, info


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--params", type=Path, default=HERE / "h03w_wireless_parameters.json")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    p = load_params(args.params)
    h02.validate_parameters(p)

    case_parts, geom = h02.build_case(p)
    cz = geom["closed_height"]/2
    parts = {n: s.translate((0, 0, -cz)) for n, s in case_parts.items()}
    holder, coil, board, rx_info, rh, board_back = build_receiver(p)
    parts["connector_holder"] = holder
    parts["rx_coil_dummy"], parts["rx_board_dummy"] = coil, board
    features = h03.add_case_features(p, parts, geom, cz)

    # The liner cavity reuses the H0.3 holder pocket, sized to the coil holder + board.
    p["connector_holder_radius_mm"] = rh
    p["connector_holder_back_x_mm"] = board_back
    core, port_z = h03.cavity(p, geom, parts)
    ball = h03.build_ball(p, core, skin_hole=False)
    r_out = p["ball_diameter_mm"]/2
    pocket = capped_cylinder(rh + p["side_clearance_mm"], r_out - p["assumed_skin_mm"] - 8,
                             r_out - p["skin_thin_at_coil_mm"])
    # Orientation mark: a shallow ring at -X, i.e. on top when the coil side rests in the dock.
    mr, mw, md = p["orientation_mark_mm"]
    r0, r1 = mr - mw/2, mr + mw/2
    x_in = -math.sqrt((r_out - md)**2 - r1**2)
    mark = (cq.Workplane("XY").moveTo(-r_out - 1, r0).lineTo(x_in, r0).lineTo(x_in, r1)
            .lineTo(-r_out - 1, r1).close().revolve(360, (0, 0, 0), (1, 0, 0)))
    for n in ("skin_bottom", "skin_top"):
        ball[n] = ball[n].cut(pocket).cut(mark)
    dock, dock_info = build_dock(p)

    report = {"revision": p["revision"], "units": "mm", "status": p["status"],
              "coordinates": "Origin = ball centre; +X = receiver coil (down in the dock); equator split at Z=0.",
              "physical_measurements_verified": False, "powered_use_approved": False,
              "case_features": features}
    report["validation"] = h02.validate_parts({**parts, **ball, **dock})

    cell = parts["battery_dummy"].val()
    boss_d = [round(b.translate((0, 0, -cz)).val().distance(cell), 3) for b in geom["boss_solids"]]
    if min(boss_d) < p["min_screw_to_cell_mm"]:
        raise ValueError("Screw boss too close to the cell")
    for name in ("connector_holder", "rx_coil_dummy", *h03.BALL_PARTS):
        src = parts if name in parts else ball
        if h02.max_radius(src[name]) > r_out + 0.02:
            raise ValueError(f"{name} exceeds ball diameter")
    gap = dock_info["tx_coil_front_x_mm"] - rx_info["coil_front_x_mm"]
    report["fit"] = {"boss_to_cell_min_distance_mm": min(boss_d),
                     "lead_channel_centre_z_mm": round(port_z, 2),
                     "receiver": rx_info, "dock": dock_info,
                     "coil_to_coil_gap_mm": round(gap, 3),
                     "skin_hole": "none (closed skin)"}

    p["mass_estimates_g"] = {**p["mass_estimates_g"], "connector": p["wireless_mass_g"]["rx_coil_and_board"]}
    mparts = {**parts, "connector_dummy": coil.union(board)}
    mb = h02.mass_balance(p, mparts, geom["counterweight_center_x"])
    vol = {n: ball[n].val().Volume()/1000 for n in h03.BALL_PARTS}
    liner_cm3 = vol["liner_bottom"] + vol["liner_top"]
    skin_cm3 = vol["skin_bottom"] + vol["skin_top"]
    brass = min(mb["brass_needed_to_centre_x_g"], mb["brass_pocket_capacity_g"])
    core_g = mb["total_without_counterweight_g"] + brass + p["driver_board_g"] + p["led_modules_g"]
    report["mass"] = {"core_g": round(core_g, 1),
                      "foam_ball_route_g": round(core_g + (liner_cm3 + skin_cm3)*p["foam_density_g_cm3"], 1),
                      "case_balance": mb,
                      "note": "Planning estimate only; coil+receiver board assumed 3.0 g."}

    out = args.output
    out.mkdir(parents=True, exist_ok=True)
    colors = {"base": (0.60, 0.68, 0.80), "lid": (0.42, 0.50, 0.66), "shelf": (0.70, 0.77, 0.85),
              "coil_holder": (0.55, 0.62, 0.72), "board_envelope": (0.10, 0.61, 0.43),
              "battery_dummy": (0.98, 0.59, 0.22), "jst_dummy": (0.95, 0.95, 0.92),
              "motor_dummy": (0.55, 0.55, 0.58), "rx_coil_dummy": (0.72, 0.45, 0.20),
              "rx_board_dummy": (0.15, 0.40, 0.25), "counterweight_dummy": (0.80, 0.64, 0.25),
              "driver_dummy": (0.20, 0.45, 0.30), "led_top_dummy": (0.96, 0.96, 0.96),
              "led_bottom_dummy": (0.96, 0.96, 0.96), "liner_bottom": (0.97, 0.80, 0.42),
              "liner_top": (0.97, 0.80, 0.42), "skin_bottom": (0.13, 0.30, 0.52),
              "skin_top": (0.13, 0.30, 0.52), "dock_body": (0.90, 0.90, 0.88),
              "dock_bottom": (0.75, 0.75, 0.73), "tx_coil_dummy": (0.72, 0.45, 0.20),
              "tx_board_dummy": (0.15, 0.40, 0.25)}
    named = {RENAME.get(n, n): s for n, s in {**parts, **ball, **dock}.items()}
    assembly = cq.Assembly(name="H0.3W_ball_and_dock")
    for name, part in named.items():
        h02.export_part(part, out, name)
        assembly.add(part, name=name, color=cq.Color(*colors[name]))
    assembly.export(str(out / "assembly.step"))

    rigid = out / "print_stl" / "rigid_PETG"
    rigid.mkdir(parents=True, exist_ok=True)
    for name in PRINTED_RIGID:
        part = named[name]
        if name == "lid":
            part = part.rotate((0, 0, 0), (1, 0, 0), 180)
        elif name == "coil_holder":
            part = part.rotate((0, 0, 0), (0, 1, 0), -90)   # flat back down
        elif name in ("dock_body", "dock_bottom"):
            part = part.rotate((0, 0, 0), (0, 1, 0), 90)    # table side down
        verts, _ = part.val().tessellate(0.05, 0.1)
        part = part.translate((0, 0, -min(v.z for v in verts)))
        cq.exporters.export(part, str(rigid / f"{name}.stl"), tolerance=0.05, angularTolerance=0.1)
    preview = out / "preview_only"
    preview.mkdir(exist_ok=True)
    for name, part in h03.preview_halves(ball).items():
        cq.exporters.export(part, str(preview / f"{name}.stl"), tolerance=0.08, angularTolerance=0.12)
    half = span_box(-80, 80, -80, 0, -80, 80)
    for name in ("dock_body", "coil_holder"):
        cq.exporters.export(named[name].intersect(half), str(preview / f"{name}_cut.stl"),
                            tolerance=0.05, angularTolerance=0.1)
    report["files"] = {"step": [f"{n}.step" for n in named],
                       "rigid_print": f"print_stl/rigid_PETG: {', '.join(PRINTED_RIGID)}"}
    report["source_hashes"] = {f.name: hashlib.sha256(f.read_bytes()).hexdigest()
                               for f in (Path(__file__), Path(h03.__file__), Path(h02.__file__),
                                         args.params)}
    (out / "validation.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({k: report[k] for k in ("fit", "mass")}, indent=1, ensure_ascii=False))


if __name__ == "__main__":
    main()
