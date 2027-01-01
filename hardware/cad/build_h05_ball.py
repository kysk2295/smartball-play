#!/usr/bin/env python3
"""SmartBall H0.5: H0.4 plus a 702030 (400 mAh) cell, a speaker behind a skin
grille, an amplifier board on the lid, a power-only USB-C port closed by a flush
TPU plug (wired + wireless charging share the 5 V pin through diodes), and the
liner + skin of each half merged into one printed TPU hemisphere.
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
import build_h04_ball as h04
from build_h02_case import span_box, cylinder

HERE = Path(__file__).resolve().parent
DEFAULT_OUTPUT = HERE.parent / "exports" / "H0.5"
PRINTED_RIGID = ("base", "shelf", "lid", "coil_holder", "dock_body", "dock_bottom")
RENAME = {"connector_holder": "coil_holder"}


def load_params(path):
    q = json.loads(path.read_text())
    base = path.parent / q["base_parameters"]
    p = h04.load_params(base) if base.name == "h04_ball_parameters.json" else load_params(base)
    p.update({k: v for k, v in q.items() if k != "provenance"})
    p["provenance"] = {**p.get("provenance", {}), **q.get("provenance", {})}
    return p


def tilt(shape, elevation_deg):
    """Shapes are modelled pointing out along -X; tilt them toward +Z (positive) or -Z."""
    return shape.rotate((0, 0, 0), (0, 1, 0), elevation_deg)


def radial_point(r, elevation_deg):
    a = math.radians(elevation_deg)
    return (-r*math.cos(a), 0.0, r*math.sin(a))


def build_speaker(p):
    d, t = p["speaker_mm"]
    front = p["speaker_front_radius_mm"]
    r_skin = p["ball_diameter_mm"]/2 - p["assumed_skin_mm"]
    c = p["side_clearance_mm"]
    el = p["speaker_elevation_deg"]
    spk = cq.Workplane("XY").add(cq.Solid.makeCylinder(d/2, t, cq.Vector(-front, 0, 0), cq.Vector(1, 0, 0)))
    pocket = cq.Workplane("XY").add(cq.Solid.makeCylinder(
        d/2 + c, r_skin - (front - t) + 1.0, cq.Vector(-(r_skin + 0.0), 0, 0), cq.Vector(1, 0, 0)))
    pocket = pocket.union(span_box(-(front - t) - 0.5, -(front - t) + 6, -2, 2, -2, 2))  # lead exit inward
    hd, ring = p["speaker_grille_hole_mm"], p["speaker_grille_ring_mm"]
    holes = None
    for k in range(7):
        y, z = (0.0, 0.0) if k == 0 else (ring*math.cos(k*math.pi/3), ring*math.sin(k*math.pi/3))
        h = cq.Workplane("XY").add(cq.Solid.makeCylinder(
            hd/2, 8, cq.Vector(-(r_skin + 6), y, z), cq.Vector(1, 0, 0)))
        holes = h if holes is None else holes.union(h)
    return tilt(spk, el), tilt(pocket, el), tilt(holes, el)


def build_usb(p):
    depth, w, h = p["usb_module_mm"]
    ow, oh = p["usb_opening_mm"]
    r_out = p["ball_diameter_mm"]/2
    r_skin = r_out - p["assumed_skin_mm"]
    c = p["side_clearance_mm"]
    el = -p["usb_elevation_deg"]
    fr = p["usb_opening_corner_radius_mm"]
    pc = p["usb_plug_clearance_mm"]
    pw, ph = ow - 2*pc, oh - 2*pc
    lip, lip_t = p["usb_plug_flange_mm"]       # retaining flange: overhang under the skin, thickness
    fw, fh = pw + 2*lip, ph + 2*lip
    flange_out = math.sqrt(r_skin**2 - (fw/2)**2 - (fh/2)**2) - 0.1   # flange corners stay under the skin
    flange_in = flange_out - lip_t
    mf = flange_in - 0.2                       # receptacle mouth sits just behind the flange
    module = span_box(-mf, -(mf - depth), -w/2, w/2, -h/2, h/2)
    pocket = span_box(-(r_skin + 0.01), -(mf - depth) + c + 4, -(w/2 + c), w/2 + c, -(h/2 + c), h/2 + c)
    pocket = pocket.union(span_box(-(r_skin + 0.01), -(flange_in - 0.3), -(fw/2 + c), fw/2 + c,
                                   -(fh/2 + c), fh/2 + c).edges("|X").fillet(fr + lip))
    opening = (span_box(-(r_out + 2), -(r_skin - 1.0), -ow/2, ow/2, -oh/2, oh/2)
               .edges("|X").fillet(fr))
    # The plug is the piece of skin the opening removes, shrunk by the fit clearance:
    # same material, same spherical outer face, so it reads as part of the ball.
    plug_region = (span_box(-(r_out + 2), -(r_skin - 1.0), -pw/2, pw/2, -ph/2, ph/2)
                   .edges("|X").fillet(fr - pc))
    nw, nd, nh = p["usb_notch_mm"]          # fingernail notch on the plug's lower edge
    notch = span_box(-(r_out + 1), -(r_out - nd), -nw/2, nw/2, -ph/2 - 0.1, -ph/2 + nh)
    # Stem and flange under the skin piece: the flange snaps past the soft TPU skin edge
    # so an impact on the plug cannot push or pop it out.
    stem = (span_box(-(r_skin + 0.6), -flange_in, -pw/2, pw/2, -ph/2, ph/2).edges("|X").fillet(fr - pc))
    flange = (span_box(-flange_out, -flange_in, -fw/2, fw/2, -fh/2, fh/2).edges("|X").fillet(fr + lip - pc))
    info = {"opening_mm": [ow, oh], "corner_radius_mm": fr, "fit_gap_mm": pc,
            "plug": "cut from the skin itself (spherical outer face) + stem + snap flange under the skin",
            "flange_overhang_mm": lip, "flange_thickness_mm": lip_t,
            "module_front_radius_mm": round(mf, 2), "elevation_deg": el}
    return (tilt(module, el), tilt(pocket, el), tilt(opening, el), tilt(plug_region, el),
            tilt(notch, el), tilt(stem.union(flange), el), info)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--params", type=Path, default=HERE / "h05_ball_parameters.json")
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
    side_cav, side_info = h04.add_side_pods(p, parts, geom, cz)
    features["side_led_pods"] = side_info
    features["motor_press_post"] = h04.add_motor_post(p, parts, geom, cz)

    # Amplifier on the lid beside the top LED pod; wires through a lid hole.
    aw, al, at = p["amp_board_mm"]
    lid_top = geom["closed_height"] - cz
    pod_half = p["led_pod_boss_mm"][0]/2
    # +X side of the pod: balances the speaker and USB-C module on the -X side.
    ax0 = pod_half + 0.5
    ax1 = ax0 + aw
    if ax1 > geom["L"]/2:
        raise ValueError("Amplifier board does not fit on the lid")
    parts["amp_dummy"] = span_box(ax0, ax1, -al/2, al/2, lid_top, lid_top + at)
    hole = cylinder(p["amp_wire_hole_mm"]/2, p["lid_mm"] + 2, ((ax0 + ax1)/2, al/2 - 3, lid_top - p["lid_mm"] - 1))
    parts["lid"] = parts["lid"].cut(hole)
    cl = p["liner_cavity_clearance_mm"]
    amp_cav = span_box(ax0 - cl, ax1 + cl, -al/2 - cl, al/2 + cl, lid_top - 1, lid_top + at + cl)

    spk, spk_pocket, grille = build_speaker(p)
    parts["speaker_dummy"] = spk
    usb = p["usb_c_port"]
    if usb:
        usb_mod, usb_pocket, usb_open, plug_region, plug_notch, plug_back, usb_info = build_usb(p)
        parts["usb_dummy"] = usb_mod

    p["connector_holder_radius_mm"] = rh
    p["connector_holder_back_x_mm"] = board_back
    core, port_z = h03.cavity(p, geom, parts)
    core = core.union(side_cav).union(amp_cav).union(spk_pocket)
    if usb:
        core = core.union(usb_pocket)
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
        ball[n] = ball[n].cut(pocket).cut(mark).cut(grille)
    extra_parts = {}
    if usb:
        side = "skin_bottom" if p["usb_elevation_deg"] > 0 else "skin_top"   # port tilts toward -Z
        extra_parts["usb_plug"] = ball[side].intersect(plug_region).union(plug_back).cut(plug_notch)
        for n in ("skin_bottom", "skin_top"):
            ball[n] = ball[n].cut(usb_open)
    shells = {"shell_top": ball["liner_top"].union(ball["skin_top"]),
              "shell_bottom": ball["liner_bottom"].union(ball["skin_bottom"])}
    dock, dock_info = h3w.build_dock(p)

    report = {"revision": p["revision"], "units": "mm", "status": p["status"],
              "coordinates": "Origin = ball centre; +X = receiver coil (down in the dock); equator split at Z=0.",
              "physical_measurements_verified": False, "powered_use_approved": False,
              "case_features": features}
    report["validation"] = h02.validate_parts({**parts, **shells, **extra_parts, **dock})

    cell = parts["battery_dummy"].val()
    boss_d = [round(b.translate((0, 0, -cz)).val().distance(cell), 3) for b in geom["boss_solids"]]
    if min(boss_d) < p["min_screw_to_cell_mm"]:
        raise ValueError("Screw boss too close to the cell")
    for name, part in {**shells, **extra_parts, "speaker_dummy": spk,
                       **({"usb_dummy": parts["usb_dummy"]} if usb else {})}.items():
        if h02.max_radius(part) > r_out + 0.02:
            raise ValueError(f"{name} exceeds ball diameter")
    gap = dock_info["tx_coil_front_x_mm"] - rx_info["coil_front_x_mm"]
    report["fit"] = {"boss_to_cell_min_distance_mm": min(boss_d),
                     "closed_case_mm": [round(geom["L"], 1), round(geom["W"], 1), round(geom["closed_height"], 1)],
                     "receiver": rx_info, "dock": dock_info, "coil_to_coil_gap_mm": round(gap, 3),
                     "speaker": {"centre_mm": [round(v, 1) for v in radial_point(
                         p["speaker_front_radius_mm"] - p["speaker_mm"][1]/2, p["speaker_elevation_deg"])],
                                 "grille_holes": 7},
                     "usb_c": usb_info if usb else "none (wireless dock only)",
                     "amp_board_on_lid_x_mm": [round(ax0, 1), round(ax1, 1)],
                     "print_parts": "2 TPU hemispheres (shell_top, shell_bottom)" + (" + usb_plug" if usb else "")}

    # Mass and balance: case parts from H0.2 rules, plus the new parts at their centres.
    m = p["extra_mass_g"]
    p["mass_estimates_g"] = {**p["mass_estimates_g"], "battery": m["battery"],
                             "connector": p["wireless_mass_g"]["rx_coil_and_board"]}
    mparts = {**parts, "connector_dummy": coil.union(board)}
    mb = h02.mass_balance(p, mparts, geom["counterweight_center_x"])
    extras = {"speaker_dummy": m["speaker"], "amp_dummy": m["amp"],
              **({"usb_dummy": m["usb_module"]} if usb else {}),
              "led_side_pos_dummy": p["led_modules_g"]/2, "led_side_neg_dummy": p["led_modules_g"]/2,
              "led_top_dummy": p["led_modules_g"]/2, "led_bottom_dummy": p["led_modules_g"]/2,
              "driver_dummy": p["driver_board_g"]}
    M = mb["total_without_counterweight_g"]
    mom = [mb["cg_without_counterweight_mm"][i]*M for i in range(3)]
    for n, g in extras.items():
        cen = h02.centroid(parts[n])
        mom = [mom[0] + g*cen.x, mom[1] + g*cen.y, mom[2] + g*cen.z]
        M += g
    cw_x = geom["counterweight_center_x"]
    brass_need = max(0.0, -mom[0]/cw_x)
    brass = min(brass_need, mb["brass_pocket_capacity_g"])
    Mt = M + brass
    cg = [(mom[0] + brass*cw_x)/Mt, mom[1]/Mt, mom[2]/Mt]
    rho = p["tpu_density_g_cm3"]
    vol = {n: ball[n].val().Volume()/1000 for n in h03.BALL_PARTS}
    liner_g = (vol["liner_bottom"] + vol["liner_top"])*rho*p["tpu_liner_effective_fill"]
    skin_g = (vol["skin_bottom"] + vol["skin_top"])*rho*p["tpu_skin_effective_fill"]
    report["mass"] = {"core_and_parts_g": round(Mt, 1), "brass_needed_g": round(brass_need, 2),
                      "brass_pocket_capacity_g": mb["brass_pocket_capacity_g"],
                      "cg_mm": [round(v, 2) for v in cg],
                      "tpu_shells_g": round(liner_g + skin_g, 1),
                      "ball_total_g": round(Mt + liner_g + skin_g + (m["usb_plug"] if usb else 0), 1),
                      "tpu_filament_per_ball_g": round((liner_g + skin_g)*p["tpu_print_waste_factor"], 0),
                      "note": "Planning estimate. Wires, glue and the acoustic membrane are excluded."}

    out = args.output
    out.mkdir(parents=True, exist_ok=True)
    grey, white, green = (0.55, 0.55, 0.58), (0.96, 0.96, 0.96), (0.15, 0.40, 0.25)
    colors = {"base": (0.60, 0.68, 0.80), "lid": (0.42, 0.50, 0.66), "shelf": (0.70, 0.77, 0.85),
              "coil_holder": (0.55, 0.62, 0.72), "board_envelope": (0.10, 0.61, 0.43),
              "battery_dummy": (0.98, 0.59, 0.22), "jst_dummy": (0.95, 0.95, 0.92),
              "motor_dummy": grey, "rx_coil_dummy": (0.72, 0.45, 0.20), "rx_board_dummy": green,
              "counterweight_dummy": (0.80, 0.64, 0.25), "driver_dummy": (0.20, 0.45, 0.30),
              "led_top_dummy": white, "led_bottom_dummy": white, "led_side_pos_dummy": white,
              "led_side_neg_dummy": white, "amp_dummy": (0.10, 0.25, 0.55), "speaker_dummy": (0.20, 0.20, 0.22),
              "usb_dummy": (0.70, 0.70, 0.72), "usb_plug": (0.85, 0.90, 0.96),
              "liner_bottom": (0.92, 0.94, 0.96), "liner_top": (0.92, 0.94, 0.96),
              "skin_bottom": (0.55, 0.72, 0.90), "skin_top": (0.55, 0.72, 0.90),
              "shell_top": (0.75, 0.84, 0.94), "shell_bottom": (0.75, 0.84, 0.94),
              "dock_body": (0.90, 0.90, 0.88), "dock_bottom": (0.75, 0.75, 0.73),
              "tx_coil_dummy": (0.72, 0.45, 0.20), "tx_board_dummy": green}
    named = {RENAME.get(n, n): s for n, s in {**parts, **dock, **extra_parts}.items()}
    assembly = cq.Assembly(name="H0.5_ball_and_dock")
    for name, part in {**named, **shells}.items():
        h02.export_part(part, out, name)
        assembly.add(part, name=name, color=cq.Color(*colors[name]))
    for name, part in ball.items():                      # region references for viewing and the slicer
        h02.export_part(part, out, name)
    assembly.export(str(out / "assembly.step"))

    def flat_export(part, folder, name, rot=None, ref=None):
        if rot:
            part = part.rotate((0, 0, 0), rot[0], rot[1])
            if ref is not None:
                ref = ref.rotate((0, 0, 0), rot[0], rot[1])
        base_shape = ref if ref is not None else part
        verts, _ = base_shape.val().tessellate(0.05, 0.1)
        dz = -min(v.z for v in verts)
        folder.mkdir(parents=True, exist_ok=True)
        cq.exporters.export(part.translate((0, 0, dz)), str(folder / f"{name}.stl"),
                            tolerance=0.05, angularTolerance=0.1)

    rigid = out / "print_stl" / "rigid_PETG"
    rot = {"lid": ((1, 0, 0), 180), "coil_holder": ((0, 1, 0), -90),
           "dock_body": ((0, 1, 0), 90), "dock_bottom": ((0, 1, 0), 90)}
    for name in PRINTED_RIGID:
        flat_export(named[name], rigid, name, rot.get(name))
    tpu = out / "print_stl" / "translucent_TPU"
    for half in ("top", "bottom"):
        r = ((1, 0, 0), 180) if half == "top" else None
        flat_export(shells[f"shell_{half}"], tpu, f"shell_{half}", r)
        # Modifier mesh in the same position: print this region dense (the 4 mm skin).
        flat_export(ball[f"skin_{half}"], tpu, f"modifier_skin_{half}", r, ref=shells[f"shell_{half}"])
    if usb:
        flat_export(extra_parts["usb_plug"], tpu, "usb_plug", ((0, 1, 0), -90 - p["usb_elevation_deg"]))
    c_liner, c_skin, c_t = h04.coupons(p)
    test = out / "print_stl" / "tpu_test_coupons"
    flat_export(c_liner, test, f"coupon_liner_{p['coupon_mm'][0]:.0f}x{p['coupon_mm'][1]:.0f}x{c_t:g}")
    flat_export(c_skin, test, f"coupon_skin_{p['coupon_mm'][0]:.0f}x{p['coupon_mm'][1]:.0f}x{p['assumed_skin_mm']:g}")

    preview = out / "preview_only"
    preview.mkdir(exist_ok=True)
    for name, part in h03.preview_halves(ball).items():
        cq.exporters.export(part, str(preview / f"{name}.stl"), tolerance=0.08, angularTolerance=0.12)
    halfbox = span_box(-80, 80, -80, 0, -80, 80)
    for name in ("dock_body", "coil_holder"):
        cq.exporters.export(named[name].intersect(halfbox), str(preview / f"{name}_cut.stl"),
                            tolerance=0.05, angularTolerance=0.1)
    report["files"] = {"rigid_print": f"print_stl/rigid_PETG: {', '.join(PRINTED_RIGID)}",
                       "tpu_print": "print_stl/translucent_TPU: shell_top, shell_bottom (+ modifier_skin_* for the slicer)" + (", usb_plug" if usb else ""),
                       "tpu_test": "print_stl/tpu_test_coupons"}
    report["source_hashes"] = {f.name: hashlib.sha256(f.read_bytes()).hexdigest()
                               for f in (Path(__file__), Path(h04.__file__), Path(h3w.__file__),
                                         Path(h03.__file__), Path(h02.__file__), args.params)}
    (out / "validation.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({k: report[k] for k in ("fit", "mass")}, indent=1, ensure_ascii=False))


if __name__ == "__main__":
    main()
