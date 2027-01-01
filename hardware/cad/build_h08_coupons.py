#!/usr/bin/env python3
"""SmartBall H0.8 test coupons for the school Zortrax, printed before the hemispheres.

Shell material (print_stl/test_coupons/shell_white):
  wall_plate_40x40x2      2 mm wall: how much LED light comes through (hold an LED behind it)
  lock_sector_top/bottom  real H0.8 shell round the 180 deg screw: column, pilot, bore, lap joint
                          -> does the M2 bite in the pilot, does the lap close, does the plug fit
  fit_block_shell         brass trim bore (8.6), plug bore (5.6) and two M2 pilots (1.6) in the shell material
PETG (print_stl/test_coupons/PETG_black):
  fit_block_petg          magnet pockets (6.4 x 2.2) and M2 pilots (1.6 x 11), as in H0.7

Sectors are cut from the exported H0.8 STEP files, so they match the shells.
.venv-cad/bin/python hardware/cad/build_h08_coupons.py
"""
from pathlib import Path

import cadquery as cq

from build_h02_case import span_box
from build_h07_coupons import stl

HERE = Path(__file__).resolve().parent
EXPORT = HERE.parent / "exports" / "H0.8"
OUT = EXPORT / "print_stl" / "test_coupons"


def main():
    shell, petg = OUT / "shell_white", OUT / "PETG_black"
    sizes = {"wall_plate_40x40x2": stl(cq.Workplane("XY").box(40, 40, 2), shell, "wall_plate_40x40x2")}

    # Sector round the 180 deg lock (x = -33, y = 0): column, pilot, bore and the lap joint.
    load = lambda n: cq.importers.importStep(str(EXPORT / f"{n}.step"))
    boxes = {"top": span_box(-51, -19, -14, 14, 0, 51), "bottom": span_box(-51, -19, -14, 14, -18, 4)}
    for half, box in boxes.items():
        sizes[f"lock_sector_{half}"] = stl(load(f"shell_{half}").intersect(box), shell, f"lock_sector_{half}",
                                           flip=False)  # both sectors have a flat cut face at their lowest z

    blk = cq.Workplane("XY").box(40, 16, 12).translate((0, 0, 6))
    blk = blk.cut(cq.Workplane("XY").circle(4.3).extrude(13).translate((-12, 0, -0.5)))
    blk = blk.cut(cq.Workplane("XY").circle(2.8).extrude(13).translate((0, 0, -0.5)))
    for x in (9, 15):
        blk = blk.cut(cq.Workplane("XY").circle(0.8).extrude(11.01).translate((x, 0, 12 - 11)))
    sizes["fit_block_shell"] = stl(blk, shell, "fit_block_shell")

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
