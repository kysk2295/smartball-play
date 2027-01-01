#!/usr/bin/env python3
"""SmartBall H0.7 test coupons, printed before the 16 h hemispheres.

TPU (print_stl/test_coupons/TPU):
  lattice_cube_40x40x20   one mesh, printed 3x at 10 / 15 / 20 % gyroid (feel, light, crush)
  skin_plate_40x40x{2,3,4} skin thickness vs. light spread (print at the skin infill)
  lock_sector_top/bottom  real H0.7 shell geometry round the 180 deg screw: post pocket with foot
                          undercut, screw bore, plug seat, equator lap -> post pull-out, clamp, plug fit
  lock_sector_skin_*      skin-region modifier meshes for the two sectors
  fit_block_tpu           brass trim bore (8.6) and plug bore (5.6) as printed in TPU
PETG (print_stl/test_coupons/PETG):
  fit_block_petg          magnet pockets (6.4 x 2.2) and M2 pilots (1.6 x 11) as printed in PETG

Sector and skin meshes are cut from the exported H0.7 STEP files, so they match the shells.
.venv-cad/bin/python hardware/cad/build_h07_coupons.py
"""
from pathlib import Path

import cadquery as cq

from build_h02_case import span_box

HERE = Path(__file__).resolve().parent
EXPORT = HERE.parent / "exports" / "H0.7"
OUT = EXPORT / "print_stl" / "test_coupons"


def stl(part, folder, name, flip=False):
    if flip:
        part = part.rotate((0, 0, 0), (1, 0, 0), 180)
    bb = part.val().BoundingBox()
    part = part.translate((-bb.center.x, -bb.center.y, -bb.zmin))
    folder.mkdir(parents=True, exist_ok=True)
    cq.exporters.export(part, str(folder / f"{name}.stl"), tolerance=0.05, angularTolerance=0.1)
    bb = part.val().BoundingBox()
    return [round(bb.xlen, 1), round(bb.ylen, 1), round(bb.zlen, 1)]


def main():
    tpu, petg = OUT / "TPU", OUT / "PETG"
    sizes = {}
    sizes["lattice_cube_40x40x20"] = stl(cq.Workplane("XY").box(40, 40, 20), tpu, "lattice_cube_40x40x20")
    for t in (2, 3, 4):
        sizes[f"skin_plate_40x40x{t}"] = stl(cq.Workplane("XY").box(40, 40, t), tpu, f"skin_plate_40x40x{t}")

    # Sector round the 180 deg lock (x = -33, y = 0): post, bore, plug seat and the equator lap.
    load = lambda n: cq.importers.importStep(str(EXPORT / f"{n}.step"))
    top_box = span_box(-51, -19, -14, 14, 0, 51)
    bot_box = span_box(-51, -19, -14, 14, -18, 0.01)
    # Shift both halves by the same amount so they still mate after printing.
    for half, box, flip in (("top", top_box, True), ("bottom", bot_box, False)):
        shell = load(f"shell_{half}").intersect(box)
        skin = load(f"skin_{half}").intersect(box)
        # Keep the skin modifier aligned with its sector: export both with the sector's own offset.
        if flip:
            shell, skin = (s.rotate((0, 0, 0), (1, 0, 0), 180) for s in (shell, skin))
        bb = shell.val().BoundingBox()
        move = (-bb.center.x, -bb.center.y, -bb.zmin)
        for part, name in ((shell, f"lock_sector_{half}"), (skin, f"lock_sector_skin_{half}")):
            part = part.translate(move)
            cq.exporters.export(part, str(tpu / f"{name}.stl"), tolerance=0.05, angularTolerance=0.1)
        b = shell.translate(move).val().BoundingBox()
        sizes[f"lock_sector_{half}"] = [round(b.xlen, 1), round(b.ylen, 1), round(b.zlen, 1)]

    # TPU fit block: brass trim bore 8.6 (brass 8 + foam tape) and plug bore 5.6.
    blk = cq.Workplane("XY").box(30, 16, 12).translate((0, 0, 6))
    blk = blk.cut(cq.Workplane("XY").circle(4.3).extrude(13).translate((-7, 0, -0.5)))
    blk = blk.cut(cq.Workplane("XY").circle(2.8).extrude(13).translate((8, 0, -0.5)))
    sizes["fit_block_tpu"] = stl(blk, tpu, "fit_block_tpu")

    # PETG fit block: two magnet pockets (6.0 + 0.2 radial, 2 + 0.2 deep) and two M2 pilots.
    pb = cq.Workplane("XY").box(40, 14, 12).translate((0, 0, 6))
    for x in (-14, -5):
        pb = pb.cut(cq.Workplane("XY").circle(3.2).extrude(2.2).translate((x, 0, 12 - 2.2 + 0.01)))
    for x in (6, 14):
        pb = pb.cut(cq.Workplane("XY").circle(0.8).extrude(11.01).translate((x, 0, 12 - 11)))
    sizes["fit_block_petg"] = stl(pb, petg, "fit_block_petg")

    for k, v in sizes.items():
        print(k, v)


if __name__ == "__main__":
    main()
