"""Synthetic phone photos of a mat with a glowing ball, from a real 3D pinhole camera.

The mat lies in the z=0 plane (x right, y down, z into the floor). The ball is a 100 mm sphere,
so its centre is at z = -50 mm. Projecting the 3D centre (not the floor point) reproduces the
camera-tilt parallax the server has to correct.
"""
from __future__ import annotations

import math
from dataclasses import dataclass

import cv2
import numpy as np

from app import mats
from app.config import BALL_DIAMETER_MM

PX_PER_MM = 2.0
FLOOR_MARGIN_MM = 400  # floor visible around the mat
COLORS = {"A": (255, 0, 255), "B": (255, 255, 0)}  # BGR: magenta (255,0,255 RGB), cyan (0,255,255 RGB)


@dataclass
class Camera:
    K: np.ndarray
    R: np.ndarray
    t: np.ndarray
    w: int
    h: int

    def project(self, X) -> np.ndarray:
        X = np.asarray(X, np.float64).reshape(-1, 3)
        pc = (self.R @ X.T).T + self.t
        p = (self.K @ pc.T).T
        return p[:, :2] / p[:, 2:3], pc[:, 2]

    def H_m2i(self) -> np.ndarray:
        return self.K @ np.column_stack([self.R[:, 0], self.R[:, 1], self.t])


def look_at_camera(target, tilt_deg, azimuth_deg, dist_mm, roll_deg, w=1600, h=1200, f=None) -> Camera:
    f = f or 0.8 * max(w, h)
    K = np.array([[f, 0, w / 2], [0, f, h / 2], [0, 0, 1]], np.float64)
    th, ph = math.radians(tilt_deg), math.radians(azimuth_deg)
    target = np.array([target[0], target[1], 0.0])
    C = target + dist_mm * np.array([math.sin(th) * math.cos(ph), math.sin(th) * math.sin(ph), -math.cos(th)])
    fwd = target - C
    fwd /= np.linalg.norm(fwd)
    up_hint = np.array([0.0, -1.0, 0.0]) if abs(fwd[1]) < 0.95 else np.array([1.0, 0.0, 0.0])
    # camera y axis points "down" in the image; choose it close to mat +y
    right = np.cross(fwd, -up_hint)
    right /= np.linalg.norm(right)
    down = np.cross(fwd, right)
    R = np.vstack([right, down, fwd])
    rr = math.radians(roll_deg)
    Rz = np.array([[math.cos(rr), -math.sin(rr), 0], [math.sin(rr), math.cos(rr), 0], [0, 0, 1]])
    R = Rz @ R
    t = -R @ C
    return Camera(K, R, t, w, h)


def world_image(mat: dict, floor_bgr=(118, 140, 165)) -> tuple[np.ndarray, np.ndarray]:
    """Top-down mat on a floor; returns image and the matrix canvas px -> mat mm."""
    top = mats.render_topdown(mat, PX_PER_MM)
    m = int(FLOOR_MARGIN_MM * PX_PER_MM)
    canvas = np.empty((top.shape[0] + 2 * m, top.shape[1] + 2 * m, 3), np.uint8)
    canvas[:] = floor_bgr
    canvas[m:m + top.shape[0], m:m + top.shape[1]] = top
    A = np.array([[1 / PX_PER_MM, 0, -FLOOR_MARGIN_MM], [0, 1 / PX_PER_MM, -FLOOR_MARGIN_MM], [0, 0, 1]])
    return canvas, A


def draw_glow_ball(img: np.ndarray, cam: Camera, x_mm, y_mm, color_bgr, overexposed=True, rng=None):
    """Additive-ish LED glow: saturated disc + halo spilling onto the paper + near-white core."""
    r_mm = BALL_DIAMETER_MM / 2
    p, z = cam.project([(x_mm, y_mm, -r_mm)])
    u, v = p[0]
    r = cam.K[0, 0] * r_mm / z[0]
    h, w = img.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt((xx - u) ** 2 + (yy - v) ** 2)
    f = img.astype(np.float32)
    col = np.array(color_bgr, np.float32)
    halo = np.where(d <= r, 1.0, 0.8 * np.exp(-(((d - r) / (0.45 * r)) ** 2))).astype(np.float32)
    # the shell is a little darker at the rim
    shade = np.clip(1.0 - 0.25 * (d / r) ** 2, 0.7, 1.0)
    body = col * np.where(d <= r, shade, 1.0)[..., None]
    f = f * (1 - halo[..., None]) + body * halo[..., None]
    core_r = (0.6 if overexposed else 0.3) * r
    core = np.clip((core_r - d) / (0.25 * r) + 0.5, 0, 1).astype(np.float32) * (1.0 if overexposed else 0.5)
    f = f * (1 - core[..., None]) + 255.0 * core[..., None]
    img[:] = np.clip(f, 0, 255).astype(np.uint8)
    return (u, v), r


def occlude_marker(img: np.ndarray, cam: Camera, mat: dict, marker_id: int, frac: float, rng):
    """Cover part of a marker with a skin-coloured blob (a hand / foot)."""
    corners = mats.marker_corners_mm(mat)[marker_id]
    c = corners.mean(axis=0)
    off = (rng.uniform(-1, 1, 2) * 20)
    p, z = cam.project([(c[0] + off[0], c[1] + off[1], 0)])
    u, v = p[0]
    pts, _ = cam.project([(x, y, 0) for x, y in corners])
    size = np.linalg.norm(pts[0] - pts[2]) * frac
    cv2.ellipse(img, (int(u), int(v)), (int(size * 0.7), int(size * 0.45)),
                rng.uniform(0, 180), 0, 360, (120, 160, 205), -1, cv2.LINE_AA)


def render_scene(mat_id: str, balls, *, tilt=20, azimuth=0, dist=1300, roll=0, f_scale=1.0,
                 gain=1.0, wb=(1, 1, 1), gamma=1.0, noise=3.0, blur=0.0, jpeg=90,
                 occlude=None, overexposed=True, rng=None, vignette=0.2, size=(1600, 1200)) -> tuple[bytes, Camera]:
    """balls: list of (x_mm, y_mm, 'A'|'B'). occlude: list of (marker_id, fraction). size: (w, h) px."""
    rng = rng or np.random.default_rng(0)
    mat = mats.get_mat(mat_id)
    world, A = world_image(mat)
    w, h = size
    cam = look_at_camera((400, 300), tilt, azimuth, dist, roll, w, h, f=0.8 * max(w, h) * f_scale)
    H = cam.H_m2i() @ A
    img = cv2.warpPerspective(world, H, (w, h), flags=cv2.INTER_LINEAR, borderValue=(90, 100, 110))
    # lighting: gain, white balance, gradient (window light), gamma
    f = img.astype(np.float32) / 255.0
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ang = rng.uniform(0, 2 * math.pi)
    grad = 1 + vignette * ((xx / w - 0.5) * math.cos(ang) + (yy / h - 0.5) * math.sin(ang))
    f = f * gain * grad[..., None] * np.array(wb, np.float32)
    f = np.clip(f, 0, 1) ** gamma
    img = (f * 255).astype(np.uint8)
    for m_id, frac in (occlude or []):
        occlude_marker(img, cam, mat, m_id, frac, rng)
    for (x, y, b) in balls:
        draw_glow_ball(img, cam, x, y, COLORS[b], overexposed=overexposed, rng=rng)
    if blur > 0:
        img = cv2.GaussianBlur(img, (0, 0), blur)
    if noise > 0:
        img = np.clip(img.astype(np.float32) + rng.normal(0, noise, img.shape), 0, 255).astype(np.uint8)
    ok, buf = cv2.imencode(".jpg", img, [cv2.IMWRITE_JPEG_QUALITY, int(jpeg)])
    assert ok
    return buf.tobytes(), cam


def markers_visible(cam: Camera, mat: dict, margin_px=10) -> bool:
    for c in mats.marker_corners_mm(mat).values():
        p, z = cam.project([(x, y, 0) for x, y in c])
        if (z <= 0).any() or (p < margin_px).any() or (p[:, 0] > cam.w - margin_px).any() or (p[:, 1] > cam.h - margin_px).any():
            return False
    return True


def safe_ball_position(mat: dict, rng, margin=25.0, tries=1000):
    """Random ball spot whose zone is unambiguous within `margin` mm and not on a marker."""
    w, h = mat["size_mm"]
    boxes = list(mats.marker_corners_mm(mat).values())
    for _ in range(tries):
        x, y = rng.uniform(60, w - 60), rng.uniform(60, h - 60)
        if any(b[0, 0] - 90 <= x <= b[2, 0] + 90 and b[0, 1] - 90 <= y <= b[2, 1] + 90 for b in boxes):
            continue
        z = mats.zone_at(mat, x, y)
        ok = all(mats.zone_at(mat, x + margin * math.cos(a), y + margin * math.sin(a)) == z
                 for a in np.linspace(0, 2 * math.pi, 12, endpoint=False))
        if ok:
            return x, y, z
    raise RuntimeError("no safe position")


def ball_hides_marker(cam: Camera, mat: dict, x: float, y: float, glow=2.0) -> bool:
    """True if the ball's glow (in the photo) overlaps any marker (a real retake case)."""
    r_mm = BALL_DIAMETER_MM / 2
    p, z = cam.project([(x, y, -r_mm)])
    r = cam.K[0, 0] * r_mm / z[0] * glow
    for c in mats.marker_corners_mm(mat).values():
        q, _ = cam.project([(cx, cy, 0) for cx, cy in c])
        d = cv2.pointPolygonTest(q.astype(np.float32).reshape(-1, 1, 2), (float(p[0, 0]), float(p[0, 1])), True)
        if d > -r:
            return True
    return False


def camera_for(kw: dict) -> Camera:
    return look_at_camera((400, 300), kw["tilt"], kw["azimuth"], kw["dist"], kw["roll"],
                          f=0.8 * 1600 * kw.get("f_scale", 1.0))
