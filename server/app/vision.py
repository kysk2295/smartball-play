"""Find the LED-lit ball on a printed mat and return its position in mat millimetres.

Pipeline (spec §3-2):
1. decode JPEG (EXIF orientation applied by OpenCV), downscale to <= MAX_SIDE px
2. detect ArUco DICT_4X4_50 ids 0..3; >= 3 markers -> homography image -> mat mm (all corners)
3. find the ball blob by hue: saturated magenta (A) / cyan (B) halo; the over-exposed core is
   near-white, so the halo is closed + hole-filled + convex-hulled before taking the centre
4. map the blob centre to mat mm, then correct camera-tilt parallax (the blob centre is the ball
   centre, 50 mm above the floor; we estimate the camera position from the homography)
5. zone lookup from server/mats/<id>.json
"""
from __future__ import annotations

import math
import threading
import time
from dataclasses import dataclass, field

import cv2
import numpy as np

from . import mats
from .config import BALL_DIAMETER_MM

MAX_SIDE = 2000
MIN_MARKERS = 3

# OpenCV hue is 0..179. LEDs photographed by phones drift (magenta -> pink/purple, cyan -> blue-ish).
BALL_HUE = {"A": (128, 174), "B": (78, 104)}
MIN_SAT = 110
MIN_VAL = 100

HINTS = {
    "MARKERS_MISSING": "매트 네 귀퉁이의 까만 네모가 다 보이게 찍어 줘!",
    "BALL_NOT_FOUND": "공이 안 보여. 공 불빛이 켜졌는지 보고 다시 찍어 줘!",
    "BLURRY": "사진이 흔들렸어. 폰을 꼭 잡고 다시 찍어 줘!",
    "TWO_BALLS": "같은 색 공이 두 개 보여. 공 하나만 두고 다시 찍어 줘!",
}


@dataclass
class JudgeResult:
    ok: bool
    mat: str
    markers_found: list[int] = field(default_factory=list)
    x_mm: float | None = None
    y_mm: float | None = None
    confidence: float | None = None
    zone: str | None = None
    retake: str | None = None
    debug: dict = field(default_factory=dict)

    def to_api(self) -> dict:
        out = {
            "ok": self.ok,
            "mat": self.mat,
            "ball": None,
            "zone": self.zone,
            "markers_found": self.markers_found,
            "retake": self.retake,
            "hint": HINTS.get(self.retake) if self.retake else None,
        }
        if self.ok:
            out["ball"] = {"x_mm": round(self.x_mm, 1), "y_mm": round(self.y_mm, 1),
                           "confidence": round(self.confidence, 2)}
        return out


# ---------------------------------------------------------------- image helpers
def decode_image(data: bytes) -> np.ndarray | None:
    arr = np.frombuffer(data, np.uint8)
    img = cv2.imdecode(arr, cv2.IMREAD_COLOR)  # applies EXIF orientation
    if img is None:
        return None
    h, w = img.shape[:2]
    s = MAX_SIDE / max(h, w)
    if s < 1:
        img = cv2.resize(img, (int(round(w * s)), int(round(h * s))), interpolation=cv2.INTER_AREA)
    return img


def sharpness(gray: np.ndarray) -> float:
    """Variance of the Laplacian on a 1000 px wide copy (higher = sharper)."""
    h, w = gray.shape[:2]
    s = 1000.0 / w
    g = cv2.resize(gray, (1000, max(1, int(h * s))), interpolation=cv2.INTER_AREA)
    return float(cv2.Laplacian(g, cv2.CV_64F).var())


BLUR_THRESHOLD = 25.0


# ---------------------------------------------------------------- markers
_DICT = cv2.aruco.getPredefinedDictionary(mats.ARUCO_DICT_ID)


_tls = threading.local()  # one detector per worker thread (built once, reused per frame)


def _detector() -> cv2.aruco.ArucoDetector:
    det = getattr(_tls, "detector", None)
    if det is None:
        det = _tls.detector = _new_detector()
    return det


def _new_detector() -> cv2.aruco.ArucoDetector:
    p = cv2.aruco.DetectorParameters()
    p.cornerRefinementMethod = cv2.aruco.CORNER_REFINE_SUBPIX
    p.adaptiveThreshWinSizeMax = 53
    p.adaptiveThreshWinSizeStep = 8
    return cv2.aruco.ArucoDetector(_DICT, p)


def detect_markers(gray: np.ndarray, wanted: set[int]) -> dict[int, np.ndarray]:
    """id -> 4x2 image corners. Tries the plain image, then a contrast-equalised copy."""
    det = _detector()
    found: dict[int, np.ndarray] = {}
    for g in (gray, None):
        if g is None:  # second try: contrast-equalised copy (only built when needed)
            g = cv2.createCLAHE(clipLimit=3.0, tileGridSize=(8, 8)).apply(gray)
        corners, ids, _ = det.detectMarkers(g)
        if ids is None:
            continue
        for c, i in zip(corners, ids.flatten()):
            i = int(i)
            if i not in wanted:
                continue
            c = c.reshape(4, 2).astype(np.float64)
            area = abs(cv2.contourArea(c.astype(np.float32)))
            if i not in found or area > abs(cv2.contourArea(found[i].astype(np.float32))):
                found[i] = c
        if len(found) == len(wanted):
            break
    return found


def homography_from_markers(found: dict[int, np.ndarray], mat: dict) -> tuple[np.ndarray, float]:
    """Image px -> mat mm homography and RMS reprojection error in mm."""
    ref = mats.marker_corners_mm(mat)
    src = np.vstack([found[i] for i in sorted(found)])
    dst = np.vstack([ref[i] for i in sorted(found)])
    H, _ = cv2.findHomography(src, dst, 0)
    if H is None:
        raise ValueError("homography failed")
    proj = cv2.perspectiveTransform(src.reshape(-1, 1, 2), H).reshape(-1, 2)
    rms = float(np.sqrt(np.mean(np.sum((proj - dst) ** 2, axis=1))))
    if rms > 6.0:  # a bad corner: try robust fit
        H2, _ = cv2.findHomography(src, dst, cv2.RANSAC, 4.0)
        if H2 is not None:
            p2 = cv2.perspectiveTransform(src.reshape(-1, 1, 2), H2).reshape(-1, 2)
            rms2 = float(np.sqrt(np.median(np.sum((p2 - dst) ** 2, axis=1))))
            if rms2 < rms:
                H, rms = H2, rms2
    return H, rms


def _map(H: np.ndarray, pts) -> np.ndarray:
    return cv2.perspectiveTransform(np.asarray(pts, np.float64).reshape(-1, 1, 2), H).reshape(-1, 2)


def px_per_mm_at(H_m2i: np.ndarray, x: float, y: float) -> float:
    p = _map(H_m2i, [(x, y), (x + 1, y), (x, y + 1)])
    j = np.column_stack([p[1] - p[0], p[2] - p[0]])
    return math.sqrt(abs(np.linalg.det(j)))


# ---------------------------------------------------------------- camera pose / parallax
def camera_center_mm(H_m2i: np.ndarray, img_w: int, img_h: int) -> tuple[float, float, float] | None:
    """Camera centre (x, y in mat mm, height above floor in mm) from a plane homography.

    Principal point = image centre; focal length is estimated from the homography's
    orthogonality constraints and falls back to a phone-like 0.8 * max(w, h).
    """
    cx, cy = img_w / 2.0, img_h / 2.0
    T = np.array([[1, 0, -cx], [0, 1, -cy], [0, 0, 1]], np.float64)
    Hc = T @ H_m2i
    h1, h2 = Hc[:, 0], Hc[:, 1]
    cands = []
    den = h1[2] * h2[2]
    if abs(den) > 1e-12:
        f2 = -(h1[0] * h2[0] + h1[1] * h2[1]) / den
        if f2 > 0:
            cands.append(f2)
    den = h2[2] ** 2 - h1[2] ** 2
    if abs(den) > 1e-12:
        f2 = (h1[0] ** 2 + h1[1] ** 2 - h2[0] ** 2 - h2[1] ** 2) / den
        if f2 > 0:
            cands.append(f2)
    side = max(img_w, img_h)
    fs = [math.sqrt(v) for v in cands if 0.45 * side <= math.sqrt(v) <= 2.5 * side]
    f = float(np.median(fs)) if fs else 0.8 * side
    Kinv = np.diag([1 / f, 1 / f, 1.0])
    B = Kinv @ Hc
    lam = 2.0 / (np.linalg.norm(B[:, 0]) + np.linalg.norm(B[:, 1]))
    if B[2, 2] * lam < 0:  # plane must be in front of the camera
        lam = -lam
    r1, r2, t = B[:, 0] * lam, B[:, 1] * lam, B[:, 2] * lam
    r3 = np.cross(r1, r2)
    R = np.column_stack([r1, r2, r3])
    U, _, Vt = np.linalg.svd(R)
    R = U @ Vt
    C = -R.T @ t
    height = abs(C[2])
    if not np.isfinite(C).all() or height < 150:
        return None
    return float(C[0]), float(C[1]), float(height)


def correct_parallax(p: tuple[float, float], cam, ball_r_mm: float) -> tuple[float, float]:
    """The blob centre is the ball centre (ball_r above the floor). Its ray hits the floor at p,
    behind the ball as seen from the camera; the floor contact point is pulled back toward the camera."""
    if cam is None:
        return p
    cx, cy, hc = cam
    k = ball_r_mm / hc
    return p[0] + (cx - p[0]) * k, p[1] + (cy - p[1]) * k


# ---------------------------------------------------------------- ball blob
@dataclass
class Blob:
    hull: np.ndarray
    cx: float
    cy: float
    area: float
    pixels: int
    circularity: float


def find_ball_blobs(img: np.ndarray, H_m2i: np.ndarray, mat: dict, ball: str) -> tuple[list[Blob], float]:
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    lo, hi = BALL_HUE[ball]
    mask = cv2.inRange(hsv, (lo, MIN_SAT, MIN_VAL), (hi, 255, 255))

    # only look on (and a little around) the mat
    w, h = mat["size_mm"]
    mg = BALL_DIAMETER_MM
    quad = _map(H_m2i, [(-mg, -mg), (w + mg, -mg), (w + mg, h + mg), (-mg, h + mg)])
    region = np.zeros(mask.shape, np.uint8)
    cv2.fillPoly(region, [np.round(quad).astype(np.int32)], 255)
    mask &= region

    ppmm = px_per_mm_at(H_m2i, w / 2, h / 2)
    r_px = max(3.0, ppmm * BALL_DIAMETER_MM / 2)
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    k = int(max(3, r_px * 0.35)) | 1
    closed = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k, k)))

    contours, _ = cv2.findContours(closed, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    raw = []
    for c in contours:
        if cv2.contourArea(c) < 0.02 * math.pi * r_px ** 2:
            continue
        raw.append(c.reshape(-1, 2))
    # merge glow fragments that belong to one ball (centres closer than one diameter)
    groups: list[list[np.ndarray]] = []
    for pts in raw:
        c = pts.mean(axis=0)
        for g in groups:
            gc = np.vstack(g).mean(axis=0)
            if np.linalg.norm(c - gc) < 2 * r_px:
                g.append(pts)
                break
        else:
            groups.append([pts])
    blobs = []
    for g in groups:
        pts = np.vstack(g).astype(np.int32)
        hull = cv2.convexHull(pts)
        area = float(cv2.contourArea(hull))
        if area <= 0:
            continue
        m = cv2.moments(hull)
        cx, cy = m["m10"] / m["m00"], m["m01"] / m["m00"]
        local = px_per_mm_at(H_m2i, *_map(np.linalg.inv(H_m2i), [(cx, cy)])[0])
        exp_area = math.pi * (local * BALL_DIAMETER_MM / 2) ** 2
        if area < 0.12 * exp_area:
            continue  # small reflection / noise
        hm = np.zeros(mask.shape, np.uint8)
        cv2.fillPoly(hm, [hull.reshape(-1, 2)], 255)
        pixels = int(cv2.countNonZero(mask & hm))
        per = cv2.arcLength(hull, True)
        circ = float(4 * math.pi * area / (per * per)) if per > 0 else 0.0
        blobs.append(Blob(hull, cx, cy, area / exp_area, pixels, circ))
    blobs.sort(key=lambda b: b.pixels, reverse=True)
    return blobs, r_px


def blob_confidence(best: Blob, second: Blob | None, n_markers: int, rms_mm: float) -> float:
    """0..1 from shape, size plausibility, uniqueness, marker count and homography fit."""
    circ_s = min(1.0, best.circularity / 0.85)
    a = best.area
    size_s = 1.0 if 0.5 <= a <= 4.0 else max(0.0, 1 - abs(math.log(a / (0.5 if a < 0.5 else 4.0))) / 1.5)
    uniq_s = 1.0 if second is None else max(0.0, 1 - second.pixels / best.pixels)
    fit_s = 1.0 if rms_mm < 2 else max(0.3, 1 - (rms_mm - 2) / 10)
    conf = (0.4 * circ_s + 0.3 * size_s + 0.3 * uniq_s) * (1.0 if n_markers == 4 else 0.85) * fit_s
    return float(max(0.0, min(1.0, conf)))


# ---------------------------------------------------------------- main entry
def judge(image_bytes: bytes, mat_id: str, ball: str = "A") -> JudgeResult:
    mat = mats.get_mat(mat_id)
    img = decode_image(image_bytes)
    if img is None:
        return JudgeResult(ok=False, mat=mat_id, retake="BLURRY", debug={"error": "decode failed"})
    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    wanted = {m["id"] for m in mat["markers"]["items"]}
    found = detect_markers(gray, wanted)
    ids = sorted(found)
    sharp = sharpness(gray)
    if len(found) < MIN_MARKERS:
        code = "BLURRY" if sharp < BLUR_THRESHOLD else "MARKERS_MISSING"
        return JudgeResult(ok=False, mat=mat_id, markers_found=ids, retake=code, debug={"sharpness": round(float(sharp), 1)})

    H_i2m, rms = homography_from_markers(found, mat)
    H_m2i = np.linalg.inv(H_i2m)
    blobs, r_px = find_ball_blobs(img, H_m2i, mat, ball)
    dbg = {"sharpness": round(float(sharp), 1), "reproj_rms_mm": round(rms, 2), "blobs": len(blobs)}
    if not blobs:
        code = "BLURRY" if sharp < BLUR_THRESHOLD else "BALL_NOT_FOUND"
        return JudgeResult(ok=False, mat=mat_id, markers_found=ids, retake=code, debug=dbg)
    best = blobs[0]
    second = blobs[1] if len(blobs) > 1 else None
    if second is not None and second.pixels >= 0.3 * best.pixels and second.area >= 0.3:
        return JudgeResult(ok=False, mat=mat_id, markers_found=ids, retake="TWO_BALLS", debug=dbg)

    floor_hit = tuple(_map(H_i2m, [(best.cx, best.cy)])[0])
    cam = camera_center_mm(H_m2i, img.shape[1], img.shape[0])
    x, y = correct_parallax(floor_hit, cam, BALL_DIAMETER_MM / 2)

    conf = blob_confidence(best, second, len(ids), rms)
    a = best.area
    dbg.update({"floor_hit_mm": [round(float(floor_hit[0]), 1), round(float(floor_hit[1]), 1)],
                "camera_mm": [int(round(v)) for v in cam] if cam else None,
                "blob_area_ratio": round(float(a), 2), "circularity": round(float(best.circularity), 2)})
    return JudgeResult(ok=True, mat=mat_id, markers_found=ids, x_mm=float(x), y_mm=float(y),
                       confidence=conf, zone=mats.zone_at(mat, x, y), debug=dbg)


# ---------------------------------------------------------------- live tracking (spec §3-3b)
TRACK_MAX_SIDE = 640


@dataclass
class TrackResult:
    ok: bool
    markers_found: list[int] = field(default_factory=list)
    H: list[list[float]] | None = None  # mat mm -> px of the image as sent (row-major 3x3)
    ball: dict | None = None
    ms: int = 0
    error: str | None = None

    def to_api(self) -> dict:
        out = {"ok": self.ok, "markers_found": self.markers_found, "H": self.H, "ball": self.ball, "ms": self.ms}
        if not self.ok:
            out["error"] = self.error
            out["hint"] = TRACK_HINTS.get(self.error)
        return out


TRACK_HINTS = {
    "MARKERS_MISSING": HINTS["MARKERS_MISSING"],
    "BAD_IMAGE": "사진을 읽지 못했어. 다시 보내 줘!",
}


def track(image_bytes: bytes, mat_id: str, ball: str = "A") -> TrackResult:
    """Fast path for AR overlay frames: markers -> homography, plus the ball if it is visible.

    Frames larger than TRACK_MAX_SIDE are processed at that size; H is still returned for the
    image as sent. No blur check, no two-ball retake: the best blob (if any) is reported.
    """
    t0 = time.perf_counter()

    def done(r: TrackResult) -> TrackResult:
        r.ms = int(round((time.perf_counter() - t0) * 1000))
        return r

    mat = mats.get_mat(mat_id)
    img = cv2.imdecode(np.frombuffer(image_bytes, np.uint8), cv2.IMREAD_COLOR)
    if img is None:
        return done(TrackResult(ok=False, error="BAD_IMAGE"))
    h0, w0 = img.shape[:2]
    s = min(1.0, TRACK_MAX_SIDE / max(h0, w0))
    if s < 1:
        img = cv2.resize(img, (int(round(w0 * s)), int(round(h0 * s))), interpolation=cv2.INTER_AREA)
    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    wanted = {m["id"] for m in mat["markers"]["items"]}
    found = detect_markers(gray, wanted)
    ids = sorted(found)
    if len(found) < MIN_MARKERS:
        return done(TrackResult(ok=False, markers_found=ids, error="MARKERS_MISSING"))

    H_i2m, rms = homography_from_markers(found, mat)
    H_m2i = np.linalg.inv(H_i2m)
    # back to the coordinates of the image as sent, normalised so H[2][2] == 1
    H_sent = np.diag([1 / s, 1 / s, 1.0]) @ H_m2i
    H_sent /= H_sent[2, 2]

    ball_out = None
    blobs, _ = find_ball_blobs(img, H_m2i, mat, ball)
    if blobs:
        best = blobs[0]
        floor_hit = tuple(_map(H_i2m, [(best.cx, best.cy)])[0])
        cam = camera_center_mm(H_m2i, img.shape[1], img.shape[0])
        x, y = correct_parallax(floor_hit, cam, BALL_DIAMETER_MM / 2)
        conf = blob_confidence(best, blobs[1] if len(blobs) > 1 else None, len(ids), rms)
        ball_out = {"x_mm": round(float(x), 1), "y_mm": round(float(y), 1),
                    "u": round(best.cx / s, 1), "v": round(best.cy / s, 1),
                    "confidence": round(conf, 2)}
    return done(TrackResult(ok=True, markers_found=ids, H=[[float(v) for v in row] for row in H_sent],
                            ball=ball_out))
