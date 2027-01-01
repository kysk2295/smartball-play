#!/usr/bin/env python3
"""SmartBall charging dock 2: sized for the real transmitter (large round coil with
one cut edge + long micro-USB board). Base tray + seat + a small board stop, no screws,
no supports. Dock coordinates: origin = ball centre, Z up, +Y = USB side, units mm.
(Ball +X, the receiver coil side, points to -Z.)"""
from __future__ import annotations

import argparse
import itertools
import json
import math
from pathlib import Path

import cadquery as cq

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "exports" / "H0.8_dock2"
BALL = HERE.parent / "exports" / "H0.8"


def box(x0, x1, y0, y1, z0, z1):
    return cq.Workplane("XY").box(x1 - x0, y1 - y0, z1 - z0, centered=False).translate((x0, y0, z0))


def cyl(r, z0, z1, x=0.0, y=0.0):
    return cq.Workplane("XY").circle(r).extrude(z1 - z0).translate((x, y, z0))


def ring(r0, r1, z0, z1):
    return cyl(r1, z0, z1).cut(cyl(r0, z0 - 1, z1 + 1))


def polar(r, deg_from_y, side=1):
    a = math.radians(deg_from_y)
    return side*r*math.sin(a), r*math.cos(a)


def levels(p):
    z = {"under": -(p["ball_r_mm"] + p["seat_relief_mm"] + p["cup_floor_mm"])}
    z["ferrite_bottom"] = z["under"] - p["tx_coil_total_t_mm"]
    z["shelf"] = z["ferrite_bottom"] - p["foam_mm"]
    z["floor_top"] = z["shelf"] - 0.2 - p["tx_board_stack_mm"] - p["board_under_mm"]
    z["table"] = z["floor_top"] - p["floor_mm"]
    z["plug_top"] = z["under"] + p["plug_h_mm"]
    # Front face of the TX winding. Dock 3 lifts the coil through a window in the seat with
    # shims under it; the base does not change.
    z["tx_front"] = p.get("tx_front_z_mm", z["under"])
    return z


def build_seat(p, z):
    """Seat: flat underside on the coil, spherical top. The ball touches only the outer band."""
    rb, rr = p["ball_r_mm"], p["ball_r_mm"] + p["seat_relief_mm"]
    a0, a1 = (math.radians(a) for a in p["seat_band_deg"])
    at = lambda r, a: (r*math.sin(a), -r*math.cos(a))
    R = p["outer_r_mm"]
    rp = R - p["wall_mm"] - p["plug_gap_mm"]
    top = at(rb, a1)
    zr = top[1] + 1.2
    a_in = a0 - math.radians(1.2)
    seat = (cq.Workplane("XZ").moveTo(0, z["under"]).lineTo(rp, z["under"]).lineTo(rp, z["plug_top"])
            .lineTo(R, z["plug_top"] + R - rp).lineTo(R, z["plug_top"] + R - rp + 3)
            .lineTo(p["rim_outer_r_mm"], zr - 1.0).lineTo(p["rim_outer_r_mm"] - 1.0, zr)
            .lineTo(top[0] + 1.8, zr).lineTo(*top)
            .threePointArc(at(rb, (a0 + a1)/2), at(rb, a0)).lineTo(*at(rr, a_in))
            .threePointArc(at(rr, a_in/2), (0, -rr)).close().revolve(360, (0, 0, 0), (0, 1, 0)))
    if "window_d_mm" in p:
        seat = seat.cut(cyl(p["window_d_mm"]/2, z["under"] - 1, 0))
        # Square the window off at the lead groove: its roof is then a plain bridge from side to side.
        gw, rw = p["lead_groove_mm"][0]/2, p["window_d_mm"]/2
        seat = seat.cut(box(-gw, gw, -rw, 0, z["under"] - 1, 0))
    w, d, y0, y1 = p["lead_groove_mm"]
    seat = seat.cut(box(-w/2, w/2, -y1, -y0, z["under"] - 1, z["under"] + d))
    # USB side of the outer wall is flat, same plane as the base.
    seat = seat.cut(box(-R, R, p["usb_flat_y_mm"], R + 1, z["under"] - 1, zr + 1))
    # Snap beads (3 short arcs) and the turning key on the lead side.
    h, bh = p["snap_mm"]
    zb = (z["under"] + z["plug_top"])/2
    for start in (50, 170, 290):
        bead = (cq.Workplane("XZ").moveTo(rp - 0.5, zb - bh/2 - 0.2).lineTo(rp, zb - bh/2).lineTo(rp + h, zb)
                .lineTo(rp, zb + bh/2).lineTo(rp - 0.5, zb + bh/2 + 0.2).close())
        b = bead.revolve(20, (0, 0, 0), (0, 1, 0)).rotate((0, 0, 0), (0, 0, 1), start - 10)
        seat = seat.union(b)
    kw = p["key_w_mm"]
    key = box(-kw/2, kw/2, -(rp + 1.3), -(rp - 1), z["under"], z["plug_top"] + 0.6)
    return seat.union(key), zr, rp


def build_base(p, z, rp):
    R, wall = p["outer_r_mm"], p["wall_mm"]
    ri = R - wall
    zt = z["plug_top"]
    cone_top = zt + R - rp                       # seat cone, minus a 0.15 mm gap
    base = (cq.Workplane("XZ").moveTo(0, z["table"]).lineTo(R - 0.8, z["table"]).lineTo(R, z["table"] + 0.8)
            .lineTo(R, cone_top - 0.35).lineTo(R - 0.35, cone_top - 0.7).lineTo(ri, zt - 0.05)
            .lineTo(ri, z["floor_top"]).lineTo(0, z["floor_top"])
            .close().revolve(360, (0, 0, 0), (0, 1, 0)))
    h, bh = p["snap_mm"]
    zb = (z["under"] + zt)/2
    groove = (cq.Workplane("XZ").moveTo(ri - 0.5, zb - 1.2).lineTo(ri, zb - 0.9).lineTo(ri + h, zb)
              .lineTo(ri, zb + 0.9).lineTo(ri - 0.5, zb + 1.2).close().revolve(360, (0, 0, 0), (0, 1, 0)))
    base = base.cut(groove.cut(box(-14, 14, 0, 60, -90, 0)))   # no groove in the flat USB wall

    # Board bay: two rails, front lip and wall block, slots for the stop plate.
    bw, rail, sh = p["bay_w_mm"]/2, p["rail_mm"], z["shelf"]
    yf = p["usb_flat_y_mm"]
    rx, rh, rd = p["usb_recess_mm"]
    lx, lh, lt = p["usb_lip_mm"]
    y_pcb = yf - rd - lt
    slot_t = p["stop_mm"][0] + 0.25
    y_rear = y_pcb - p["tx_board_mm"][1]
    slots = [y_rear - 0.3 - slot_t/2 + p["stop_pitch_mm"]*(2 - i) for i in range(p["stop_slots"])]
    y_back = slots[-1] - 2.2
    inside = cyl(ri + 0.5, z["table"], sh)
    add = box(-bw - rail, -bw, y_back, yf, z["floor_top"] - 0.5, sh).union(
        box(bw, bw + rail, y_back, yf, z["floor_top"] - 0.5, sh)).intersect(inside)
    front = box(-bw - rail, bw + rail, y_pcb, yf, z["floor_top"] - 0.5, z["under"] - 1.2)
    base = base.union(add).union(front.intersect(cyl(R - 0.1, z["table"], 0)))
    for y in slots:
        base = base.cut(box(-bw - 1.2, bw + 1.2, y - slot_t/2, y + slot_t/2, z["floor_top"], sh + 1))
    base = base.cut(box(-R, R, yf, R + 1, z["table"] - 1, 0))
    zc = z["floor_top"] + p["usb_centre_above_floor_mm"]
    base = base.cut(box(-rx/2, rx/2, yf - rd, yf + 1, zc - rh/2, zc + rh/2))
    base = base.cut(box(-lx/2, lx/2, y_pcb - 0.1, yf + 1, zc - lh/2, zc + lh/2))

    # Coil shelf: arcs either side of the bay, same height as the rails (foam on top).
    arcs = ring(16.5, 18.7, z["floor_top"] - 0.5, sh)
    base = base.union(arcs.cut(box(-12, 12, -30, 30, -80, 0)))

    # Spring fins: a post each side with two arms; they start on the bed through floor slots.
    r_tip = p["tx_ferrite_range_mm"][0]/2 - 0.1
    pr, ft, px = p["fin_pad_r_mm"], p["fin_t_mm"], p["fin_post_x_mm"]
    pad_top, full_top = z["under"] - 0.7, z["under"] - 2.0
    fins, tips = None, []
    for side in (1, -1):
        base = base.union(box(min(side*(px - 1.5), side*(px + 3)), max(side*(px - 1.5), side*(px + 3)),
                              -4, 2, z["table"], full_top))
        for i, a in enumerate(p["fin_tip_deg"]):
            cx, cy = polar(r_tip + pr, a, side)
            sx, sy = side*px, (0.6 if i == 0 else -2.6)
            L = math.hypot(cx - sx, cy - sy)
            ang = math.degrees(math.atan2(cy - sy, cx - sx))
            # travel zone: free tip to the largest coil, plus margin
            ux, uy = polar(1.0, a, side)
            reach = (p["tx_ferrite_range_mm"][1] - p["tx_ferrite_range_mm"][0])/2 + 0.1
            zone = None
            for s in (0.0, reach/2, reach):
                tx, ty = cx + ux*s, cy + uy*s
                l2, a2 = math.hypot(tx - sx, ty - sy), math.degrees(math.atan2(ty - sy, tx - sx))
                piece = (cq.Workplane("XY").box(l2, ft + 1.8, 60, centered=(False, True, True))
                         .rotate((0, 0, 0), (0, 0, 1), a2).translate((sx, sy, z["table"])))
                piece = piece.union(cyl(pr + 0.9, z["table"] - 30, z["table"] + 30, tx, ty))
                zone = piece if zone is None else zone.union(piece)
            keep = box(min(side*(px - 1.5), side*(px + 3)), max(side*(px - 1.5), side*(px + 3)), -4, 2, -90, 0)
            base = base.cut(zone.cut(keep).intersect(box(-60, 60, -60, 60, z["table"] - 1, z["floor_top"] + 0.01)))
            arm = (cq.Workplane("XY").box(L, ft, full_top - z["table"], centered=(False, True, False))
                   .rotate((0, 0, 0), (0, 0, 1), ang).translate((sx, sy, z["table"])))
            pad = cyl(pr, z["table"], pad_top, cx, cy).faces(">Z").chamfer(1.3)
            fin = arm.union(pad)
            fins = fin if fins is None else fins.union(fin)
            tips.append((cx, cy, L))
    base = base.union(fins)

    # Air / light slots in the side wall at board height.
    for a in (62, 74, 106, 118):
        for side in (1, -1):
            x, y = polar(R, a, side)
            s = (cq.Workplane("XY").box(12, 2.4, 6.0).rotate((0, 0, 0), (0, 0, 1), math.degrees(math.atan2(y, x)))
                 .translate((x, y, z["floor_top"] + 4.2)))
            base = base.cut(s)
    # Key notch, coin slot to open, rubber-foot recesses.
    kw = p["key_w_mm"] + 0.5
    base = base.cut(box(-kw/2, kw/2, -(rp + 1.3 + 0.35), -(ri - 1), z["under"] - 0.4, 0))
    base = base.cut(box(-7, 7, -(R + 1), -(R - 1.3), cone_top - 2.2, 0))
    fd, fh = p["feet_mm"]
    for a in (45, 135):
        for side in (1, -1):
            x, y = polar(32.5, a, side)
            base = base.cut(cyl(fd/2, z["table"] - 1, z["table"] + fh, x, y))
    info = {"stop_slot_y_mm": [round(y, 2) for y in slots], "pcb_front_y_mm": y_pcb,
            "board_length_range_mm": [round(y_pcb - slots[0] - slot_t/2, 1), round(y_pcb - slots[-1] - slot_t/2, 1)],
            "fin_arm_mm": round(tips[0][2], 1)}
    return base, fins, info


def build_stop(p, z, slot_y):
    t, h = p["stop_mm"]
    w = p["bay_w_mm"]/2 + 1.0
    s = box(-w, w, slot_y - t/2, slot_y + t/2, z["floor_top"] + 0.05, z["floor_top"] + 0.05 + h)
    return s.cut(box(-4.5, 4.5, slot_y - 2, slot_y + 2, z["floor_top"] + 3.0, 0))   # wire notch


def build_shim(p):
    """Flat disc under the coil. The radial slot lets a lead pass below the ferrite."""
    d, t, slot = p["shim_mm"]
    s = cyl(d/2, 0, t).cut(box(-40, 40, p["tx_ferrite_cut_mm"], 40, -1, t + 1))
    return s.cut(box(-slot/2, slot/2, -40, 0, -1, t + 1)).cut(cyl(slot/2, -1, t + 1))


def dummies(p, z, ferrite_d=None, y_pcb=0.0):
    d = ferrite_d or p["tx_ferrite_d_mm"]
    zf = z["tx_front"] - p["tx_coil_total_t_mm"]
    ferrite = cyl(d/2, zf, zf + p["tx_ferrite_t_mm"]).cut(cyl(2.6, zf - 1, 0))
    ferrite = ferrite.cut(box(-40, 40, p["tx_ferrite_cut_mm"], 40, zf - 1, 0))
    wo, wi = p["tx_winding_mm"]
    winding = ring(wi/2, wo/2, zf + p["tx_ferrite_t_mm"], z["tx_front"])
    ld = p["tx_lead_d_mm"]
    lead = box(-4, -4 + ld, -(d/2 + 1), -wi/2, z["tx_front"], z["tx_front"] + ld)
    bw, bl, bt = p["tx_board_mm"]
    z0 = z["floor_top"] + p["board_under_mm"]
    board = box(-bw/2, bw/2, y_pcb - bl, y_pcb, z0, z0 + bt)
    uw, uh, ul = p["usb_shell_mm"]
    usb = box(-uw/2, uw/2, y_pcb - ul + 0.8, y_pcb + 0.8, z0 + bt, z0 + bt + uh)
    chips = box(-5, 5, y_pcb - 35, y_pcb - 16, z0 + bt, z0 + bt + 1.7)
    return {"tx_ferrite": ferrite, "tx_winding": winding, "tx_lead": lead,
            "tx_board": board, "tx_usb": usb, "tx_chips": chips}


def overlap(a, b):
    v = a.intersect(b).vals()
    return sum(s.Volume() for s in v) if v else 0.0


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--params", type=Path, default=HERE / "h08_dock2_parameters.json")
    ap.add_argument("--output", type=Path, default=OUT)
    a = ap.parse_args()
    p = json.loads(a.params.read_text())
    z = levels(p)
    seat, z_rim, rp = build_seat(p, z)
    base, fins, info = build_base(p, z, rp)
    stop = build_stop(p, z, info["stop_slot_y_mm"][2])
    parts = {"dock2_base": base, "dock2_seat": seat, "dock2_stop": stop}
    dum = dummies(p, z, y_pcb=info["pcb_front_y_mm"])

    problems = []
    for n, s in parts.items():
        if not s.val().isValid() or len(s.solids().vals()) != 1:
            problems.append(f"{n}: valid={s.val().isValid()} solids={len(s.solids().vals())}")
    rigid_base = base.cut(fins)                       # fins bend, so check them apart
    pairs = {}
    if "ball_steps" in p:                             # newer ball, already standing on its charging spot
        ball = {n: cq.importers.importStep(str((a.params.parent / f).resolve())) for n, f in p["ball_steps"].items()}
    else:
        ball = {n: cq.importers.importStep(str(BALL / f"{n}.step")).rotate((0, 0, 0), (0, 1, 0), 90)
                for n in ("shell_bottom", "shell_top")}
    every = {"base": rigid_base, "seat": seat, "stop": stop, **dum, **ball}
    for (n1, s1), (n2, s2) in itertools.combinations(every.items(), 2):
        if n1.startswith("tx_") and n2.startswith("tx_") or n1.startswith("shell"):
            continue
        v = overlap(s1, s2)
        pairs[f"{n1} / {n2}"] = round(v, 3)
        if v > 0.05:
            problems.append(f"overlap {n1} / {n2}: {v:.2f} mm3")
    for d in p["tx_ferrite_range_mm"]:
        v = overlap(rigid_base, dummies(p, z, d, info["pcb_front_y_mm"])["tx_ferrite"])
        pairs[f"base / ferrite D{d}"] = round(v, 3)
        if v > 0.05:
            problems.append(f"ferrite D{d} hits the rigid base: {v:.2f} mm3")

    rx_old = json.loads((a.params.parent / p["base_validation"]).read_text())["fit"]["receiver"]["coil_front_x_mm"]
    rx = p.get("rx_coil_front_x_mm", rx_old)
    L, t = info["fin_arm_mm"], p["fin_t_mm"]
    strain = lambda d: 1.5*t*((d - p["tx_ferrite_range_mm"][0])/2 + 0.1)/L**2*100
    bb = base.val().BoundingBox()
    report = {
        "revision": p["revision"], "status": p["status"], "problems": problems, "overlap_mm3": pairs,
        "coil_to_coil_gap_mm": round(-z["tx_front"] - rx, 2), "gap_with_old_coil_holder_mm": round(-z["tx_front"] - rx_old, 2),
        "ball_bottom_above_table_mm": round(-p["ball_r_mm"] - z["table"], 1),
        "size_mm": [round(bb.xlen, 1), round(bb.ylen, 1), round(z_rim - z["table"], 1)],
        "usb_wall_mm": round(p["usb_flat_y_mm"] - (p["outer_r_mm"] - p["wall_mm"]), 2),
        "snap_overlap_mm": round(p["snap_mm"][0] - p["plug_gap_mm"], 2),
        "seat_min_floor_mm": p["cup_floor_mm"] if "window_d_mm" not in p else round(-math.sqrt(
            (p["ball_r_mm"] + p["seat_relief_mm"])**2 - (p["window_d_mm"]/2)**2) - z["under"], 2),
        "seat_over_lead_groove_mm": round(-math.sqrt((p["ball_r_mm"] + p["seat_relief_mm"])**2 - p["lead_groove_mm"][2]**2)
                                          - z["under"] - p["lead_groove_mm"][1], 2),
        "fin_strain_pct": {f"D{d}": round(strain(d), 2) for d in (p["tx_ferrite_d_mm"], p["tx_ferrite_range_mm"][1])},
        "levels_mm": {k: round(v, 2) for k, v in z.items()}, **info,
        "volume_cm3": {n: round(s.val().Volume()/1000, 1) for n, s in parts.items()}}

    a.output.mkdir(parents=True, exist_ok=True)
    pr = a.output / "print_stl"
    pr.mkdir(exist_ok=True)
    asm = cq.Assembly(name="H0.8_dock2")
    col = {"dock2_base": (.94, .94, .92), "dock2_seat": (.94, .94, .92), "dock2_stop": (.94, .94, .92), "tx_ferrite": (.15, .17, .19),
           "tx_winding": (.9, .88, .95), "tx_lead": (.9, .88, .95), "tx_board": (.1, .45, .28), "tx_usb": (.75, .77, .8), "tx_chips": (.08, .08, .1)}
    pv = a.output / "preview_only"
    pv.mkdir(exist_ok=True)
    for n, s in {**parts, **dum}.items():
        cq.exporters.export(s, str(a.output / f"{n}.step")) if n in parts else None
        cq.exporters.export(s, str(pv / f"{n}.stl"), tolerance=.03, angularTolerance=.08)
        asm.add(s, name=n, color=cq.Color(*col[n]))
    for n, s in ball.items():
        cq.exporters.export(s, str(pv / f"{n}.stl"), tolerance=.05, angularTolerance=.1)
    asm.export(str(a.output / "assembly.step"))
    rxc = cq.importers.importStep(str(BALL / "rx_coil_dummy.step")).rotate((0, 0, 0), (0, 1, 0), 90)
    rxc = rxc.translate((0, 0, -rx - rxc.val().BoundingBox().zmin))
    half = box(-80, 0, -80, 80, -90, 80)
    for n, s in {**parts, **dum, "shell_bottom": ball["shell_bottom"], "rx_coil": rxc}.items():
        cq.exporters.export(s.intersect(half), str(pv / f"{n}_cut.stl"), tolerance=.03, angularTolerance=.08)
    if "shim_mm" in p:
        cq.exporters.export(build_shim(p), str(pr / "coil_shim.stl"), tolerance=.03, angularTolerance=.08)
    flat = {**parts, "dock2_stop": stop.rotate((0, 0, 0), (1, 0, 0), 90)}
    for n, s in flat.items():
        b = s.val().BoundingBox()
        s = s.translate((-(b.xmin + b.xmax)/2, -(b.ymin + b.ymax)/2, -b.zmin))
        cq.exporters.export(s, str(pr / f"{n}.stl"), tolerance=.03, angularTolerance=.08)
    (a.output / "validation.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({k: v for k, v in report.items() if k != "overlap_mm3"}, ensure_ascii=False, indent=1))
    print("overlaps > 0:", {k: v for k, v in pairs.items() if v})
    if problems:
        raise SystemExit("PROBLEMS: " + "; ".join(problems))


if __name__ == "__main__":
    main()
