"""POST /vision/track (spec §3-3b): homography for AR drawing + optional ball, fast on 640 px frames."""
import math
import statistics
import time

import cv2
import numpy as np
import pytest
from fastapi.testclient import TestClient

from app import mats, vision
from app.main import app
from conftest import TRACK_MS
from synth import look_at_camera, markers_visible, render_scene

client = TestClient(app)
MATS = ["target_rings", "color_grid", "grid_3x3", "goal"]
W, H = 640, 480
CORNERS = lambda mat: [(0, 0), (mat["size_mm"][0], 0), (mat["size_mm"][0], mat["size_mm"][1]), (0, mat["size_mm"][1])]


def random_view(rng, mat, w=W, h=H):
    while True:
        kw = dict(tilt=rng.uniform(0, 40), azimuth=rng.uniform(0, 360), dist=rng.uniform(1000, 1400),
                  roll=rng.uniform(-30, 30), f_scale=rng.uniform(0.9, 1.15))
        cam = look_at_camera((400, 300), kw["tilt"], kw["azimuth"], kw["dist"], kw["roll"], w, h,
                             f=0.8 * max(w, h) * kw["f_scale"])
        if markers_visible(cam, mat, margin_px=8):
            return kw, cam


def apply_H(Hl, pts):
    Hm = np.asarray(Hl, np.float64)
    return cv2.perspectiveTransform(np.asarray(pts, np.float64).reshape(-1, 1, 2), Hm).reshape(-1, 2)


@pytest.mark.parametrize("mat_id", MATS)
def test_H_maps_mat_corners_to_rendered_pixels(mat_id):
    rng = np.random.default_rng(500 + MATS.index(mat_id))
    mat = mats.get_mat(mat_id)
    errs = []
    for _ in range(8):
        kw, cam = random_view(rng, mat)
        x, y = rng.uniform(250, 550), rng.uniform(200, 400)
        data, cam2 = render_scene(mat_id, [(x, y, "A")], rng=rng, size=(W, H), noise=2.0, **kw)
        r = vision.track(data, mat_id, "A")
        assert r.ok, r
        assert r.markers_found == [0, 1, 2, 3]
        assert abs(r.H[2][2] - 1.0) < 1e-9
        truth, _ = cam2.project([(cx, cy, 0) for cx, cy in CORNERS(mat)])
        got = apply_H(r.H, CORNERS(mat))
        errs += list(np.linalg.norm(got - truth, axis=1))
        # ball: image position near the projected ball centre, mat position near the truth
        assert r.ball is not None
        bu, bv = cam2.project([(x, y, -50)])[0][0]
        assert math.hypot(r.ball["u"] - bu, r.ball["v"] - bv) < 4.0
        assert math.hypot(r.ball["x_mm"] - x, r.ball["y_mm"] - y) < 20.0
        assert 0 < r.ball["confidence"] <= 1
    assert statistics.mean(errs) < 1.5, errs
    assert max(errs) < 4.0, errs


def test_H_is_for_the_image_as_sent_even_if_larger():
    rng = np.random.default_rng(7)
    mat = mats.get_mat("goal")
    kw, cam = random_view(rng, mat, 1280, 960)
    data, cam2 = render_scene("goal", [], rng=rng, size=(1280, 960), **kw)
    r = vision.track(data, "goal")
    assert r.ok
    truth, _ = cam2.project([(cx, cy, 0) for cx, cy in CORNERS(mat)])
    assert np.linalg.norm(apply_H(r.H, CORNERS(mat)) - truth, axis=1).max() < 5.0


def test_no_ball_is_null_not_failure():
    rng = np.random.default_rng(11)
    mat = mats.get_mat("target_rings")
    kw, _ = random_view(rng, mat)
    data, _ = render_scene("target_rings", [], rng=rng, size=(W, H), **kw)
    r = vision.track(data, "target_rings", "A")
    assert r.ok and r.ball is None and r.H is not None


def test_other_colour_ball_is_ignored():
    rng = np.random.default_rng(12)
    mat = mats.get_mat("grid_3x3")
    kw, _ = random_view(rng, mat)
    data, _ = render_scene("grid_3x3", [(400, 300, "B")], rng=rng, size=(W, H), **kw)
    assert vision.track(data, "grid_3x3", "A").ball is None
    assert vision.track(data, "grid_3x3", "B").ball is not None


def _hide_markers(data, cam, mat, ids):
    img = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR)
    for i in ids:
        c = mats.marker_corners_mm(mat)[i]
        ctr = c.mean(axis=0)
        big = ctr + (c - ctr) * 1.6
        q, _ = cam.project([(x, y, 0) for x, y in big])
        cv2.fillPoly(img, [np.round(q).astype(np.int32)], (200, 200, 200))
    return cv2.imencode(".jpg", img)[1].tobytes()


def test_three_markers_still_ok_two_is_failure():
    rng = np.random.default_rng(13)
    mat = mats.get_mat("color_grid")
    kw, _ = random_view(rng, mat)
    data, cam = render_scene("color_grid", [(400, 300, "A")], rng=rng, size=(W, H), **kw)
    r3 = vision.track(_hide_markers(data, cam, mat, [2]), "color_grid")
    assert r3.ok and r3.markers_found == [0, 1, 3]
    r2 = vision.track(_hide_markers(data, cam, mat, [1, 2]), "color_grid")
    assert not r2.ok and r2.H is None and r2.markers_found == [0, 3]
    j = r2.to_api()
    assert j["ok"] is False and j["H"] is None and j["error"] == "MARKERS_MISSING" and j["hint"]


def test_api_shape_and_errors():
    rng = np.random.default_rng(14)
    mat = mats.get_mat("goal")
    kw, _ = random_view(rng, mat)
    data, _ = render_scene("goal", [(400, 300, "A")], rng=rng, size=(W, H), **kw)
    j = client.post("/vision/track", files={"image": ("f.jpg", data, "image/jpeg")},
                    data={"mat": "goal", "ball": "a"}).json()
    assert j["ok"] is True and j["markers_found"] == [0, 1, 2, 3]
    assert len(j["H"]) == 3 and all(len(row) == 3 for row in j["H"])
    assert set(j["ball"]) == {"x_mm", "y_mm", "u", "v", "confidence"}
    assert isinstance(j["ms"], int)
    r = client.post("/vision/track", files={"image": ("f.jpg", data, "image/jpeg")}, data={"mat": "nope"})
    assert r.status_code == 400 and r.json()["error"] == "UNKNOWN_MAT" and r.json()["ok"] is False
    r = client.post("/vision/track", files={"image": ("f.jpg", b"not a jpeg", "image/jpeg")}, data={"mat": "goal"})
    assert r.status_code == 200 and r.json()["ok"] is False and r.json()["error"] == "BAD_IMAGE"
    r = client.post("/vision/track", data={"mat": "goal"})
    assert r.status_code == 422 and r.json()["error"] == "INVALID_INPUT" and "detail" in r.json()


def test_speed_640px():
    """Target: < 50 ms per frame (median) on the dev Mac. Times the whole track() call incl. JPEG decode."""
    rng = np.random.default_rng(15)
    frames = []
    for i in range(40):
        m = MATS[i % 4]
        kw, _ = random_view(rng, mats.get_mat(m))
        balls = [(rng.uniform(200, 600), rng.uniform(150, 450), "A")] if i % 5 else []
        frames.append((m, render_scene(m, balls, rng=rng, size=(W, H), **kw)[0]))
    vision.track(frames[0][1], frames[0][0])  # warm-up (detector build)
    for m, data in frames:
        t0 = time.perf_counter()
        r = vision.track(data, m)
        TRACK_MS.append((time.perf_counter() - t0) * 1000)
        assert r.ok
    t = sorted(TRACK_MS[-len(frames):])
    assert t[len(t) // 2] < 50.0, t
