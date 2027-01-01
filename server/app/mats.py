"""Mat definitions (server/mats/*.json): zone lookup, top-down raster rendering, tiled A4 PDF."""
from __future__ import annotations

import io
import json
import math
from functools import lru_cache
from pathlib import Path

import cv2
import numpy as np

from .config import MATS_DIR

ARUCO_DICT_ID = cv2.aruco.DICT_4X4_50
MM = 72.0 / 25.4  # PDF points per mm


# ---------------------------------------------------------------- loading
@lru_cache(maxsize=None)
def _load(mat_id: str) -> dict:
    path = MATS_DIR / f"{mat_id}.json"
    with path.open(encoding="utf-8") as f:
        return json.load(f)


def list_mats() -> list[str]:
    return sorted(p.stem for p in MATS_DIR.glob("*.json"))


def get_mat(mat_id: str) -> dict:
    if mat_id not in list_mats():
        raise KeyError(mat_id)
    return _load(mat_id)


def marker_corners_mm(mat: dict) -> dict[int, np.ndarray]:
    """id -> 4x2 corners in mat mm, in ArUco order (TL, TR, BR, BL of the printed marker)."""
    half = mat["markers"]["size_mm"] / 2.0
    out = {}
    for m in mat["markers"]["items"]:
        cx, cy = m["center_mm"]
        out[m["id"]] = np.array(
            [[cx - half, cy - half], [cx + half, cy - half], [cx + half, cy + half], [cx - half, cy + half]],
            dtype=np.float64,
        )
    return out


# ---------------------------------------------------------------- zones
def _in_zone(z: dict, x: float, y: float) -> bool:
    if z["shape"] == "circle":
        cx, cy = z["center_mm"]
        return (x - cx) ** 2 + (y - cy) ** 2 <= z["radius_mm"] ** 2
    if z["shape"] == "rect":
        rx, ry, rw, rh = z["rect_mm"]
        return rx <= x <= rx + rw and ry <= y <= ry + rh
    raise ValueError(f"unknown shape {z['shape']}")


def zone_at(mat: dict, x: float, y: float) -> str:
    """First matching zone in list order; default_zone inside the paper; 'off_mat' outside it."""
    w, h = mat["size_mm"]
    if not (0 <= x <= w and 0 <= y <= h):
        return "off_mat"
    for z in mat["zones"]:
        if _in_zone(z, x, y):
            return z["id"]
    return mat["default_zone"]


def zone_ids(mat: dict) -> list[str]:
    return [z["id"] for z in mat["zones"]] + [mat["default_zone"], "off_mat"]


# ---------------------------------------------------------------- helpers
def _hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def _bgr(h: str) -> tuple[int, int, int]:
    r, g, b = _hex_rgb(h)
    return b, g, r


def marker_bits(marker_id: int) -> np.ndarray:
    """6x6 array (1 = black) incl. the 1-cell black border."""
    d = cv2.aruco.getPredefinedDictionary(ARUCO_DICT_ID)
    img = cv2.aruco.generateImageMarker(d, marker_id, 6)
    return (img < 128).astype(np.uint8)


# ---------------------------------------------------------------- raster (tests, previews)
def render_topdown(mat: dict, px_per_mm: float = 2.0) -> np.ndarray:
    """BGR image of the printed mat seen from straight above (pixel (u,v) = mm * px_per_mm)."""
    w, h = mat["size_mm"]
    s = px_per_mm
    img = np.full((int(round(h * s)), int(round(w * s)), 3), 255, np.uint8)
    sh = 4  # sub-pixel shift bits for smooth shapes
    f = 1 << sh

    def p(pt):
        return int(round(pt[0] * s * f)), int(round(pt[1] * s * f))

    for z in reversed(mat["zones"]):
        if z["shape"] == "circle":
            c, r = p(z["center_mm"]), int(round(z["radius_mm"] * s * f))
            cv2.circle(img, c, r, _bgr(z["fill"]), -1, cv2.LINE_AA, sh)
            cv2.circle(img, c, r, _bgr(z["stroke"]), max(1, int(1.5 * s)), cv2.LINE_AA, sh)
        else:
            x, y, rw, rh = z["rect_mm"]
            cv2.rectangle(img, p((x, y)), p((x + rw, y + rh)), _bgr(z["fill"]), -1, cv2.LINE_AA, sh)
            cv2.rectangle(img, p((x, y)), p((x + rw, y + rh)), _bgr(z["stroke"]), max(1, int(1.5 * s)), cv2.LINE_AA, sh)
    for z in mat["zones"]:
        if z.get("label"):
            cx, cy = _zone_center(z)
            _put_text(img, z["label"], (cx * s, cy * s), 30 * s, (190, 190, 190))
    for d in mat.get("draw", []):
        if d["type"] == "line":
            cv2.line(img, p(d["from_mm"]), p(d["to_mm"]), _bgr(d["stroke"]), max(1, int(d["width_mm"] * s)), cv2.LINE_AA, sh)
        elif d["type"] == "text":
            _put_text(img, d["text"], (d["at_mm"][0] * s, d["at_mm"][1] * s), d["size_mm"] * s, _bgr(d["color"]))
    cv2.rectangle(img, (0, 0), (img.shape[1] - 1, img.shape[0] - 1), (170, 170, 170), max(1, int(s)))
    size = mat["markers"]["size_mm"]
    for m in mat["markers"]["items"]:
        bits = marker_bits(m["id"])
        cell = size / 6.0
        x0, y0 = m["center_mm"][0] - size / 2, m["center_mm"][1] - size / 2
        for r in range(6):
            for c in range(6):
                if bits[r, c]:
                    a = (x0 + c * cell, y0 + r * cell)
                    b = (x0 + (c + 1) * cell, y0 + (r + 1) * cell)
                    cv2.rectangle(img, p(a), p(b), (0, 0, 0), -1, cv2.LINE_8, sh)
    return img


def _zone_center(z: dict) -> tuple[float, float]:
    if z["shape"] == "circle":
        return tuple(z["center_mm"])
    x, y, w, h = z["rect_mm"]
    return x + w / 2, y + h / 2


def _put_text(img, text, center_px, height_px, color):
    font = cv2.FONT_HERSHEY_SIMPLEX
    scale = height_px / 22.0
    thick = max(1, int(scale * 2))
    (tw, th), _ = cv2.getTextSize(text, font, scale, thick)
    org = (int(center_px[0] - tw / 2), int(center_px[1] + th / 2))
    cv2.putText(img, text, org, font, scale, color, thick, cv2.LINE_AA)


# ---------------------------------------------------------------- PDF (A4 tiles, 1:1)
PAGE_W_MM, PAGE_H_MM = 297.0, 210.0  # A4 landscape
MARGIN_MM = 10.0


def tile_layout(mat: dict) -> list[dict]:
    """Split the mat into A4-landscape windows (printable area 277x190 mm) with overlaps."""
    mw, mh = mat["size_mm"]
    win_w, win_h = PAGE_W_MM - 2 * MARGIN_MM, PAGE_H_MM - 2 * MARGIN_MM
    min_overlap = 10.0
    cols = max(1, math.ceil((mw - min_overlap) / (win_w - min_overlap)))
    rows = max(1, math.ceil((mh - min_overlap) / (win_h - min_overlap)))
    xs = [0.0] if cols == 1 else [i * (mw - win_w) / (cols - 1) for i in range(cols)]
    ys = [0.0] if rows == 1 else [j * (mh - win_h) / (rows - 1) for j in range(rows)]
    # boundaries where neighbouring pages are cut: middle of each overlap
    xcut = [0.0] + [(xs[i] + win_w + xs[i + 1]) / 2 for i in range(cols - 1)] + [float(mw)]
    ycut = [0.0] + [(ys[j] + win_h + ys[j + 1]) / 2 for j in range(rows - 1)] + [float(mh)]
    tiles = []
    for j, y0 in enumerate(ys):
        for i, x0 in enumerate(xs):
            tiles.append({"row": j, "col": i, "x0": x0, "y0": y0, "w": min(win_w, mw), "h": min(win_h, mh),
                          "cut": (xcut[i], ycut[j], xcut[i + 1], ycut[j + 1]), "rows": rows, "cols": cols})
    return tiles


def build_pdf(mat: dict) -> bytes:
    from reportlab.lib.colors import HexColor, Color
    from reportlab.pdfgen import canvas

    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=(PAGE_W_MM * MM, PAGE_H_MM * MM))
    c.setTitle(f"SmartBall mat {mat['id']} (800x600 mm, print at 100%)")
    tiles = tile_layout(mat)
    n = len(tiles)
    grey = Color(0.55, 0.55, 0.55)
    for k, t in enumerate(tiles, start=1):
        x0, y0 = t["x0"], t["y0"]

        def P(x, y):  # mat mm -> page points
            return (MARGIN_MM + (x - x0)) * MM, (PAGE_H_MM - MARGIN_MM - (y - y0)) * MM

        c.saveState()
        path = c.beginPath()
        bx, by = P(x0, y0 + t["h"])
        path.rect(bx, by, t["w"] * MM, t["h"] * MM)
        c.clipPath(path, stroke=0, fill=0)
        _pdf_mat(c, mat, P, HexColor)
        # registration crosses every 100 mm (same mat point on both overlapping pages)
        c.setStrokeColor(grey)
        c.setLineWidth(0.4)
        boxes = list(marker_corners_mm(mat).values())
        for gx in range(100, int(mat["size_mm"][0]), 100):
            for gy in range(100, int(mat["size_mm"][1]), 100):
                if any(b[0, 0] - 10 <= gx <= b[2, 0] + 10 and b[0, 1] - 10 <= gy <= b[2, 1] + 10 for b in boxes):
                    continue  # keep the markers' quiet zone clean
                px, py = P(gx, gy)
                c.line(px - 4 * MM, py, px + 4 * MM, py)
                c.line(px, py - 4 * MM, px, py + 4 * MM)
        # dashed cut lines where this page meets its neighbours
        cx0, cy0, cx1, cy1 = t["cut"]
        c.setDash(3 * MM, 2 * MM)
        c.setStrokeColor(Color(0.35, 0.35, 0.35))
        c.setLineWidth(0.6)
        if t["col"] > 0:
            c.line(*P(cx0, y0), *P(cx0, y0 + t["h"]))
        if t["row"] > 0:
            c.line(*P(x0, cy0), *P(x0 + t["w"], cy0))
        if t["col"] < t["cols"] - 1:
            c.line(*P(cx1, y0), *P(cx1, y0 + t["h"]))
        if t["row"] < t["rows"] - 1:
            c.line(*P(x0, cy1), *P(x0 + t["w"], cy1))
        c.setDash()
        c.restoreState()

        # labels in the margin
        c.setFillColor(Color(0.3, 0.3, 0.3))
        c.setFont("Helvetica-Bold", 9)
        label = f"{mat['id']}   page {k}/{n}   row {t['row'] + 1}/{t['rows']}  col {t['col'] + 1}/{t['cols']}"
        c.drawString(MARGIN_MM * MM, (PAGE_H_MM - MARGIN_MM + 3.5) * MM, label)
        c.setFont("Helvetica", 7)
        rng = f"mat x {x0:.0f}-{x0 + t['w']:.0f} mm, y {y0:.0f}-{y0 + t['h']:.0f} mm"
        c.drawRightString((PAGE_W_MM - MARGIN_MM) * MM, (PAGE_H_MM - MARGIN_MM + 3.5) * MM, rng)
        c.drawString(MARGIN_MM * MM, 5.5 * MM,
                     "Print A4 landscape at 100% / Actual size (no 'fit to page'). Trim along the dashed line, "
                     "overlap the next page so the + marks line up, tape from behind.")
        # 50 mm scale bar to check 1:1 printing
        sx, sy = (PAGE_W_MM - MARGIN_MM - 50) * MM, 4.0 * MM
        c.setLineWidth(1)
        c.line(sx, sy, sx + 50 * MM, sy)
        for d in (0, 10, 20, 30, 40, 50):
            c.line(sx + d * MM, sy, sx + d * MM, sy + (2.5 if d in (0, 50) else 1.2) * MM)
        c.drawRightString(sx - 1.5 * MM, sy, "50 mm check:")
        c.showPage()
    c.save()
    return buf.getvalue()


def _pdf_mat(c, mat, P, HexColor):
    w, h = mat["size_mm"]
    for z in reversed(mat["zones"]):
        c.setFillColor(HexColor(z["fill"]))
        c.setStrokeColor(HexColor(z["stroke"]))
        c.setLineWidth(1.5 * MM / 2)
        if z["shape"] == "circle":
            cx, cy = P(*z["center_mm"])
            c.circle(cx, cy, z["radius_mm"] * MM, stroke=1, fill=1)
        else:
            x, y, rw, rh = z["rect_mm"]
            px, py = P(x, y + rh)
            c.rect(px, py, rw * MM, rh * MM, stroke=1, fill=1)
    for z in mat["zones"]:
        if z.get("label"):
            cx, cy = _zone_center(z)
            c.setFillColor(HexColor("#BEBEBE"))
            c.setFont("Helvetica-Bold", 30 * MM)
            px, py = P(cx, cy)
            c.drawCentredString(px, py - 10.5 * MM, z["label"])
    for d in mat.get("draw", []):
        if d["type"] == "line":
            c.setStrokeColor(HexColor(d["stroke"]))
            c.setLineWidth(d["width_mm"] * MM)
            if d.get("dash_mm"):
                c.setDash(*(v * MM for v in d["dash_mm"]))
            c.line(*P(*d["from_mm"]), *P(*d["to_mm"]))
            c.setDash()
        elif d["type"] == "text":
            c.setFillColor(HexColor(d["color"]))
            c.setFont("Helvetica-Bold", d["size_mm"] * MM)
            px, py = P(*d["at_mm"])
            c.drawCentredString(px, py - d["size_mm"] * 0.35 * MM, d["text"])
    # mat outline
    c.setStrokeColor(HexColor("#AAAAAA"))
    c.setLineWidth(0.8)
    px, py = P(0, h)
    c.rect(px, py, w * MM, h * MM, stroke=1, fill=0)
    # ArUco markers (black cells, exact 80 mm incl. border)
    c.setFillColor(HexColor("#000000"))
    size = mat["markers"]["size_mm"]
    cell = size / 6.0
    for m in mat["markers"]["items"]:
        bits = marker_bits(m["id"])
        x0, y0 = m["center_mm"][0] - size / 2, m["center_mm"][1] - size / 2
        for r in range(6):
            for col in range(6):
                if bits[r, col]:
                    px, py = P(x0 + col * cell, y0 + (r + 1) * cell)
                    # tiny bleed so adjacent cells merge without hairline gaps
                    c.rect(px - 0.05, py - 0.05, cell * MM + 0.1, cell * MM + 0.1, stroke=0, fill=1)
