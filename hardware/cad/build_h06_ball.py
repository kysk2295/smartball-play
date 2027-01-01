#!/usr/bin/env python3
"""SmartBall H0.6: cylindrical core (axis = ball Z) with LEDs lighting every
direction (strip round the wall + strip pieces on lid and floor), opal TPU skin
over a sparse clear lattice, wireless coil + dock, speaker and amplifier in the
liner, and an impact budget for high tosses / wall throws.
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
from build_h02_case import span_box

HERE = Path(__file__).resolve().parent
DEFAULT_OUTPUT = HERE.parent / "exports" / "H0.6"
PRINTED_RIGID = ("base", "shelf", "lid", "coil_holder", "coil_cap", "speaker_cup", "dock_body", "dock_bottom")
G = 9.81


def load_params(path):
    q = json.loads(path.read_text())
    p = h05.load_params(path.parent / q["base_parameters"])
    p.update({k: v for k, v in q.items() if k != "provenance"})
    p["provenance"] = {**p.get("provenance", {}), **q.get("provenance", {})}
    return p


def zcyl(r, z0, z1, x=0.0, y=0.0):
    return cq.Workplane("XY").add(cq.Solid.makeCylinder(r, z1 - z0, cq.Vector(x, y, z0)))


def at(r, deg):
    a = math.radians(deg)
    return r*math.cos(a), r*math.sin(a)


def build_core(p):
    """Cylindrical case: base (floor + wall + ledge + bosses), shelf disc, lid; dummies."""
    ri, wall = p["core_inner_radius_mm"], p["core_wall_mm"]
    ro = ri + wall
    fl, lt = p["core_floor_mm"], p["core_lid_mm"]
    foam, swell = p["battery_foam_mm"], p["battery_swell_mm"]
    bl, bw, bt = p["battery_mm"]
    sd = p["shelf_disc_mm"]
    bel, bew, beh = p["board_envelope_mm"]
    tier1 = foam + bt + swell
    tier2 = beh + 0.5 + p["upper_tier_headroom_mm"]
    hc = fl + tier1 + sd + tier2 + lt
    zb = -hc/2
    floor_top = zb + fl
    shelf_bot = floor_top + tier1
    shelf_top = shelf_bot + sd
    lid_bot = hc/2 - lt
    c = p["side_clearance_mm"]
    parts = {}

    base = zcyl(ro, zb, lid_bot).cut(zcyl(ri, floor_top, lid_bot + 1))
    base = base.union(zcyl(ri + 0.1, shelf_bot - 1.5, shelf_bot).cut(zcyl(ri - 1.5, shelf_bot - 2, shelf_bot + 1)))
    br, hole = p["core_boss_radius_mm"], p["core_screw_hole_mm"]
    bosses = []
    for deg in p["core_boss_angles_deg"]:
        x, y = at(ri, deg)
        boss = zcyl(br, floor_top - 0.01, lid_bot, x, y)
        bosses.append((x, y))
        base = base.union(boss).cut(zcyl(hole/2, lid_bot - 8, lid_bot + 0.1, x, y))
    # Side LED strip groove round the wall (battery tier) and its wire hole.
    sw, sdp, sth = p["side_strip_mm"]
    sz = p["side_strip_z"]
    base = base.cut(zcyl(ro + 1, sz - sw/2, sz + sw/2).cut(zcyl(ro - sdp, sz - sw, sz + sw)))
    hx, hy = at(ro, 45)
    base = base.cut(cq.Workplane("XY").add(cq.Solid.makeCylinder(
        1.1, wall + 2, cq.Vector(hx*(ri - 1)/ro, hy*(ri - 1)/ro, sz), cq.Vector(hx/ro, hy/ro, 0))))
    # Developer USB-C opening (-X, upper tier) and coil-lead port (+X, upper tier).
    uw, uh = p["dev_usb_opening_mm"]
    base = base.cut(span_box(-ro - 1, -ri + 1, -uw/2, uw/2, shelf_top + 0.5, shelf_top + 0.5 + uh))
    base = base.cut(cq.Workplane("XY").add(cq.Solid.makeCylinder(
        2.0, wall + 2, cq.Vector(ri - 1, 6.0, shelf_top + 4), cq.Vector(1, 0, 0))))
    # Floor: two strip grooves underneath + wire holes up into the battery tier.
    fsl, fsw, fst = p["face_strip_mm"]
    fy, fg = p["face_strip_y_mm"], p["face_strip_groove_mm"]
    for sgn in (1, -1):
        base = base.cut(span_box(-fsl/2 - 0.3, fsl/2 + 0.3, sgn*fy - fsw/2 - 0.2, sgn*fy + fsw/2 + 0.2, zb - 1, zb + fg))
        base = base.cut(zcyl(1.1, zb - 1, floor_top + 1, fsl/2 + 2.5, sgn*fy))
    parts["base"] = base

    shelf = zcyl(ri - 0.3, shelf_bot, shelf_top)
    for x, y in bosses:
        shelf = shelf.cut(zcyl(br + 0.4, shelf_bot - 1, shelf_top + 1, x, y))
    jx, jy = p["jst_xy"]
    shelf = shelf.cut(zcyl(3.5, shelf_bot - 1, shelf_top + 1, jx, jy))                 # JST lead pass
    shelf = shelf.cut(zcyl(2.5, shelf_bot - 1, shelf_top + 1, fsl/2 + 2.5, fy))         # floor LED leads
    sx, sy = p["led_switch_xy"]
    shelf = shelf.cut(zcyl(2.5, shelf_bot - 1, shelf_top + 1, sx, sy + 1.0))           # LED switch leads
    parts["shelf"] = shelf

    lid = zcyl(ro, lid_bot, hc/2)
    for x, y in bosses:
        lid = lid.cut(zcyl(1.25, lid_bot - 1, hc/2 + 1, x, y))
    for sgn in (1, -1):
        lid = lid.cut(span_box(-fsl/2 - 0.3, fsl/2 + 0.3, sgn*fy - fsw/2 - 0.2, sgn*fy + fsw/2 + 0.2, hc/2 - fg, hc/2 + 1))
        lid = lid.cut(zcyl(1.1, lid_bot - 1, hc/2 + 1, fsl/2 + 2.5, sgn*fy))
    # Board hold-down ribs and the motor press post.
    bx, by = p["board_xy"]
    rib_w, gap = p["lid_press_rib_mm"]
    inset = p["lid_press_rib_inset_mm"]
    board_top = shelf_top + beh
    for sgn in (1, -1):
        lid = lid.union(span_box(bx - bel/2 + 3, bx + bel/2 - 3, by + sgn*(bew/2 - inset) - rib_w/2,
                                 by + sgn*(bew/2 - inset) + rib_w/2, board_top + gap, lid_bot + 0.01))
    md, mt = p["motor_mm"]
    mx, my = p["motor_xy"]
    pr, pg = p["motor_press_post"]
    lid = lid.union(zcyl(min(pr, md/2 - 0.5), shelf_top + mt + pg, lid_bot + 0.01, mx, my))
    parts["lid"] = lid

    # Dummies.
    parts["battery_dummy"] = span_box(-bl/2, bl/2, -bw/2, bw/2, floor_top + foam, floor_top + foam + bt)
    jl, jw, jh = p["jst_bay_mm"]
    parts["jst_dummy"] = span_box(jx - jl/2 + 0.5, jx + jl/2 - 0.5, jy - jw/2 + 0.5, jy + jw/2 - 0.5,
                                  floor_top + 0.5, floor_top + 0.5 + jh - 0.5)
    parts["board_envelope"] = span_box(bx - bel/2, bx + bel/2, by - bew/2, by + bew/2, shelf_top, shelf_top + beh)
    parts["motor_dummy"] = zcyl(md/2, shelf_top, shelf_top + mt, mx, my)
    # Haptic driver module glued under the lid, above the XIAO, between the press ribs.
    hl, hw, ht = p["haptic_module_mm"]
    if lid_bot - ht < board_top + 0.5:
        raise ValueError("Upper tier too low for the haptic module above the board")
    parts["haptic_dummy"] = span_box(bx - hl/2, bx + hl/2, by - hw/2, by + hw/2, lid_bot - ht, lid_bot)
    # LED power switch board and bulk capacitor in the free bands beside the battery.
    sl, sw_, sh = p["led_switch_board_mm"]
    parts["led_switch_dummy"] = span_box(sx - sl/2, sx + sl/2, sy - sw_/2, sy + sw_/2, floor_top, floor_top + sh)
    cl_, cw_, ch_ = p["bulk_cap_mm"]
    cx_, cy_ = p["bulk_cap_xy"]
    parts["bulk_cap_dummy"] = span_box(cx_ - cl_/2, cx_ + cl_/2, cy_ - cw_/2, cy_ + cw_/2, floor_top, floor_top + ch_)
    parts["led_ring_dummy"] = zcyl(ro - sdp + sth, sz - sw/2 + 0.2, sz + sw/2 - 0.2).cut(
        zcyl(ro - sdp, sz - sw, sz + sw))
    for sgn, tag in ((1, "pos"), (-1, "neg")):
        parts[f"led_top_{tag}_dummy"] = span_box(-fsl/2, fsl/2, sgn*fy - fsw/2, sgn*fy + fsw/2,
                                                 hc/2 - fg, hc/2 - fg + fst)
        parts[f"led_bottom_{tag}_dummy"] = span_box(-fsl/2, fsl/2, sgn*fy - fsw/2, sgn*fy + fsw/2,
                                                    zb + fg - fst, zb + fg)

    geom = {"ro": ro, "ri": ri, "hc": hc, "zb": zb, "floor_top": floor_top, "shelf_top": shelf_top,
            "lid_bot": lid_bot, "bosses": bosses, "strip_out": ro - sdp + sth,
            "face_strip_out": fst - fg}
    return parts, geom


def along(u, r0, r1, radius):
    """Cylinder along the unit vector u from radius r0 to r1 (measured from the ball centre)."""
    return cq.Workplane("XY").add(cq.Solid.makeCylinder(
        radius, r1 - r0, cq.Vector(*(r0*k for k in u)), cq.Vector(*u)))


def magnet_dirs(p, lateral, r_ref):
    """Unit vectors (ball coords) of the alignment magnets: tilted out from +X so that
    the magnet centre sits `lateral` mm off the coil axis at radius r_ref."""
    s = lateral/r_ref
    cphi = math.sqrt(1 - s*s)
    return [(cphi, s*math.cos(math.radians(a)), s*math.sin(math.radians(a)))
            for a in p["align_magnet_angles_deg"]]


def build_receiver(p):
    """Coil holder (cup) + back cap with board tray + radial alignment magnets.

    Stack along +X: skin (thinned) | holder front wall (flat inside) | [optional
    foam cushion] | coil | foam tape | cap (flat support behind the ferrite) | board.
    The coil leads leave through a notch in the cap edge to the board on the tray.
    """
    r_out = p["ball_diameter_mm"]/2
    r_thin = r_out - p["skin_thin_at_coil_mm"]
    coil_d, coil_t = p["rx_coil_mm"]
    c = p["side_clearance_mm"]
    rp = coil_d/2 + c                                    # coil pocket radius
    md, mt = p["align_magnet_mm"]
    mf, mw = p["align_magnet_fit_mm"], p["align_magnet_wall_mm"]
    mr = md/2 + mf
    lateral = p["align_magnet_lateral_mm"]
    cushion = p["coil_cushion"]

    coil_front = math.sqrt(r_thin**2 - rp**2) - p["coil_cover_min_mm"] - cushion
    coil_back = coil_front - coil_t
    cap_front = coil_back - p["coil_tape_mm"]
    cap_back = cap_front - p["coil_cap_mm"]
    # Magnet outer face: its rim keeps the holder cover over it.
    r_mo = math.sqrt((r_thin - p["coil_cover_min_mm"])**2 - mr**2)
    dirs = magnet_dirs(p, lateral, r_mo - mt/2)
    sphi = math.sqrt(dirs[0][1]**2 + dirs[0][2]**2)
    # The tilted magnet's deepest edge sets how far back the holder must reach.
    mag_x_min = (r_mo - mt)*dirs[0][0] - mr*sphi
    holder_back = min(cap_back, mag_x_min - mw)
    rh = max(coil_d/2 + p["coil_holder_side_wall_mm"], (lateral + mr + mw)*r_mo/(r_mo - mt/2))
    if rh >= r_thin - 1:
        raise ValueError("Coil holder too wide for the ball")

    holder = h3w.capped_cylinder(rh, holder_back, r_thin)
    holder = holder.cut(h3w.x_cylinder(rp, holder_back - 0.01, coil_front + cushion))
    gd, gw = p["coil_glue_groove_mm"]
    holder = holder.cut(h3w.x_cylinder(rp + gd, cap_back + (p["coil_cap_mm"] - gw)/2,
                                       cap_back + (p["coil_cap_mm"] + gw)/2))
    magnets, mag_pockets = [], []
    for u in dirs:
        pocket = along(u, holder_back/u[0] - 1.0, r_mo, mr)
        holder = holder.cut(pocket)
        magnets.append(along(u, r_mo - mt, r_mo, md/2))
        mag_pockets.append(pocket)
    # Wall between a magnet pocket and the coil pocket, at the holder back (worst case).
    r_exit = holder_back/dirs[0][0]
    mag_to_coil_wall = r_exit*sphi - mr - rp

    # Cap: flat disc behind the ferrite, lead notch at the edge, board tray behind.
    fit = p["coil_cap_fit_mm"]
    cap = h3w.x_cylinder(rp - fit, cap_back, cap_front)
    nw, nd = p["coil_lead_notch_mm"]
    cap = cap.cut(span_box(cap_back - 0.01, cap_front + 0.01, -nw/2, nw/2, rp - fit - nd, rp + 1))
    bw, bh, bt = p["rx_board_mm"]
    tw, th = p["rx_board_tray_mm"]
    ox, oy = bw/2 + c + tw, bh/2 + c + tw
    tray = span_box(cap_back - th, cap_back + 0.01, -ox, ox, -oy, oy).cut(
        span_box(cap_back - th - 1, cap_back + 0.02, -(bw/2 + c), bw/2 + c, -(bh/2 + c), bh/2 + c))
    cap = cap.union(tray.intersect(h3w.x_cylinder(rp - fit, cap_back - th - 1, cap_back + 1)))
    board_back = cap_back - bt
    board = span_box(board_back, cap_back, -bw/2, bw/2, -bh/2, bh/2)
    coil = h3w.x_cylinder(coil_d/2, coil_back, coil_front)
    info = {"coil_front_x_mm": round(coil_front, 3), "coil_back_x_mm": round(coil_back, 3),
            "holder_radius_mm": round(rh, 2), "holder_back_x_mm": round(holder_back, 3),
            "board_back_x_mm": round(board_back, 3), "skin_over_coil_mm": p["skin_thin_at_coil_mm"],
            "coil_cushion_mm": cushion,
            "coil_centre_to_ball_surface_mm": round(r_out - coil_front, 3),
            "stack": "skin | holder front wall | coil | foam tape | cap (flat back support) | board tray",
            "magnets": f"{len(dirs)} x D{md:g} x {mt:g} mm, radial, centre {lateral:g} mm off the coil axis",
            "magnet_outer_face_radius_mm": round(r_mo, 2),
            "magnet_to_coil_pocket_wall_mm": round(mag_to_coil_wall, 2)}
    if mag_to_coil_wall < 0.6:
        raise ValueError(f"Magnet pocket wall to coil pocket {mag_to_coil_wall:.2f} mm too thin")
    tray_r = math.hypot(ox, oy)
    return {"holder": holder, "cap": cap, "coil": coil, "board": board, "magnets": magnets,
            "dirs": dirs, "rh": rh, "board_back": board_back, "tray_r": tray_r,
            "holder_back": holder_back, "r_mo": r_mo}, info


def add_dock_magnets(p, dock, dirs, open_x):
    """Matching magnets under the cup, same radial axes as the ball magnets.
    Pockets run out through the dock underside so the magnets drop in from below."""
    md, mt = p["align_magnet_mm"]
    mr = md/2 + p["align_magnet_fit_mm"]
    r_in = p["ball_diameter_mm"]/2 + p["dock_cup_clearance_mm"] + p["dock_magnet_cover_mm"]
    # The cup is concave: cover is thinnest at the magnet rim nearest the axis.
    r_in = math.sqrt(r_in**2 + mr**2)
    body = dock["dock_body"]
    mags = {}
    for i, u in enumerate(dirs, 1):
        body = body.cut(along(u, r_in, open_x/u[0] + 2, mr))
        mags[f"dock_magnet_{i}"] = along(u, r_in, r_in + mt, md/2)
    dock["dock_body"] = body
    dock.update(mags)
    return r_in


def lead_zigzag(p, ro, lead_z, end_x, y0=6.0, y_far=None):
    """S-shaped wire channel in the liner, along +X from the core wall (lead port at y0)
    to end_x, so the wire has slack while the lattice compresses. Rotate for other sides."""
    w, h = p["lead_channel_mm"]
    swing, step = p["lead_zigzag_mm"]
    y_far = -swing if y_far is None else y_far
    x0, x1 = ro - 1, ro + step
    x2 = x1 + step
    pts = [(x0, y0), (x1, y0), (x1, y_far), (x2, y_far), (x2, y0), (end_x, y0)]
    path = None
    length = 0.0
    for (ax, ay), (bx, by) in zip(pts, pts[1:]):
        seg = span_box(min(ax, bx) - w/2, max(ax, bx) + w/2, min(ay, by) - w/2, max(ay, by) + w/2,
                       lead_z - h/2, lead_z + h/2)
        path = seg if path is None else path.union(seg)
        length += abs(bx - ax) + abs(by - ay)
    if x2 + w/2 >= end_x - 1:
        raise ValueError("Lead zig-zag runs into the receiver tray")
    return path, {"path_mm": round(length, 1), "straight_mm": round(end_x - x0, 1),
                  "slack_mm": round(length - (end_x - x0), 1)}


def build_speaker_module(p):
    """Speaker + amplifier as one module on the equator (split by the seam like the coil
    holder, so it is clamped by both hemispheres). Built along +X, then turned to the
    speaker azimuth. Stack outward: amp board (lid of the cup) | speaker | 1.5 mm air |
    perforated guard | foam ring | skin with grille holes."""
    d, t = p["speaker_mm"]
    r_out = p["ball_diameter_mm"]/2
    r_skin = r_out - p["assumed_skin_mm"]
    c = p["side_clearance_mm"]
    fitc, wall = p["speaker_cup_fit_mm"], p["speaker_cup_wall_mm"]
    guard_t, air = p["speaker_guard_mm"]
    bore = d/2 + fitc
    R = bore + wall
    cup_front = math.sqrt(r_skin**2 - R**2) - p["speaker_foam_ring_mm"]
    guard_back = cup_front - guard_t
    spk_front = guard_back - air
    spk_back = spk_front - t
    aw, al, at_ = p["amp_board_mm"]
    amp_back = spk_back - at_
    sq = max(aw, al)/2 + c + wall                         # half width of the amp seat block

    cup = h3w.x_cylinder(R, spk_back, cup_front)
    cup = cup.union(span_box(amp_back, spk_back + 1.5, -sq, sq, -sq, sq))
    cup = cup.cut(h3w.x_cylinder(bore, amp_back - 0.01, guard_back))
    cup = cup.cut(span_box(amp_back - 0.01, spk_back, -(aw/2 + c), aw/2 + c, -(al/2 + c), al/2 + c))
    cup = cup.cut(span_box(amp_back - 0.01, spk_back + 1.6, -1.2, 1.2, sq - wall - 0.5, sq + 1))   # wire notch
    hole_d, guard_hole_d = p["speaker_grille_hole_mm"], p["speaker_guard_hole_mm"]
    grille = guard = None
    for y, z in p["speaker_grille_yz"]:
        g = h3w.x_cylinder(hole_d/2, r_skin - 1, r_out + 1).translate((0, y, z))
        k = h3w.x_cylinder(guard_hole_d/2, guard_back - 0.01, cup_front + 0.01).translate((0, y, z))
        grille = g if grille is None else grille.union(g)
        guard = k if guard is None else guard.union(k)
    cup = cup.cut(guard)
    spk = h3w.x_cylinder(d/2, spk_back, spk_front)
    amp = span_box(amp_back, spk_back, -aw/2, aw/2, -al/2, al/2)
    pocket = h3w.x_cylinder(R + c, amp_back - c, r_skin + 1).union(
        span_box(amp_back - c, spk_back + 1.5 + c, -(sq + c), sq + c, -(sq + c), sq + c))
    psi = p["speaker_azimuth_deg"]
    turn = lambda s_: s_.rotate((0, 0, 0), (0, 0, 1), psi)
    info = {"azimuth_deg": psi, "cup_front_r_mm": round(cup_front, 2), "speaker_front_r_mm": round(spk_front, 2),
            "air_in_front_of_cone_mm": air, "guard_mm": guard_t, "foam_ring_mm": p["speaker_foam_ring_mm"],
            "module_back_r_mm": round(amp_back, 2),
            "grille_holes": len(p["speaker_grille_yz"]),
            "stack": "amp board (cup lid) | speaker | air | perforated guard | foam ring + vent membrane | skin"}
    return {"speaker_cup": turn(cup), "speaker_dummy": turn(spk), "amp_dummy": turn(amp),
            "pocket": turn(pocket), "grille": turn(grille), "back_r": amp_back, "psi": psi,
            "turn": turn}, info


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--params", type=Path, default=HERE / "h06_ball_parameters.json")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    p = load_params(args.params)
    h02.validate_parameters(p)
    r_out = p["ball_diameter_mm"]/2
    r_skin = r_out - p["assumed_skin_mm"]
    cl = p["liner_cavity_clearance_mm"]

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

    # Liner cavity: core (incl. LED strips) + receiver + speaker + amplifier + lead channels.
    ro, hc = geom["ro"], geom["hc"]
    fo = geom["face_strip_out"]
    core = zcyl(geom["strip_out"] + cl, -hc/2 - fo - cl, hc/2 + fo + cl)
    # Holder pocket, then a narrower tray pocket: the lattice ring between them is the
    # shoulder (lip) the holder rests on, so it cannot rattle inward.
    core = core.union(h3w.x_cylinder(rh + cl, rx["holder_back"] - cl, r_skin + 2))
    core = core.union(h3w.x_cylinder(rx["tray_r"] + cl, board_back - cl, rx["holder_back"]))
    lead_z = geom["shelf_top"] + 4
    zig, lead_info = lead_zigzag(p, ro, lead_z, board_back + 1)
    core = core.union(zig)
    core = core.union(sm["pocket"])
    # Speaker leads: own core port on the speaker side + S-shaped channel to the module back.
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
    dock, dock_info = h3w.build_dock(p)
    open_x = r_out + p["dock_cup_clearance_mm"] + p["dock_floor_mm"] + p["dock_pocket_depth_mm"]
    dock_mag_r = add_dock_magnets(p, dock, rx["dirs"], open_x)

    # Mass and balance (parts + TPU shells), then a brass trim weight that cancels the
    # first moment. Its pocket opens into the core cavity so it goes in before the core.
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
                   **{f"led_{f}_{t}_dummy": m["led_strips"]/8 for f in ("top", "bottom") for t in ("pos", "neg")}})
    rho_mag = p["magnet_density_g_cm3"]/1000
    for n in parts:
        if n.startswith("ball_magnet_"):
            masses[n] = parts[n].val().Volume()*rho_mag
    rho = p["tpu_density_g_cm3"]
    fill = {"liner_bottom": p["tpu_liner_effective_fill"], "liner_top": p["tpu_liner_effective_fill"],
            "skin_bottom": p["tpu_skin_effective_fill"], "skin_top": p["tpu_skin_effective_fill"]}

    def balance(extra=None):
        items = [(g, h02.centroid(parts[n])) for n, g in masses.items()]
        items += [(ball[n].val().Volume()/1000*rho*fill[n], h02.centroid(ball[n])) for n in fill]
        if extra:
            items.append(extra)
        M = sum(g for g, _ in items)
        mom = [sum(g*getattr(c_, a) for g, c_ in items) for a in "xyz"]
        return M, mom

    M0, mom0 = balance()
    cg0 = [v/M0 for v in mom0]
    mnorm = math.sqrt(sum(v*v for v in mom0))
    u_w = tuple(-v/mnorm for v in mom0)
    r_w = p["trim_weight_radius_mm"]
    w_g = mnorm/r_w
    wd = p["trim_weight_diameter_mm"]
    rho_b = p["brass_density_g_cm3"]/1000
    w_len = w_g/(rho_b*math.pi*(wd/2)**2)
    brass = along(u_w, r_w - w_len/2, r_w + w_len/2, wd/2)
    parts["counterweight_dummy"] = brass
    masses["counterweight_dummy"] = w_g
    # Foam sleeve: the brass is wrapped in foam tape that is compressed to about 60 % in the
    # bore, which absorbs print tolerance; the bore stops at the brass outer end (no gap toward
    # the skin); the gap toward the core is filled with putty.
    bore_d = wd + 2*p["trim_weight_foam_mm"]*p["foam_compressed_ratio"]
    bore = along(u_w, 12.0, r_w + w_len/2, bore_d/2)
    for n in ("liner_bottom", "liner_top"):
        ball[n] = ball[n].cut(bore)
    M1, mom1 = balance()
    cg1 = [v/M1 for v in mom1]
    shells = {"shell_top": ball["liner_top"].union(ball["skin_top"]),
              "shell_bottom": ball["liner_bottom"].union(ball["skin_bottom"])}

    report = {"revision": p["revision"], "units": "mm", "status": p["status"],
              "coordinates": "Origin = ball centre; core axis = Z; +X = receiver coil (down in the dock); equator split at Z=0.",
              "physical_measurements_verified": False, "powered_use_approved": False}
    # The brass is pressed into a smaller TPU bore on purpose; check clearances with a
    # brass copy at the bore size so the intended press fit is not reported as a collision.
    check = {**parts, "counterweight_dummy": along(u_w, r_w - w_len/2, r_w + w_len/2, min(wd, bore_d)/2 - 0.01)}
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
    liner_min = r_skin - core_r

    # Impact budget: usable stroke = part of the thinnest liner the lattice can compress.
    stroke = liner_min*p["lattice_usable_strain"]/1000
    impact = {}
    for lvl, d in p["impact_levels"].items():
        ideal = d["speed_m_s"]**2/(2*stroke)/G
        impact[lvl] = {**d, "ideal_core_g": round(ideal), "expected_peak_g": round(ideal*p["impact_peak_factor"])}

    gap = dock_info["tx_coil_front_x_mm"] - rx_info["coil_front_x_mm"]
    report["fit"] = {"core_cylinder_mm": {"diameter": round(2*ro, 1), "height": round(hc, 1)},
                     "core_max_radius_mm": round(core_r, 2), "liner_min_thickness_mm": round(liner_min, 2),
                     "boss_to_cell_min_distance_mm": round(boss_d, 2),
                     "receiver": rx_info, "dock": dock_info, "coil_to_coil_gap_mm": round(gap, 3),
                     "magnet_gap_mm": round(dock_mag_r - rx["r_mo"], 2),
                     "magnet_polarity": "all ball magnets same pole facing out; all dock magnets the opposite pole facing the ball",
                     "lead_channel": lead_info,
                     "leds": "strip round the wall (about 12) + 2 x 3 on the lid + 2 x 3 under the floor",
                     "speaker_module": spk_info, "speaker_lead_channel": spk_lead_info,
                     "impact": impact,
                     "print_parts": "2 TPU hemispheres (opal skin region dense, clear sparse lattice)"}

    liner_g = sum(ball[n].val().Volume()/1000*rho*fill[n] for n in ("liner_bottom", "liner_top"))
    skin_g = sum(ball[n].val().Volume()/1000*rho*fill[n] for n in ("skin_bottom", "skin_top"))
    core_g = sum(masses.values())
    report["mass"] = {"core_and_parts_g": round(core_g, 1),
                      "tpu_shells_g": round(liner_g + skin_g, 1), "ball_total_g": round(M1, 1),
                      "tpu_filament_per_ball_g": round((liner_g + skin_g)*p["tpu_print_waste_factor"], 0),
                      "ball_cg_without_trim_mm": [round(v, 2) for v in cg0],
                      "ball_cg_offset_without_trim_mm": round(math.sqrt(sum(v*v for v in cg0)), 2),
                      "trim_weight": {"brass_g": round(w_g, 2), "diameter_mm": wd, "length_mm": round(w_len, 1),
                                      "direction": [round(v, 3) for v in u_w], "centre_radius_mm": r_w,
                                      "bore_diameter_mm": round(bore_d, 2),
                                      "brass_inner_end_radius_mm": round(r_w - w_len/2, 1),
                                      "foam_tape_mm": p["trim_weight_foam_mm"], "pocket": "brass wrapped once in foam tape, pushed into the TPU bore (closed at the brass outer end); fill the gap between the brass and the core cavity with weight putty (also used to trim the balance); insert before the core"},
                      "ball_cg_with_trim_mm": [round(v, 2) for v in cg1],
                      "part_masses_g": {k: round(v, 2) for k, v in masses.items()},
                      "note": "Planning estimate incl. TPU shells (uniform effective fill). Wires and glue excluded: "
                              "do the rolling test and trim with the spare pocket length."}

    out = args.output
    out.mkdir(parents=True, exist_ok=True)
    grey, white, green = (0.55, 0.55, 0.58), (0.96, 0.96, 0.96), (0.15, 0.40, 0.25)
    colors = {"base": (0.60, 0.68, 0.80), "lid": (0.42, 0.50, 0.66), "shelf": (0.70, 0.77, 0.85),
              "coil_holder": (0.55, 0.62, 0.72), "board_envelope": (0.10, 0.61, 0.43),
              "battery_dummy": (0.98, 0.59, 0.22), "jst_dummy": (0.95, 0.95, 0.92), "motor_dummy": grey,
              "haptic_dummy": (0.12, 0.30, 0.65), "led_switch_dummy": (0.20, 0.45, 0.30),
              "bulk_cap_dummy": (0.15, 0.15, 0.18), "rx_coil_dummy": (0.72, 0.45, 0.20), "rx_board_dummy": green,
              "speaker_dummy": (0.20, 0.20, 0.22), "amp_dummy": (0.10, 0.25, 0.55),
              "led_ring_dummy": white, "led_top_pos_dummy": white, "led_top_neg_dummy": white,
              "led_bottom_pos_dummy": white, "led_bottom_neg_dummy": white,
              "shell_top": (0.95, 0.95, 0.93), "shell_bottom": (0.95, 0.95, 0.93),
              "dock_body": (0.90, 0.90, 0.88), "dock_bottom": (0.75, 0.75, 0.73),
              "tx_coil_dummy": (0.72, 0.45, 0.20), "tx_board_dummy": green,
              "coil_cap": (0.47, 0.55, 0.68), "speaker_cup": (0.47, 0.55, 0.68), "counterweight_dummy": (0.80, 0.64, 0.25),
              **{f"{s}_magnet_{i}": (0.62, 0.64, 0.68) for s in ("ball", "dock") for i in range(1, 9)}}
    named = {("coil_holder" if n == "connector_holder" else n): s for n, s in {**parts, **dock}.items()}
    assembly = cq.Assembly(name="H0.6_ball_and_dock")
    for name, part in {**named, **shells}.items():
        h02.export_part(part, out, name)
        assembly.add(part, name=name, color=cq.Color(*colors[name]))
    for name, part in ball.items():
        h02.export_part(part, out, name)
    assembly.export(str(out / "assembly.step"))

    def flat_export(part, folder, name, rot=None, ref=None):
        if rot:
            part = part.rotate((0, 0, 0), rot[0], rot[1])
            ref = ref.rotate((0, 0, 0), rot[0], rot[1]) if ref is not None else None
        verts, _ = (ref if ref is not None else part).val().tessellate(0.05, 0.1)
        folder.mkdir(parents=True, exist_ok=True)
        cq.exporters.export(part.translate((0, 0, -min(v.z for v in verts))), str(folder / f"{name}.stl"),
                            tolerance=0.05, angularTolerance=0.1)

    rigid = out / "print_stl" / "rigid_PETG"
    rot = {"lid": ((1, 0, 0), 180), "coil_holder": ((0, 1, 0), -90), "coil_cap": ((0, 1, 0), 90),
           "dock_body": ((0, 1, 0), 90), "dock_bottom": ((0, 1, 0), 90)}
    for name in PRINTED_RIGID:
        part = named[name]
        if name == "speaker_cup":                       # guard face on the bed
            part = part.rotate((0, 0, 0), (0, 0, 1), -sm["psi"]).rotate((0, 0, 0), (0, 1, 0), 90)
        flat_export(part, rigid, name, rot.get(name))
    tpu = out / "print_stl" / "TPU_opal_shell"
    for half in ("top", "bottom"):
        r = ((1, 0, 0), 180) if half == "top" else None
        flat_export(shells[f"shell_{half}"], tpu, f"shell_{half}", r)
        flat_export(ball[f"skin_{half}"], tpu, f"modifier_skin_{half}", r, ref=shells[f"shell_{half}"])
    preview = out / "preview_only"
    preview.mkdir(exist_ok=True)
    for name, part in h03.preview_halves(ball).items():
        cq.exporters.export(part, str(preview / f"{name}.stl"), tolerance=0.08, angularTolerance=0.12)
    halfbox = span_box(-80, 80, -80, 0, -80, 80)
    for name in ("dock_body", "coil_holder", "coil_cap", "speaker_cup", "base", "lid", "shelf"):
        cq.exporters.export(named[name].intersect(halfbox), str(preview / f"{name}_cut.stl"),
                            tolerance=0.05, angularTolerance=0.1)
    report["files"] = {"rigid_print": f"print_stl/rigid_PETG: {', '.join(PRINTED_RIGID)}",
                       "tpu_print": "print_stl/TPU_opal_shell: shell_top, shell_bottom (+ modifier_skin_* = dense opal skin region)"}
    report["source_hashes"] = {f.name: hashlib.sha256(f.read_bytes()).hexdigest()
                               for f in (Path(__file__), Path(h05.__file__), Path(h3w.__file__),
                                         Path(h03.__file__), Path(h02.__file__), args.params)}
    (out / "validation.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({k: report[k] for k in ("fit", "mass")}, indent=1, ensure_ascii=False))


if __name__ == "__main__":
    main()
