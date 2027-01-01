"""Write printable mat PDFs (+ preview PNGs) to server/mats/out/.

    python -m app.mats_cli            # all mats
    python -m app.mats_cli goal       # one mat
"""
import sys

from .config import MATS_OUT_DIR
from . import mats


def main(argv: list[str]) -> int:
    ids = argv or mats.list_mats()
    MATS_OUT_DIR.mkdir(parents=True, exist_ok=True)
    for mid in ids:
        mat = mats.get_mat(mid)
        pdf = MATS_OUT_DIR / f"{mid}.pdf"
        pdf.write_bytes(mats.build_pdf(mat))
        import cv2
        cv2.imwrite(str(MATS_OUT_DIR / f"{mid}_preview.png"), mats.render_topdown(mat, 1.0))
        print(f"{pdf}  ({len(mats.tile_layout(mat))} A4 pages)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
