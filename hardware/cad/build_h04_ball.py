#!/usr/bin/env python3
"""SmartBall H0.4: H0.3W (wireless coil + dock, shared core) with a printed
translucent-TPU liner and skin, no light cones (the lattice diffuses light),
two extra LED pods on the +/-Y case walls, a lid post pressing the vibration
motor, and TPU test coupons.
Ball-centre coordinates, +X = receiver coil (down in the dock), units mm."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path

import cadquery as cq

import build_h02_case as h02
import build_h03_ball as h03
import build_h03w_wireless as h3w
from build_h02_case import EPS, span_box, cylinder

HERE = Path(__file__).resolve().parent
DEFAULT_OUTPUT = HERE.parent / "exports" / "H0.4"
PRINTED_RIGID = ("base", "shelf", "lid", "coil_holder", "dock_body", "dock_bottom")
RENAME = {"connector_holder": "coil_holder"}


def load_params(path):
    q = json.loads(path.read_text())
    p = h3w.load_params(path.parent / q["base_parameters"])
    p.update({k: v for k, v in q.items() if k != "provenance"})
    p["provenance"] = {**p.get("provenance", {}), **q.get("provenance", {})}
    return p


def add_side_pods(p, parts, geom, cz):
    """LED pods on the +/-Y case walls; returns the liner cavity extension."""
    ml, mw, mh = p["led_module_mm"]            # module: length (X), width (Z), height (Y)
    bl, bw, bh = p["led_pod_boss_mm"]
    c = p["side_clearance_mm"]
    cl = p["liner_cavity_clearance_mm"]
    W, H = geom["W"], geom["closed_height"]
    wall = p["wall_mm"]
    x0 = p["side_led_pod_x_mm"]
    z0 = min(geom["board_z"] - cz + 3.0, H/2 - bw/2 - 0.5)
    hole_d = p["side_led_wire_hole_mm"]
    extra = None
    info = []
    for sign, name in ((1, "led_side_pos_dummy"), (-1, "led_side_neg_dummy")):
        face = sign*W/2
        y0, y1 = sorted((face - sign*EPS, face + sign*bh))
        boss = span_box(x0 - bl/2, x0 + bl/2, y0, y1, z0 - bw/2, z0 + bw/2)
        outer = face + sign*bh
        py0, py1 = sorted((outer - sign*mh, outer + sign*1))
        pocket = span_box(x0 - (ml/2 + c), x0 + ml/2 + c, py0, py1, z0 - (mw/2 + c), z0 + mw/2 + c)
        floor_t = abs(outer - sign*mh - (face - sign*wall))
        if floor_t < p["led_pod_floor_mm"] - 1e-6:
            raise ValueError("Side LED pocket breaks through the wall")
        hole = cq.Workplane("XY").add(cq.Solid.makeCylinder(
            hole_d/2, wall + bh + 2, cq.Vector(x0, face - sign*(wall + 1), z0), cq.Vector(0, sign, 0)))
        parts["base"] = parts["base"].union(boss).cut(pocket).cut(hole)
        my0, my1 = sorted((outer - sign*mh, outer))
        parts[name] = span_box(x0 - ml/2, x0 + ml/2, my0, my1, z0 - mw/2, z0 + mw/2)
        cy0, cy1 = sorted((face - sign*1, outer + sign*cl))
        cav = span_box(x0 - bl/2 - cl, x0 + bl/2 + cl, cy0, cy1, z0 - bw/2 - cl, z0 + bw/2 + cl)
        extra = cav if extra is None else extra.union(cav)
        info.append({"side": "+Y" if sign > 0 else "-Y", "centre_mm": [x0, round(outer, 2), round(z0, 2)]})
    return extra, info


def add_motor_post(p, parts, geom, cz):
    """Post from the lid underside down onto the motor through foam tape."""
    r, gap = p["motor_press_post"]
    md, mt = p["motor_mm"]
    board_z = geom["board_z"] - cz
    lid_under = geom["height"] - cz
    top = board_z + mt + gap
    if top >= lid_under:
        raise ValueError("No room for the motor press post")
    post = cylinder(min(r, md/2 - 0.5), lid_under - top + EPS, (geom["motor_cx"], 0, top))
    parts["lid"] = parts["lid"].union(post)
    return {"post_radius_mm": min(r, md/2 - 0.5), "tape_gap_mm": gap, "length_mm": round(lid_under - top, 2)}


def coupons(p):
    """Liner-thickness plate with LED-module and coin-motor pockets underneath, and a skin plate."""
    cx, cy = p["coupon_mm"]
    t = p["coupon_liner_thickness_mm"]
    ml, mw, mh = p["led_module_mm"]
    md, mt = p["motor_mm"]
    c = p["side_clearance_mm"]
    liner = span_box(-cx/2, cx/2, -cy/2, cy/2, 0, t)
    lo, mo = -p["coupon_pocket_spacing_mm"], p["coupon_pocket_spacing_mm"]   # LED left, motor right
    liner = liner.cut(span_box(lo - (ml/2 + c), lo + ml/2 + c, -(mw/2 + c), mw/2 + c, -1, mh + c))
    liner = liner.cut(cylinder(md/2 + c, mt + c + 1, (mo, 0, -1)))
    skin = span_box(-cx/2, cx/2, -cy/2, cy/2, 0, p["assumed_skin_mm"])
    return liner, skin, round(t, 2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--params", type=Path, default=HERE / "h04_ball_parameters.json")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    p = load_params(args.params)
    h02.validate_parameters(p)

    case_parts, geom = h02.build_case(p)
    cz = geom["closed_height"]/2
    parts = {n: s.translate((0, 0, -cz)) for n, s in case_parts.items()}
    holder, coil, board, rx_info, rh, board_back = h3w.build_receiver(p)
    parts["connector_holder"] = holder
    parts["rx_coil_dummy"], parts["rx_board_dummy"] = coil, board
    features = h03.add_case_features(p, parts, geom, cz)
    side_cav, side_info = add_side_pods(p, parts, geom, cz)
    features["side_led_pods"] = side_info
    features["motor_press_post"] = add_motor_post(p, parts, geom, cz)

    p["connector_holder_radius_mm"] = rh
    p["connector_holder_back_x_mm"] = board_back
    core, port_z = h03.cavity(p, geom, parts)
    core = core.union(side_cav)
    ball = h03.build_ball(p, core, skin_hole=False)
    r_out = p["ball_diameter_mm"]/2
    pocket = h3w.capped_cylinder(rh + p["side_clearance_mm"], r_out - p["assumed_skin_mm"] - 8,
                                 r_out - p["skin_thin_at_coil_mm"])
    mr, mw, md = p["orientation_mark_mm"]
    r0, r1 = mr - mw/2, mr + mw/2
    x_in = -math.sqrt((r_out - md)**2 - r1**2)
    mark = (cq.Workplane("XY").moveTo(-r_out - 1, r0).lineTo(x_in, r0).lineTo(x_in, r1)
            .lineTo(-r_out - 1, r1).close().revolve(360, (0, 0, 0), (1, 0, 0)))
    for n in ("skin_bottom", "skin_top"):
        ball[n] = ball[n].cut(pocket).cut(mark)
    dock, dock_info = h3w.build_dock(p)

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
    min_liner = min(ball[n].val().distance(parts[m].val())
                    for n in ("liner_bottom", "liner_top") for m in ("base", "lid"))
    gap = dock_info["tx_coil_front_x_mm"] - rx_info["coil_front_x_mm"]
    report["fit"] = {"boss_to_cell_min_distance_mm": min(boss_d),
                     "liner_to_case_min_gap_mm": round(min_liner, 3),
                     "lead_channel_centre_z_mm": round(port_z, 2),
                     "receiver": rx_info, "dock": dock_info,
                     "coil_to_coil_gap_mm": round(gap, 3), "skin_hole": "none (closed skin)",
                     "light_cones": p["light_cones"],
                     "liner_over_led_mm": {
                         "top_bottom": round(r_out - p["assumed_skin_mm"] - features["led_pods"]["top_face_z_mm"], 1),
                         "sides": round(r_out - p["assumed_skin_mm"] - side_info[0]["centre_mm"][1], 1)}}

    p["mass_estimates_g"] = {**p["mass_estimates_g"], "connector": p["wireless_mass_g"]["rx_coil_and_board"]}
    mparts = {**parts, "connector_dummy": coil.union(board)}
    mb = h02.mass_balance(p, mparts, geom["counterweight_center_x"])
    vol = {n: ball[n].val().Volume()/1000 for n in h03.BALL_PARTS}
    liner_cm3 = vol["liner_bottom"] + vol["liner_top"]
    skin_cm3 = vol["skin_bottom"] + vol["skin_top"]
    brass = min(mb["brass_needed_to_centre_x_g"], mb["brass_pocket_capacity_g"])
    led_extra = p["led_modules_g"]                    # two more pods, same modules
    core_g = (mb["total_without_counterweight_g"] + brass + p["driver_board_g"]
              + p["led_modules_g"] + led_extra)
    rho = p["tpu_density_g_cm3"]
    liner_g = liner_cm3*rho*p["tpu_liner_effective_fill"]
    skin_g = skin_cm3*rho*p["tpu_skin_effective_fill"]
    report["mass"] = {"core_g": round(core_g, 1),
                      "tpu_liner_g": round(liner_g, 1), "tpu_skin_g": round(skin_g, 1),
                      "tpu_ball_g": round(core_g + liner_g + skin_g, 1),
                      "tpu_filament_per_ball_g": round((liner_g + skin_g)*p["tpu_print_waste_factor"], 0),
                      "case_balance": mb,
                      "note": "Planning estimate; side pods are mirror-symmetric in Y so they do not move the X/Y centre."}

    out = args.output
    out.mkdir(parents=True, exist_ok=True)
    colors = {"base": (0.60, 0.68, 0.80), "lid": (0.42, 0.50, 0.66), "shelf": (0.70, 0.77, 0.85),
              "coil_holder": (0.55, 0.62, 0.72), "board_envelope": (0.10, 0.61, 0.43),
              "battery_dummy": (0.98, 0.59, 0.22), "jst_dummy": (0.95, 0.95, 0.92),
              "motor_dummy": (0.55, 0.55, 0.58), "rx_coil_dummy": (0.72, 0.45, 0.20),
              "rx_board_dummy": (0.15, 0.40, 0.25), "counterweight_dummy": (0.80, 0.64, 0.25),
              "driver_dummy": (0.20, 0.45, 0.30), "led_top_dummy": (0.96, 0.96, 0.96),
              "led_bottom_dummy": (0.96, 0.96, 0.96), "led_side_pos_dummy": (0.96, 0.96, 0.96),
              "led_side_neg_dummy": (0.96, 0.96, 0.96), "liner_bottom": (0.92, 0.94, 0.96),
              "liner_top": (0.92, 0.94, 0.96), "skin_bottom": (0.55, 0.72, 0.90),
              "skin_top": (0.55, 0.72, 0.90), "dock_body": (0.90, 0.90, 0.88),
              "dock_bottom": (0.75, 0.75, 0.73), "tx_coil_dummy": (0.72, 0.45, 0.20),
              "tx_board_dummy": (0.15, 0.40, 0.25)}
    named = {RENAME.get(n, n): s for n, s in {**parts, **ball, **dock}.items()}
    assembly = cq.Assembly(name="H0.4_ball_and_dock")
    for name, part in named.items():
        h02.export_part(part, out, name)
        assembly.add(part, name=name, color=cq.Color(*colors[name]))
    assembly.export(str(out / "assembly.step"))

    def flat_export(part, folder, name, rot=None):
        if rot:
            part = part.rotate((0, 0, 0), rot[0], rot[1])
        verts, _ = part.val().tessellate(0.05, 0.1)
        part = part.translate((0, 0, -min(v.z for v in verts)))
        folder.mkdir(parents=True, exist_ok=True)
        cq.exporters.export(part, str(folder / f"{name}.stl"), tolerance=0.05, angularTolerance=0.1)

    rigid = out / "print_stl" / "rigid_PETG"
    rot = {"lid": ((1, 0, 0), 180), "coil_holder": ((0, 1, 0), -90),
           "dock_body": ((0, 1, 0), 90), "dock_bottom": ((0, 1, 0), 90)}
    for name in PRINTED_RIGID:
        flat_export(named[name], rigid, name, rot.get(name))
    tpu = out / "print_stl" / "translucent_TPU"
    for name in h03.BALL_PARTS:
        flat_export(ball[name], tpu, name, ((1, 0, 0), 180) if name.endswith("_top") else None)
    c_liner, c_skin, c_t = coupons(p)
    test = out / "print_stl" / "tpu_test_coupons"
    flat_export(c_liner, test, f"coupon_liner_{p['coupon_mm'][0]:.0f}x{p['coupon_mm'][1]:.0f}x{c_t:g}")
    flat_export(c_skin, test, f"coupon_skin_{p['coupon_mm'][0]:.0f}x{p['coupon_mm'][1]:.0f}x{p['assumed_skin_mm']:g}")
    report["coupons"] = {"liner_thickness_mm": c_t,
                         "pockets": "LED module pocket and coin-motor pocket on the underside",
                         "print": "Same coupon three times: gyroid 10 %, 15 %, 20 %; then compare light, vibration, squeeze."}

    preview = out / "preview_only"
    preview.mkdir(exist_ok=True)
    for name, part in h03.preview_halves(ball).items():
        cq.exporters.export(part, str(preview / f"{name}.stl"), tolerance=0.08, angularTolerance=0.12)
    half = span_box(-80, 80, -80, 0, -80, 80)
    for name in ("dock_body", "coil_holder"):
        cq.exporters.export(named[name].intersect(half), str(preview / f"{name}_cut.stl"),
                            tolerance=0.05, angularTolerance=0.1)
    report["files"] = {"step": [f"{n}.step" for n in named],
                       "rigid_print": f"print_stl/rigid_PETG: {', '.join(PRINTED_RIGID)}",
                       "tpu_print": f"print_stl/translucent_TPU: {', '.join(h03.BALL_PARTS)}",
                       "tpu_test": "print_stl/tpu_test_coupons"}
    report["source_hashes"] = {f.name: hashlib.sha256(f.read_bytes()).hexdigest()
                               for f in (Path(__file__), Path(h3w.__file__), Path(h03.__file__),
                                         Path(h02.__file__), args.params)}
    (out / "validation.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({k: report[k] for k in ("fit", "mass", "coupons")}, indent=1, ensure_ascii=False))


if __name__ == "__main__":
    main()
