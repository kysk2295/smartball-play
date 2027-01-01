#!/usr/bin/env python3
"""SmartBall H0.3: H0.2 case + LED window, board hold-down, wire strain relief,
motor-driver space, and the split liner/skin of the whole ball.
Ball-centre coordinates, +X = charging connector, units mm."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path

import cadquery as cq

import build_h02_case as h02
from build_h02_case import EPS, box, span_box, cylinder

HERE = Path(__file__).resolve().parent
DEFAULT_OUTPUT = HERE.parent / "exports" / "H0.3"
PRINTED_RIGID = ("base", "shelf", "lid", "connector_holder")
BALL_PARTS = ("liner_bottom", "liner_top", "skin_bottom", "skin_top")


def load_params(path):
    q = json.loads(path.read_text())
    p = json.loads((path.parent / q["base_parameters"]).read_text())
    p.update({k: v for k, v in q.items() if k != "provenance"})
    p["provenance"] = {**p.get("provenance", {}), **q.get("provenance", {})}
    return p


def add_case_features(p, parts, geom, cz):
    """Features on top of the H0.2 case, all in ball coordinates."""
    c = p["side_clearance_mm"]
    bl, bw, bh = p["board_envelope_mm"]
    height, lid_t = geom["height"] - cz, p["lid_mm"]     # lid underside / thickness
    board_z = geom["board_z"] - cz
    board_x0 = geom["board_x0"]

    # LED pods: raised boss with a pocket on the lid top and under the floor,
    # each holding an outward-facing LED module; wires run in a surface groove
    # to a hole into the +X free space.
    ml, mw, mh = p["led_module_mm"]
    bl_, bw_, bh_ = p["led_pod_boss_mm"]
    pod_floor = p["led_pod_floor_mm"]
    gw, gd = p["led_wire_groove_mm"]
    hx, hy = p["led_wire_hole_xy"]
    hd = p["led_wire_hole_diameter_mm"]
    top_z = height + lid_t
    bottom_z = -geom["closed_height"]/2
    R = 3.0
    lid_boss = h02.rounded_box(bl_, bw_, bh_ + EPS, R).translate((0, 0, top_z - EPS))
    base_boss = h02.rounded_box(bl_, bw_, bh_ + EPS, R).translate((0, 0, bottom_z - bh_))
    parts["lid"] = parts["lid"].union(lid_boss)
    parts["base"] = parts["base"].union(base_boss)
    pocket_depth = mh
    lid_pocket = span_box(-(ml/2 + c), ml/2 + c, -(mw/2 + c), mw/2 + c,
                          top_z + bh_ - pocket_depth, top_z + bh_ + 1)
    base_pocket = span_box(-(ml/2 + c), ml/2 + c, -(mw/2 + c), mw/2 + c,
                           bottom_z - bh_ - 1, bottom_z - bh_ + pocket_depth)
    if top_z + bh_ - pocket_depth < height + pod_floor:
        raise ValueError("LED pocket breaks through the lid")
    parts["lid"] = parts["lid"].cut(lid_pocket)
    parts["base"] = parts["base"].cut(base_pocket)
    for target, z_face, sign in (("lid", top_z, 1), ("base", bottom_z, -1)):
        z0, z1 = sorted((z_face, z_face - sign*gd))
        groove = (span_box(ml/2 - 2, ml/2, -gw/2 - 4, -mw/2 + 0.5, z0 - 0.01, z1 + 0.01)
                  .union(span_box(ml/2 - 2, hx, hy - gw/2, hy + gw/2, z0 - 0.01, z1 + 0.01))
                  .union(span_box(ml/2 - 2, ml/2, hy - gw/2, -gw/2 - 3.9, z0 - 0.01, z1 + 0.01)))
        hole = cylinder(hd/2, 8, (hx, hy, z_face - 4))
        parts[target] = parts[target].cut(groove).cut(hole)
    parts["led_top_dummy"] = box((ml, mw, mh), (0, 0, top_z + bh_ - mh))
    parts["led_bottom_dummy"] = box((ml, mw, mh), (0, 0, bottom_z - bh_))

    # Lid press ribs hold the board down through 0.5 mm foam tape.
    rib_w, gap = p["lid_press_rib_mm"]
    board_top = board_z + bh
    for sign in (-1, 1):
        y = sign*(bw/2 - 1.0)
        parts["lid"] = parts["lid"].union(span_box(
            board_x0 + 3, board_x0 + bl - 3, y - rib_w/2, y + rib_w/2,
            board_top + gap, height + EPS))

    # Strain-relief posts next to the +X wire port: leads zig-zag around them.
    pr, ph = p["strain_post_mm"]
    shelf_top = board_z
    post_x = geom["inner_l"]/2 - c - 3.5
    for y in (4.5, 9.0):
        parts["shelf"] = parts["shelf"].union(
            cylinder(pr/2, ph + EPS, (post_x, y, shelf_top - EPS)))

    # Motor-driver strip board beside the XIAO (+Y side).
    dl, dw, dh = p["driver_board_mm"]
    dx0 = board_x0 + 3
    dy0 = bw/2 + c + p["board_rim_mm"][0] + 0.5
    parts["driver_dummy"] = span_box(dx0, dx0 + dl, dy0, dy0 + dw, shelf_top, shelf_top + dh)
    return {"led_pods": {"module_mm": p["led_module_mm"], "boss_mm": p["led_pod_boss_mm"],
                         "top_face_z_mm": round(top_z + bh_, 2),
                         "bottom_face_z_mm": round(bottom_z - bh_, 2),
                         "wire_hole_xy_mm": p["led_wire_hole_xy"]},
            "board_press_gap_mm": gap,
            "strain_posts_xy_mm": [[round(post_x, 2), 4.5], [round(post_x, 2), 9.0]],
            "driver_strip_xy_mm": [[round(dx0, 2), round(dy0, 2)],
                                   [round(dx0 + dl, 2), round(dy0 + dw, 2)]]}


def cavity(p, geom, parts):
    """Space the liner leaves for the case, the counterweight cup, the
    connector holder and the lead channel."""
    cl = p["liner_cavity_clearance_mm"]
    L, W, H = geom["L"], geom["W"], geom["closed_height"]
    R = p["outer_vertical_radius_mm"]
    core = h02.rounded_box(L + 2*cl, W + 2*cl, H + 2*cl, R + cl).translate((0, 0, -H/2 - cl))
    cwy, cwz, _ = p["counterweight_mm"]
    t = p["counterweight_cup_wall_mm"]
    core = core.union(span_box(geom["cup_x0"] - cl, -L/2 + 1, -(cwy/2 + c_(p) + t) - cl,
                               cwy/2 + c_(p) + t + cl, -H/2 - cl, -H/2 + cwz + t + cl))
    hr = p["connector_holder_radius_mm"] + cl
    back = p["connector_holder_back_x_mm"] - cl
    r_skin = p["ball_diameter_mm"]/2 - p["assumed_skin_mm"]
    core = core.union(cq.Workplane("XY").add(cq.Solid.makeCylinder(
        hr, r_skin - back + 2, cq.Vector(back, 0, 0), cq.Vector(1, 0, 0))))
    bl_, bw_, bh_ = p["led_pod_boss_mm"]
    for z0 in (H/2 - EPS, -H/2 - bh_ - cl):
        core = core.union(h02.rounded_box(bl_ + 2*cl, bw_ + 2*cl, bh_ + cl + EPS, 3 + cl)
                          .translate((0, 0, z0)))
    r0, r1 = p["light_cone_radius_mm"]
    r_skin_ = p["ball_diameter_mm"]/2 - p["assumed_skin_mm"]
    z_face = H/2 + bh_
    for sign in ((1, -1) if p.get("light_cones", True) else ()):
        cone = cq.Solid.makeCone(r0, r1, r_skin_ + 2 - z_face,
                                 cq.Vector(0, 0, sign*z_face), cq.Vector(0, 0, sign))
        core = core.union(cq.Workplane("XY").add(cone))
    cw_, ch_ = p["wire_channel_mm"]
    port_z = geom["board_z"] - H/2 + 0.5 + p["wire_port_mm"][1]/2
    core = core.union(span_box(L/2 - 1, back + 1, -cw_/2, cw_/2,
                               port_z - ch_/2, port_z + ch_/2))
    return core, port_z


def c_(p):
    return p["side_clearance_mm"]


def build_ball(p, core, skin_hole=True):
    r_out = p["ball_diameter_mm"]/2
    r_skin = r_out - p["assumed_skin_mm"]
    w, h, _ = p["magnet_connector_mm"]
    c = c_(p)
    big = r_out + 2
    lower = span_box(-big, big, -big, big, -big, 0)
    upper = span_box(-big, big, -big, big, 0, big)
    sphere = lambda r: cq.Workplane("XY").sphere(r)

    liner = sphere(r_skin).cut(core)
    r0, rw, rh = p["liner_align_ring_mm"]
    ring = (cq.Workplane("XY").circle(r0 + rw).circle(r0).extrude(rh + EPS)
            .translate((0, 0, -EPS)).cut(core))
    groove = (cq.Workplane("XY").circle(r0 + rw + p["align_clearance_mm"])
              .circle(r0 - p["align_clearance_mm"]).extrude(rh + p["align_clearance_mm"]))
    liner_bottom = liner.intersect(lower).union(ring)
    liner_top = liner.intersect(upper).cut(groove)

    hole = span_box(r_skin - 1, r_out + 1, -(w/2 + c), w/2 + c, -(h/2 + c), h/2 + c)
    lap_w, lap_h = p["skin_lap_mm"]
    ac = p["align_clearance_mm"]
    s45 = math.sqrt(0.5)

    def shell(sign, inner_end):
        """Revolved half shell profile in the XZ plane (r, z)."""
        wp = (cq.Workplane("XZ").moveTo(r_out, 0)
              .threePointArc((r_out*s45, sign*r_out*s45), (0, sign*r_out))
              .lineTo(0, sign*r_skin)
              .threePointArc((r_skin*s45, sign*r_skin*s45), inner_end[0]))
        for pt in inner_end[1:]:
            wp = wp.lineTo(*pt)
        return wp.close().revolve(360, (0, 0, 0), (0, 1, 0))

    # Lower half: inner lip rises above the equator; upper half: matching rebate.
    skin_bottom = shell(-1, [(r_skin, 0), (r_skin, lap_h), (r_skin + lap_w, lap_h),
                             (r_skin + lap_w, 0)])
    zr = lap_h + ac
    skin_top = shell(1, [(math.sqrt(r_skin**2 - zr**2), zr), (r_skin + lap_w + ac, zr),
                         (r_skin + lap_w + ac, 0)])
    if skin_hole:
        skin_bottom, skin_top = skin_bottom.cut(hole), skin_top.cut(hole)
    return {"liner_bottom": liner_bottom, "liner_top": liner_top,
            "skin_bottom": skin_bottom, "skin_top": skin_top}


def preview_halves(ball):
    """Visual-only y <= 0 halves for cutaway renders."""
    half = span_box(-60, 60, -60, 0, -60, 60)
    return {f"{n}_cut": s.intersect(half) for n, s in ball.items()}


def section_svg(core, p, path):
    """1:1 equator template for carving a store-bought foam ball."""
    r_out = p["ball_diameter_mm"]/2
    r_skin = r_out - p["assumed_skin_mm"]
    margin = 12
    size = 2*(r_out + margin)
    face = core.section(0.0)
    paths = []
    for wire in face.wires().vals():
        n = max(8, int(wire.Length()/0.4))
        pts = [wire.positionAt(i/n) for i in range(n)]
        d = " ".join(f"{'M' if i == 0 else 'L'}{v.x + size/2:.2f},{size/2 - v.y:.2f}"
                     for i, v in enumerate(pts)) + " Z"
        paths.append(d)
    o = size/2
    H = p["_closed_height"]
    depth_case = H/2 + p["liner_cavity_clearance_mm"]
    depth_pod = H/2 + p["led_pod_boss_mm"][2] + p["liner_cavity_clearance_mm"]
    cone0, cone1 = (2*r for r in p["light_cone_radius_mm"])
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{size}mm" height="{size + 24}mm" viewBox="0 0 {size} {size + 24}">
<rect width="100%" height="100%" fill="white"/>
<circle cx="{o}" cy="{o}" r="{r_out}" fill="none" stroke="black" stroke-width="0.3"/>
<circle cx="{o}" cy="{o}" r="{r_skin}" fill="none" stroke="#777" stroke-width="0.2" stroke-dasharray="1.5 1"/>
{''.join(f'<path d="{d}" fill="#ffd9a8" stroke="black" stroke-width="0.35"/>' for d in paths)}
<line x1="{o - r_out - 4}" y1="{o}" x2="{o + r_out + 4}" y2="{o}" stroke="#999" stroke-width="0.15"/>
<line x1="{o}" y1="{o - r_out - 4}" x2="{o}" y2="{o + r_out + 4}" stroke="#999" stroke-width="0.15"/>
<text x="{o + r_out - 2}" y="{o - 15}" font-size="3" text-anchor="end" font-family="sans-serif">+X 충전 단자</text>
<g font-family="sans-serif" font-size="3.2">
<text x="6" y="{size + 6}">SmartBall H0.3 적도 단면 파내기 형판 · 100% 크기로 인쇄 · 실선 원 = 공 지름 {p["ball_diameter_mm"]:.0f}mm</text>
<text x="6" y="{size + 11}">주황 = 파낼 영역(케이스+0.5mm, 단자 홀더, 리드 홈). 점선 = 외피 4mm 안쪽선(인쇄형 외피일 때만)</text>
<text x="{size - 6}" y="{size + 17}" text-anchor="end">깊이(적도 기준, 위·아래 각각): 케이스 {depth_case:.1f} · 가운데 LED 자리 {depth_pod:.1f} · 그 위 빛 통로 원뿔 지름 {cone0:.0f}→{cone1:.0f}mm는 외피까지</text>
<line x1="6" y1="{size + 16}" x2="56" y2="{size + 16}" stroke="black" stroke-width="0.5"/>
<line x1="6" y1="{size + 14.5}" x2="6" y2="{size + 17.5}" stroke="black" stroke-width="0.4"/>
<line x1="56" y1="{size + 14.5}" x2="56" y2="{size + 17.5}" stroke="black" stroke-width="0.4"/>
<text x="60" y="{size + 17}">← 이 선이 50mm인지 자로 확인</text>
</g></svg>'''
    path.write_text(svg)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--params", type=Path, default=HERE / "h03_ball_parameters.json")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    p = load_params(args.params)
    h02.validate_parameters(p)

    case_parts, geom = h02.build_case(p)
    cz = geom["closed_height"]/2
    parts = {n: s.translate((0, 0, -cz)) for n, s in case_parts.items()}
    holder, connector, conn_info = h02.build_connector(p)
    parts["connector_holder"], parts["connector_dummy"] = holder, connector
    features = add_case_features(p, parts, geom, cz)
    core, port_z = cavity(p, geom, parts)
    ball = build_ball(p, core)

    report = {"revision": p["revision"], "units": "mm", "status": p["status"],
              "coordinates": "Origin = ball centre; +X = charging connector; equator split at Z=0.",
              "physical_measurements_verified": False, "powered_use_approved": False,
              "case_features": features}
    report["validation"] = h02.validate_parts({**parts, **ball})

    cell = parts["battery_dummy"].val()
    boss_d = [round(b.translate((0, 0, -cz)).val().distance(cell), 3) for b in geom["boss_solids"]]
    if min(boss_d) < p["min_screw_to_cell_mm"]:
        raise ValueError("Screw boss too close to the cell")
    r_out = p["ball_diameter_mm"]/2
    if h02.max_radius(parts["connector_dummy"]) > r_out + 0.02:
        raise ValueError("Connector protrudes beyond the ball surface")
    for name in BALL_PARTS:
        if h02.max_radius(ball[name]) > r_out + 0.02:
            raise ValueError(f"{name} exceeds ball diameter")
    min_liner = min(ball[n].val().distance(parts[m].val())
                    for n in ("liner_bottom", "liner_top") for m in ("base", "lid"))
    report["fit"] = {"boss_to_cell_min_distance_mm": min(boss_d),
                     "liner_to_case_min_gap_mm": round(min_liner, 3),
                     "lead_channel_centre_z_mm": round(port_z, 2),
                     "connector": conn_info}

    # Weight: rigid parts from H0.2 assumptions; liner/skin two ways.
    mb = h02.mass_balance(p, parts, geom["counterweight_center_x"])
    vol = {n: ball[n].val().Volume()/1000 for n in BALL_PARTS}
    liner_cm3 = vol["liner_bottom"] + vol["liner_top"]
    skin_cm3 = vol["skin_bottom"] + vol["skin_top"]
    core_g = (mb["total_without_counterweight_g"] + mb["brass_needed_to_centre_x_g"]
              + p["driver_board_g"] + p["led_modules_g"])
    dc = parts["driver_dummy"].val().Center()
    cg = mb["cg_with_counterweight_mm"]
    w0 = core_g - p["driver_board_g"] - p["led_modules_g"]
    mb["cg_with_counterweight_and_driver_mm"] = [
        round((cg[i]*(w0 + p["led_modules_g"]) + p["driver_board_g"]*getattr(dc, a))/core_g, 2)
        for i, a in enumerate("xyz")]
    report["mass"] = {
        "core_g": round(core_g, 1),
        "liner_volume_cm3": round(liner_cm3, 1), "skin_volume_cm3": round(skin_cm3, 1),
        "foam_ball_route_g": round(core_g + (liner_cm3 + skin_cm3)*p["foam_density_g_cm3"], 1),
        "tpu_print_route_g": round(core_g + liner_cm3*p["tpu_density_g_cm3"]*p["tpu_liner_effective_fill"]
                                   + skin_cm3*p["tpu_density_g_cm3"]*p["tpu_skin_effective_fill"], 1),
        "case_balance": mb,
        "note": "Planning estimate only. Foam route assumes 0.05 g/cm3 soft PU foam for skin+liner.",
    }

    out = args.output
    out.mkdir(parents=True, exist_ok=True)
    colors = {"base": (0.60, 0.68, 0.80), "lid": (0.42, 0.50, 0.66), "shelf": (0.70, 0.77, 0.85),
              "connector_holder": (0.55, 0.62, 0.72), "board_envelope": (0.10, 0.61, 0.43),
              "battery_dummy": (0.98, 0.59, 0.22), "jst_dummy": (0.95, 0.95, 0.92),
              "motor_dummy": (0.55, 0.55, 0.58), "connector_dummy": (0.15, 0.17, 0.20),
              "counterweight_dummy": (0.80, 0.64, 0.25), "driver_dummy": (0.20, 0.45, 0.30),
              "led_top_dummy": (0.96, 0.96, 0.96), "led_bottom_dummy": (0.96, 0.96, 0.96),
              "liner_bottom": (0.97, 0.80, 0.42), "liner_top": (0.97, 0.80, 0.42),
              "skin_bottom": (0.13, 0.30, 0.52), "skin_top": (0.13, 0.30, 0.52)}
    assembly = cq.Assembly(name="H0.3_ball")
    for name, part in {**parts, **ball}.items():
        h02.export_part(part, out, name)
        assembly.add(part, name=name, color=cq.Color(*colors[name]))
    assembly.export(str(out / "assembly.step"))
    rigid = out / "print_stl" / "rigid_PETG"
    for name in PRINTED_RIGID:
        h02.export_print_stl(parts[name], rigid, name)
    soft = out / "print_stl" / "soft_TPU_option"
    soft.mkdir(parents=True, exist_ok=True)
    for name in BALL_PARTS:
        part = ball[name]
        if name.endswith("_top"):
            part = part.rotate((0, 0, 0), (1, 0, 0), 180)   # equator face down
        verts, _ = part.val().tessellate(0.05, 0.1)
        part = part.translate((0, 0, -min(v.z for v in verts)))
        cq.exporters.export(part, str(soft / f"{name}.stl"), tolerance=0.08, angularTolerance=0.12)
    p["_closed_height"] = geom["closed_height"]
    section_svg(core, p, out / "foam_carving_template_equator.svg")
    preview = out / "preview_only"
    preview.mkdir(exist_ok=True)
    for name, part in preview_halves(ball).items():
        cq.exporters.export(part, str(preview / f"{name}.stl"), tolerance=0.08, angularTolerance=0.12)
    report["files"] = {"step": [f"{n}.step" for n in {**parts, **ball}],
                       "rigid_print": f"print_stl/rigid_PETG: {', '.join(PRINTED_RIGID)}",
                       "soft_print_option": f"print_stl/soft_TPU_option: {', '.join(BALL_PARTS)}",
                       "foam_template": "foam_carving_template_equator.svg (print at 100%)"}
    report["source_hashes"] = {f.name: hashlib.sha256(f.read_bytes()).hexdigest()
                               for f in (Path(__file__), Path(h02.__file__), args.params,
                                         args.params.parent / p["base_parameters"])}
    (out / "validation.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({k: report[k] for k in ("case_features", "fit", "mass")}, indent=1,
                     ensure_ascii=False))


if __name__ == "__main__":
    main()
