"""Vision judge on synthetic phone photos (3D camera, tilt <= 45 deg, glow, lighting, blur, occlusion)."""
import math

import numpy as np
import pytest
from fastapi.testclient import TestClient

from app import mats, vision
from app.main import app
from conftest import VISION_STATS
from synth import ball_hides_marker, camera_for, look_at_camera, markers_visible, render_scene, safe_ball_position

MATS = ["target_rings", "color_grid", "grid_3x3", "goal"]
N_PER_MAT = 30
MEAN_LIMIT_MM = 6.0
MAX_LIMIT_MM = 20.0


def random_scene_kwargs(rng, mat):
    while True:
        kw = dict(tilt=rng.uniform(0, 45), azimuth=rng.uniform(0, 360), dist=rng.uniform(750, 1300),
                  roll=rng.uniform(-180, 180), f_scale=rng.uniform(0.85, 1.2))
        cam = look_at_camera((400, 300), kw["tilt"], kw["azimuth"], kw["dist"], kw["roll"],
                             f=0.8 * 1600 * kw["f_scale"])
        if markers_visible(cam, mat, margin_px=15):
            break
    kw.update(gain=rng.uniform(0.55, 1.3), wb=tuple(rng.uniform(0.85, 1.15, 3)), gamma=rng.uniform(0.8, 1.25),
              noise=rng.uniform(1.5, 6), blur=rng.uniform(0, 1.6), jpeg=int(rng.uniform(70, 95)),
              overexposed=bool(rng.random() < 0.7), vignette=rng.uniform(0, 0.4))
    if rng.random() < 0.35:  # partial occlusion of one marker (hand / foot)
        kw["occlude"] = [(int(rng.integers(0, 4)), float(rng.uniform(0.5, 1.4)))]
    return kw


@pytest.mark.parametrize("mat_id", MATS)
def test_position_and_zone_accuracy(mat_id):
    rng = np.random.default_rng(1000 + MATS.index(mat_id))
    mat = mats.get_mat(mat_id)
    errs, failures = [], []
    for i in range(N_PER_MAT):
        kw = random_scene_kwargs(rng, mat)
        cam = camera_for(kw)
        while True:
            x, y, zone = safe_ball_position(mat, rng)
            if not ball_hides_marker(cam, mat, x, y):
                break
        ball = "A" if rng.random() < 0.6 else "B"
        balls = [(x, y, ball)]
        if rng.random() < 0.3:  # the other ball (other colour) also on the mat
            ox, oy, _ = safe_ball_position(mat, rng)
            if math.hypot(ox - x, oy - y) > 150 and not ball_hides_marker(cam, mat, ox, oy):
                balls.append((ox, oy, "B" if ball == "A" else "A"))
        data, _ = render_scene(mat_id, balls, rng=rng, **kw)
        r = vision.judge(data, mat_id, ball)
        if not r.ok:
            failures.append((i, r.retake, r.markers_found, kw))
            continue
        e = math.hypot(r.x_mm - x, r.y_mm - y)
        errs.append(e)
        if r.zone != zone:
            failures.append((i, f"zone {r.zone} != {zone}", round(e, 1), (round(x), round(y))))
        assert 0 <= r.confidence <= 1
    VISION_STATS[mat_id] = errs
    assert not failures, failures
    assert np.mean(errs) < MEAN_LIMIT_MM, f"mean {np.mean(errs):.2f}"
    assert max(errs) < MAX_LIMIT_MM, f"max {max(errs):.2f}"


def test_parallax_correction_matters():
    """At 40 deg tilt the raw floor hit of the ball centre is ~40 mm off; corrected it is not."""
    data, _ = render_scene("target_rings", [(400, 300, "A")], tilt=40, azimuth=30, dist=1000)
    r = vision.judge(data, "target_rings", "A")
    assert r.ok
    raw = r.debug["floor_hit_mm"]
    assert math.hypot(raw[0] - 400, raw[1] - 300) > 25
    assert math.hypot(r.x_mm - 400, r.y_mm - 300) < 6
    assert r.zone == "ring_1"


def test_three_markers_enough():
    data, _ = render_scene("grid_3x3", [(220, 120, "A")], tilt=15, occlude=[(2, 2.0)])
    r = vision.judge(data, "grid_3x3", "A")
    assert r.ok and len(r.markers_found) == 3 and 2 not in r.markers_found
    assert r.zone == "cell_1"
    assert r.confidence < 1.0


def test_markers_missing():
    data, _ = render_scene("target_rings", [(400, 300, "A")], tilt=10, occlude=[(0, 2.0), (1, 2.0)])
    r = vision.judge(data, "target_rings", "A")
    assert not r.ok and r.retake == "MARKERS_MISSING"
    assert len(r.markers_found) <= 2
    assert r.to_api()["hint"]


def test_ball_not_found():
    data, _ = render_scene("color_grid", [], tilt=20)
    r = vision.judge(data, "color_grid", "A")
    assert not r.ok and r.retake == "BALL_NOT_FOUND"
    assert r.markers_found == [0, 1, 2, 3]


def test_wrong_colour_is_not_the_ball():
    data, _ = render_scene("color_grid", [(250, 150, "B")], tilt=20)
    assert vision.judge(data, "color_grid", "A").retake == "BALL_NOT_FOUND"
    r = vision.judge(data, "color_grid", "B")
    assert r.ok and r.zone == "red"


def test_two_balls():
    data, _ = render_scene("grid_3x3", [(220, 120, "A"), (580, 480, "A")], tilt=20)
    r = vision.judge(data, "grid_3x3", "A")
    assert not r.ok and r.retake == "TWO_BALLS"


def test_both_colours_pick_requested():
    data, _ = render_scene("goal", [(400, 100, "A"), (400, 400, "B")], tilt=25, azimuth=200)
    ra, rb = vision.judge(data, "goal", "A"), vision.judge(data, "goal", "B")
    assert ra.ok and ra.zone == "goal"
    assert rb.ok and rb.zone == "outside"


def test_blurry():
    data, _ = render_scene("target_rings", [(400, 300, "A")], tilt=20, blur=9)
    r = vision.judge(data, "target_rings", "A")
    assert not r.ok and r.retake == "BLURRY"


def test_garbage_bytes():
    r = vision.judge(b"not a jpeg", "goal", "A")
    assert not r.ok and r.retake in ("BLURRY", "MARKERS_MISSING")


def test_off_mat_zone():
    data, _ = render_scene("goal", [(400, 640, "A")], tilt=10, dist=1300)
    r = vision.judge(data, "goal", "A")
    assert r.ok and r.zone == "off_mat"


# ---------------------------------------------------------------- HTTP
client = TestClient(app)


def test_api_judge_ok():
    data, _ = render_scene("target_rings", [(560, 300, "A")], tilt=20)
    res = client.post("/vision/judge", files={"image": ("p.jpg", data, "image/jpeg")},
                      data={"mat": "target_rings", "ball": "A"})
    assert res.status_code == 200
    j = res.json()
    assert j["ok"] is True and j["zone"] == "ring_3" and j["retake"] is None
    assert set(j["ball"]) == {"x_mm", "y_mm", "confidence"}
    assert j["markers_found"] == [0, 1, 2, 3]


def test_api_judge_default_ball_and_debug():
    data, _ = render_scene("target_rings", [(400, 300, "A")], tilt=5)
    res = client.post("/vision/judge?debug=true", files={"image": ("p.jpg", data, "image/jpeg")},
                      data={"mat": "target_rings"})
    j = res.json()
    assert j["ok"] and "debug" in j


def test_api_judge_failure_shape():
    data, _ = render_scene("grid_3x3", [], tilt=5)
    j = client.post("/vision/judge", files={"image": ("p.jpg", data, "image/jpeg")},
                    data={"mat": "grid_3x3", "ball": "B"}).json()
    assert j["ok"] is False and j["retake"] == "BALL_NOT_FOUND" and isinstance(j["hint"], str)
    assert j["ball"] is None and j["zone"] is None


def test_api_judge_bad_inputs():
    files = {"image": ("p.jpg", b"x", "image/jpeg")}
    assert client.post("/vision/judge", files=files, data={"mat": "nope"}).status_code == 400
    assert client.post("/vision/judge", files=files, data={"mat": "goal", "ball": "C"}).status_code == 400
