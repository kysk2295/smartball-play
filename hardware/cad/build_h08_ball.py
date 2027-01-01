#!/usr/bin/env python3
"""SmartBall H0.8: H0.7 rebuilt for the school Zortrax M200 / M300 (no flexible
filament). The TPU lattice + skin becomes a hollow rigid shell (white ABS / HIPS /
ULTRAT): 2 mm outer wall, equator flange with the lap joint, radial ribs that hold
the core, tubes round the coil holder, speaker module and brass bore, and columns
round the 3 lock screws. The shell is the H0.7 solid cut down to these zones, so
every H0.7 pocket stays where it was. The lock screws thread straight into the
lower columns (no PETG posts). Core, holder, speaker cup and dock are black PETG.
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
import build_h05_ball as h05
import build_h06_ball as h06
import build_h07_ball as h07
from build_h02_case import span_box
from build_h06_ball import (add_dock_magnets, along, build_core, build_receiver,
                            build_speaker_module, lead_zigzag, zcyl, at)

HERE = Path(__file__).resolve().parent
DEFAULT_OUTPUT = HERE.parent / "exports" / "H0.8"
PRINTED_PETG = ("base", "shelf", "lid", "coil_holder", "coil_cap", "speaker_cup", "dock_body", "dock_bottom")


def load_params(path):
    q = json.loads(path.read_text())
    p = h07.load_params(path.parent / q["base_parameters"])
    p.update({k: v for k, v in q.items() if k != "provenance"})
    p["provenance"] = {**p.get("provenance", {}), **q.get("provenance", {})}
    return p


def build_lock(p):
    """H0.7 lock without posts: pilot straight into the lower column, bore in the upper half."""
    r_out = p["ball_diameter_mm"]/2
    pr = p["lock_radius_mm"]
    pilot_d, pilot_depth = p["lock_pilot_mm"]
    clear_d = p["lock_clearance_hole_mm"]
    bore_d = p["lock_bore_mm"]
    seat = p["lock_seat_z_mm"]
    wd, wt = p["lock_washer_mm"]
    hd, hh = p["lock_screw_head_mm"]
    sd, sl = p["lock_screw_mm"]
    plug_len, slip = p["lock_plug_length_mm"], p["lock_plug_slip_mm"]
    sphere = cq.Workplane("XY").sphere(r_out)
    out = {"screws": [], "washers": [], "plugs": [], "cut_top": None, "cut_bottom": None}
    info = []
    for deg in p["lock_angles_deg"]:
        x, y = at(pr, deg)
        pilot = zcyl(pilot_d/2, -pilot_depth, 0.01, x, y)
        z_surf = math.sqrt(r_out**2 - (pr + bore_d/2)**2)       # lowest skin point round the bore
        bore = zcyl(clear_d/2, -0.01, seat + 0.01, x, y).union(zcyl(bore_d/2, seat, r_out + 1, x, y))
        plug = zcyl(bore_d/2 - slip, z_surf - plug_len, r_out + 1, x, y).intersect(sphere)
        washer = zcyl(wd/2, seat, seat + wt, x, y).cut(zcyl(sd/2 + 0.1, seat - 1, seat + wt + 1, x, y))
        z_head = seat + wt
        screw = zcyl(hd/2, z_head, z_head + hh, x, y).union(zcyl(sd/2, z_head - sl, z_head, x, y))
        out["screws"].append(screw)
        out["washers"].append(washer)
        out["plugs"].append(plug)
        out["cut_bottom"] = pilot if out["cut_bottom"] is None else out["cut_bottom"].union(pilot)
        out["cut_top"] = bore if out["cut_top"] is None else out["cut_top"].union(bore)
        info.append({"angle_deg": deg, "x": round(x, 2), "y": round(y, 2),
                     "screw_tip_z_mm": round(z_head - sl, 2), "screw_head_top_z_mm": round(z_head + hh, 2),
                     "head_below_skin_mm": round(z_surf - (z_head + hh), 1),
                     "thread_in_column_mm": round(-(z_head - sl), 2)})
    if p["lock_screw_mm"][1] - (seat + wt) > pilot_depth - 0.5:
        raise ValueError("Lock screw longer than the pilot")
    return out, info


def keep_zones(p, rx, sm):
    """Regions of the H0.7 solid that stay in the rigid shell (before the brass tube)."""
    r_out = p["ball_diameter_mm"]/2
    t, rib = p["rigid_shell_wall_mm"], p["rigid_rib_mm"]
    cl, c = p["liner_cavity_clearance_mm"], p["side_clearance_mm"]
    sphere = lambda r: cq.Workplane("XY").sphere(r)
    keep = sphere(r_out + 1).cut(sphere(r_out - t))
    f_r, f_h = p["rigid_equator_flange_mm"]
    keep = keep.union(zcyl(r_out + 1, -f_h, f_h).cut(zcyl(f_r, -f_h - 1, f_h + 1)))
    for deg in p["rigid_rib_angles_deg"]:
        plate = span_box(0, r_out + 1, -rib/2, rib/2, -r_out - 1, r_out + 1)
        keep = keep.union(plate.rotate((0, 0, 0), (0, 0, 1), deg))
    for deg in p["lock_angles_deg"]:
        keep = keep.union(zcyl(p["rigid_lock_column_radius_mm"], -r_out - 1, r_out + 1, *at(p["lock_radius_mm"], deg)))
    # Coil holder + board tray: a tube one wall thicker than the holder pocket.
    keep = keep.union(h3w.x_cylinder(rx["rh"] + cl + t, rx["board_back"] - cl - t, r_out + 1))
    # Speaker module: same, round the cup and the amp seat block (dimensions as in build_speaker_module).
    d = p["speaker_mm"][0]
    R = d/2 + p["speaker_cup_fit_mm"] + p["speaker_cup_wall_mm"]
    sq = max(p["amp_board_mm"][:2])/2 + c + p["speaker_cup_wall_mm"]
    back = sm["back_r"]
    spk_back = back + p["amp_board_mm"][2]
    spk_keep = h3w.x_cylinder(R + c + t, back - c - t, r_out + 1).union(
        span_box(back - c - t, spk_back + 1.5 + c + t, -(sq + c + t), sq + c + t, -(sq + c + t), sq + c + t))
    return keep.union(sm["turn"](spk_keep))


def one_solid(part, name):
    """Keep the solid that holds the shell; fail if a real piece came loose."""
    solids = sorted(part.solids().vals(), key=lambda s: -s.Volume())
    loose = [round(s.Volume(), 1) for s in solids[1:]]
    if any(v > 30 for v in loose):
        raise ValueError(f"{name}: loose pieces {loose}")
    return cq.Workplane("XY").add(solids[0]), loose


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--params", type=Path, default=HERE / "h08_ball_parameters.json")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    p = load_params(args.params)
    h02.validate_parameters(p)
    r_out = p["ball_diameter_mm"]/2
    r_skin = r_out - p["assumed_skin_mm"]
    cl = p["liner_cavity_clearance_mm"]
    t = p["rigid_shell_wall_mm"]

    parts, geom = build_core(p)
    rx, rx_info = build_receiver(p)
    holder, rh, board_back = rx["holder"], rx["rh"], rx["board_back"]
    parts["connector_holder"], parts["coil_cap"] = holder, rx["cap"]
    parts["rx_coil_dummy"], parts["rx_board_dummy"] = rx["coil"], rx["board"]
    for i, mag in enumerate(rx["magnets"], 1):
        parts[f"ball_magnet_{i}"] = mag
    sm, spk_info = build_speaker_module(p)
    spk, amp, grille = sm["speaker_dummy"], sm["amp_dummy"], sm["grille"]
    parts["speaker_cup"], parts["speaker_dummy"], parts["amp_dummy"] = sm["speaker_cup"], spk, amp

    # Cavity as in H0.7: core (incl. LED strips) + receiver + speaker + amplifier + lead channels.
    ro, hc = geom["ro"], geom["hc"]
    fo = geom["face_strip_out"]
    core = zcyl(geom["strip_out"] + cl, -hc/2 - fo - cl, hc/2 + fo + cl)
    core = core.union(h3w.x_cylinder(rh + cl, rx["holder_back"] - cl, r_skin + 2))
    core = core.union(h3w.x_cylinder(rx["tray_r"] + cl, board_back - cl, rx["holder_back"]))
    lead_z = geom["shelf_top"] + 4
    zig, lead_info = lead_zigzag(p, ro, lead_z, board_back + 1)
    core = core.union(zig)
    core = core.union(sm["pocket"])
    ri = geom["ri"]
    u_s = (math.cos(math.radians(sm["psi"])), math.sin(math.radians(sm["psi"])), 0.0)
    parts["base"] = parts["base"].cut(cq.Workplane("XY").add(cq.Solid.makeCylinder(
        2.0, p["core_wall_mm"] + 2, cq.Vector((ri - 1)*u_s[0], (ri - 1)*u_s[1], lead_z), cq.Vector(*u_s))))
    zig_s, spk_lead_info = lead_zigzag(p, ro, lead_z, sm["back_r"] + 1, y0=0.0, y_far=p["speaker_zigzag_far"])
    core = core.union(sm["turn"](zig_s))
    ball = h03.build_ball(p, core, skin_hole=False)
    pocket = h3w.capped_cylinder(rh + p["side_clearance_mm"], r_skin - 8, r_out - p["skin_thin_at_coil_mm"])
    mr, mw, md = p["orientation_mark_mm"]
    r0, r1 = mr - mw/2, mr + mw/2
    x_in = -math.sqrt((r_out - md)**2 - r1**2)
    mark = (cq.Workplane("XY").moveTo(-r_out - 1, r0).lineTo(x_in, r0).lineTo(x_in, r1)
            .lineTo(-r_out - 1, r1).close().revolve(360, (0, 0, 0), (1, 0, 0)))
    for n in ("skin_bottom", "skin_top"):
        ball[n] = ball[n].cut(pocket).cut(mark).cut(grille)
    lock, lock_info = build_lock(p)
    clash = {"cavity": core, "grille": grille, "mark": mark, "coil_pocket": pocket}
    lock_clash = {}
    for cname, solid in clash.items():
        for side in ("cut_top", "cut_bottom"):
            hit = lock[side].intersect(solid)
            lock_clash[f"{side}/{cname}"] = round(hit.val().Volume(), 3) if hit.solids().size() else 0.0
    if any(v > 0.01 for v in lock_clash.values()):
        raise ValueError(f"Lock bores run into other cavities: {lock_clash}")
    # H0.7 solid halves, then cut down to the rigid zones.
    solid = {"shell_top": ball["liner_top"].union(ball["skin_top"]).cut(lock["cut_top"]),
             "shell_bottom": ball["liner_bottom"].union(ball["skin_bottom"]).cut(lock["cut_bottom"])}
    # H0.7 skin was TPU, so the top liner (sphere r_skin) touched the bottom lap (cylinder r_skin) with no gap.
    # In rigid plastic that never closes: open the lap socket in the top half by align_clearance on the inside too.
    lap_w, lap_h = p["skin_lap_mm"]
    ac = p["align_clearance_mm"]
    socket = (cq.Workplane("XY").circle(r_skin + lap_w + ac).circle(r_skin - ac)
              .extrude(lap_h + ac + 0.01).translate((0, 0, -0.01)))
    solid["shell_top"] = solid["shell_top"].cut(socket)
    keep = keep_zones(p, rx, sm)
    shells, loose = {}, {}
    for n, s in solid.items():
        shells[n], loose[n] = one_solid(s.intersect(keep), n)
    for i in range(len(lock["screws"])):
        parts[f"lock_screw_{i+1}"] = lock["screws"][i]
        parts[f"lock_washer_{i+1}"] = lock["washers"][i]
        parts[f"screw_plug_{i+1}"] = lock["plugs"][i]
    dock, dock_info = h3w.build_dock(p)
    open_x = r_out + p["dock_cup_clearance_mm"] + p["dock_floor_mm"] + p["dock_pocket_depth_mm"]
    dock_mag_r = add_dock_magnets(p, dock, rx["dirs"], open_x)

    # Mass and balance (parts + rigid shells), then a brass trim weight that cancels the
    # first moment. The brass sits in a tube that is added to the shell, so the trim is
    # computed twice: once to place the tube, once more with the tube's own mass.
    m = p["extra_mass_g"]
    rho_petg = p["petg_density_g_cm3"]*p["petg_effective_fill"]/1000
    masses = {n: parts[n].val().Volume()*rho_petg for n in ("base", "shelf", "lid", "connector_holder", "coil_cap", "speaker_cup")}
    est = p["mass_estimates_g"]
    masses.update({"board_envelope": est["board"], "battery_dummy": m["battery"], "motor_dummy": est["motor"],
                   "jst_dummy": est["jst"], **p["driver_masses_g"],
                   "rx_coil_dummy": p["wireless_mass_g"]["rx_coil_and_board"]*0.6,
                   "rx_board_dummy": p["wireless_mass_g"]["rx_coil_and_board"]*0.4,
                   "speaker_dummy": m["speaker"], "amp_dummy": m["amp"],
                   "led_ring_dummy": m["led_strips"]*0.5,
                   **{f"led_{f}_{t_}_dummy": m["led_strips"]/8 for f in ("top", "bottom") for t_ in ("pos", "neg")}})
    rho_mag = p["magnet_density_g_cm3"]/1000
    rho_steel = p["stainless_density_g_cm3"]/1000
    rho_shell = p["rigid_shell_density_g_cm3"]*p["rigid_shell_effective_fill"]/1000
    for n in parts:
        if n.startswith("ball_magnet_"):
            masses[n] = parts[n].val().Volume()*rho_mag
        elif n.startswith(("lock_screw_", "lock_washer_")):
            masses[n] = parts[n].val().Volume()*rho_steel
        elif n.startswith("screw_plug_"):
            masses[n] = parts[n].val().Volume()*p["rigid_shell_density_g_cm3"]/1000

    def balance():
        items = [(g, h02.centroid(parts[n])) for n, g in masses.items()]
        items += [(shells[n].val().Volume()*rho_shell, h02.centroid(shells[n])) for n in shells]
        M = sum(g for g, _ in items)
        mom = [sum(g*getattr(c_, a) for g, c_ in items) for a in "xyz"]
        return M, mom

    def trim(mom):
        mnorm = math.sqrt(sum(v*v for v in mom))
        return tuple(-v/mnorm for v in mom), mnorm/p["trim_weight_radius_mm"]

    M0, mom0 = balance()
    cg0 = [v/M0 for v in mom0]
    u0, _ = trim(mom0)
    r_w = p["trim_weight_radius_mm"]
    wd = p["trim_weight_diameter_mm"]
    bore_d = wd + 2*p["trim_weight_foam_mm"]*p["foam_compressed_ratio"]
    tube_r = bore_d/2 + t
    tube = along(u0, geom["strip_out"] + cl, r_out + 1, tube_r)
    for n in shells:
        grown = shells[n].union(solid[n].intersect(tube))
        shells[n], _ = one_solid(grown, n)
    M_t, mom_t = balance()
    u_w, w_g = trim(mom_t)
    tilt = math.degrees(math.acos(max(-1.0, min(1.0, sum(a*b for a, b in zip(u0, u_w))))))
    rho_b = p["brass_density_g_cm3"]/1000
    w_len = w_g/(rho_b*math.pi*(wd/2)**2)
    # The brass axis moved by `tilt` after the tube was added; it must stay inside the tube wall.
    drift = (r_w + w_len/2)*math.sin(math.radians(tilt))
    if drift > tube_r - bore_d/2 - 0.8:
        raise ValueError(f"Brass bore leaves its tube (drift {drift:.2f} mm)")
    brass = along(u_w, r_w - w_len/2, r_w + w_len/2, wd/2)
    parts["counterweight_dummy"] = brass
    masses["counterweight_dummy"] = w_g
    bore = along(u_w, 12.0, r_w + w_len/2, bore_d/2)
    for side in ("cut_top", "cut_bottom"):
        hit = lock[side].intersect(bore)
        lock_clash[f"{side}/trim_bore"] = round(hit.val().Volume(), 3) if hit.solids().size() else 0.0
    if any(v > 0.01 for v in lock_clash.values()):
        raise ValueError(f"Lock bores run into the trim-weight bore: {lock_clash}")
    for n in shells:
        shells[n], _ = one_solid(shells[n].cut(bore), n)
    M1, mom1 = balance()
    cg1 = [v/M1 for v in mom1]

    report = {"revision": p["revision"], "units": "mm", "status": p["status"],
              "coordinates": "Origin = ball centre; core axis = Z; +X = receiver coil (down in the dock); equator split at Z=0.",
              "physical_measurements_verified": False, "powered_use_approved": False}
    check = {**parts, "counterweight_dummy": along(u_w, r_w - w_len/2, r_w + w_len/2, min(wd, bore_d)/2 - 0.01)}
    for i, deg in enumerate(p["lock_angles_deg"], 1):
        x, y = at(p["lock_radius_mm"], deg)
        z_head = p["lock_seat_z_mm"] + p["lock_washer_mm"][1]
        hd, hh = p["lock_screw_head_mm"]
        check[f"lock_screw_{i}"] = zcyl(hd/2, z_head, z_head + hh, x, y).union(
            zcyl(p["lock_pilot_mm"][0]/2 - 0.01, z_head - p["lock_screw_mm"][1], z_head, x, y))
    report["validation"] = h02.validate_parts({**check, **shells, **dock})

    cell = parts["battery_dummy"].val()
    boss_d = min(zcyl(p["core_boss_radius_mm"], -50, 50, x, y).val().distance(cell) for x, y in geom["bosses"])
    if boss_d < p["min_screw_to_cell_mm"]:
        raise ValueError("Screw boss too close to the cell")
    for name, part in {**shells, "speaker_dummy": spk, "amp_dummy": amp, "speaker_cup": parts["speaker_cup"],
                       "connector_holder": holder}.items():
        if h02.max_radius(part) > r_out + 0.02:
            raise ValueError(f"{name} exceeds ball diameter")
    core_r = max(h02.max_radius(parts[n]) for n in
                 ("base", "lid", "led_ring_dummy", "led_top_pos_dummy", "led_bottom_pos_dummy"))

    gap = dock_info["tx_coil_front_x_mm"] - rx_info["coil_front_x_mm"]
    report["fit"] = {"core_cylinder_mm": {"diameter": round(2*ro, 1), "height": round(hc, 1)},
                     "core_max_radius_mm": round(core_r, 2), "air_core_to_wall_mm": round(r_out - t - core_r, 2),
                     "boss_to_cell_min_distance_mm": round(boss_d, 2),
                     "receiver": rx_info, "dock": dock_info, "coil_to_coil_gap_mm": round(gap, 3),
                     "magnet_gap_mm": round(dock_mag_r - rx["r_mo"], 2),
                     "magnet_polarity": "all ball magnets same pole facing out; all dock magnets the opposite pole facing the ball",
                     "lead_channel": lead_info,
                     "leds": "strip round the wall (about 12) + 2 x 3 on the lid + 2 x 3 under the floor",
                     "speaker_module": spk_info, "speaker_lead_channel": spk_lead_info,
                     "impact": p["provenance"]["impact"],
                     "rigid_shell": {"wall_mm": t, "rib_mm": p["rigid_rib_mm"], "rib_angles_deg": p["rigid_rib_angles_deg"],
                                     "equator_flange_mm": p["rigid_equator_flange_mm"],
                                     "loose_slivers_dropped_mm3": loose, "brass_tube_tilt_deg": round(tilt, 2)},
                     "print_parts": "2 rigid hemispheres (white ABS / HIPS / ULTRAT) + 3 plugs; PETG core parts and dock",
                     "hemisphere_lock": {"type": "3 hidden M2 screws straight into the lower shell columns",
                                         "screws": lock_info, "clash_check_mm3": lock_clash}}

    shell_g = sum(shells[n].val().Volume()*rho_shell for n in shells)
    core_g = sum(masses.values())
    report["mass"] = {"core_and_parts_g": round(core_g, 1),
                      "rigid_shells_g": round(shell_g, 1), "ball_total_g": round(M1, 1),
                      "shell_filament_per_ball_g": round(shell_g*1.15, 0),
                      "ball_cg_without_trim_mm": [round(v, 2) for v in cg0],
                      "ball_cg_offset_without_trim_mm": round(math.sqrt(sum(v*v for v in cg0)), 2),
                      "trim_weight": {"brass_g": round(w_g, 2), "diameter_mm": wd, "length_mm": round(w_len, 1),
                                      "direction": [round(v, 3) for v in u_w], "centre_radius_mm": r_w,
                                      "bore_diameter_mm": round(bore_d, 2),
                                      "brass_inner_end_radius_mm": round(r_w - w_len/2, 1),
                                      "foam_tape_mm": p["trim_weight_foam_mm"],
                                      "pocket": "brass wrapped once in foam tape, pushed into the bore of the tube in the shell; fill the gap toward the core with weight putty (also used to trim the balance); insert before the core"},
                      "ball_cg_with_trim_mm": [round(v, 2) for v in cg1],
                      "part_masses_g": {k: round(v, 2) for k, v in masses.items()},
                      "note": "Planning estimate; shells at a uniform effective fill. Wires, glue and foam pads excluded: "
                              "do the rolling test and trim with putty."}

    out = args.output
    out.mkdir(parents=True, exist_ok=True)
    grey, white, green = (0.55, 0.55, 0.58), (0.96, 0.96, 0.96), (0.15, 0.40, 0.25)
    black = (0.16, 0.16, 0.18)
    colors = {"base": black, "lid": black, "shelf": black, "coil_holder": black, "coil_cap": black,
              "speaker_cup": black, "board_envelope": (0.10, 0.61, 0.43),
              "battery_dummy": (0.98, 0.59, 0.22), "jst_dummy": (0.95, 0.95, 0.92), "motor_dummy": grey,
              "haptic_dummy": (0.12, 0.30, 0.65), "led_switch_dummy": (0.20, 0.45, 0.30),
              "bulk_cap_dummy": (0.15, 0.15, 0.18), "rx_coil_dummy": (0.72, 0.45, 0.20), "rx_board_dummy": green,
              "speaker_dummy": (0.20, 0.20, 0.22), "amp_dummy": (0.10, 0.25, 0.55),
              "led_ring_dummy": white, "led_top_pos_dummy": white, "led_top_neg_dummy": white,
              "led_bottom_pos_dummy": white, "led_bottom_neg_dummy": white,
              "shell_top": (0.95, 0.95, 0.93), "shell_bottom": (0.95, 0.95, 0.93),
              "dock_body": black, "dock_bottom": (0.25, 0.25, 0.27),
              "tx_coil_dummy": (0.72, 0.45, 0.20), "tx_board_dummy": green,
              **{f"lock_screw_{i}": (0.75, 0.76, 0.78) for i in range(1, 4)},
              **{f"lock_washer_{i}": (0.70, 0.71, 0.73) for i in range(1, 4)},
              **{f"screw_plug_{i}": (0.93, 0.93, 0.91) for i in range(1, 4)},
              "counterweight_dummy": (0.80, 0.64, 0.25),
              **{f"{s}_magnet_{i}": (0.62, 0.64, 0.68) for s in ("ball", "dock") for i in range(1, 9)}}
    named = {("coil_holder" if n == "connector_holder" else n): s for n, s in {**parts, **dock}.items()}
    assembly = cq.Assembly(name="H0.8_ball_and_dock")
    for name, part in {**named, **shells}.items():
        h02.export_part(part, out, name)
        assembly.add(part, name=name, color=cq.Color(*colors[name]))
    assembly.export(str(out / "assembly.step"))

    def flat_export(part, folder, name, rot=None):
        if rot:
            part = part.rotate((0, 0, 0), rot[0], rot[1])
        verts, _ = part.val().tessellate(0.05, 0.1)
        folder.mkdir(parents=True, exist_ok=True)
        cq.exporters.export(part.translate((0, 0, -min(v.z for v in verts))), str(folder / f"{name}.stl"),
                            tolerance=0.05, angularTolerance=0.1)

    petg = out / "print_stl" / "PETG_black"
    rot = {"lid": ((1, 0, 0), 180), "coil_holder": ((0, 1, 0), -90), "coil_cap": ((0, 1, 0), 90),
           "dock_body": ((0, 1, 0), 90), "dock_bottom": ((0, 1, 0), 90)}
    for name in PRINTED_PETG:
        part = named[name]
        if name == "speaker_cup":                       # guard face on the bed
            part = part.rotate((0, 0, 0), (0, 0, 1), -sm["psi"]).rotate((0, 0, 0), (0, 1, 0), 90)
        flat_export(part, petg, name, rot.get(name))
    white_dir = out / "print_stl" / "shell_white_ABS_HIPS"
    for half in ("top", "bottom"):
        # equator face on the bed: the top half already sits on it, the bottom half is turned over
        flat_export(shells[f"shell_{half}"], white_dir, f"shell_{half}", ((1, 0, 0), 180) if half == "bottom" else None)
    flat_export(parts["screw_plug_1"], white_dir, "screw_plug")
    preview = out / "preview_only"
    preview.mkdir(exist_ok=True)
    halfbox = span_box(-80, 80, -80, 0, -80, 80)
    for name, part in shells.items():
        cq.exporters.export(part.intersect(halfbox), str(preview / f"{name}_cut.stl"), tolerance=0.08, angularTolerance=0.12)
    for name in ("dock_body", "coil_holder", "coil_cap", "speaker_cup", "base", "lid", "shelf",
                 *(f"{k}_{i}" for k in ("lock_screw", "lock_washer", "screw_plug") for i in range(1, 4))):
        cut = named[name].intersect(halfbox)
        if not cut.solids().size():
            continue
        cq.exporters.export(cut, str(preview / f"{name}_cut.stl"), tolerance=0.05, angularTolerance=0.1)
    report["files"] = {"petg_print": f"print_stl/PETG_black: {', '.join(PRINTED_PETG)}",
                       "shell_print": "print_stl/shell_white_ABS_HIPS: shell_top, shell_bottom, screw_plug (x3)"}
    report["source_hashes"] = {f.name: hashlib.sha256(f.read_bytes()).hexdigest()
                               for f in (Path(__file__), Path(h07.__file__), Path(h06.__file__), Path(h05.__file__),
                                         Path(h3w.__file__), Path(h03.__file__), Path(h02.__file__), args.params)}
    (out / "validation.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({k: report[k] for k in ("fit", "mass")}, indent=1, ensure_ascii=False))


if __name__ == "__main__":
    main()
