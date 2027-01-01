"""Mat definitions, zones, top-down render and printable PDF."""
import colorsys
import re

import cv2
import pytest
from fastapi.testclient import TestClient

from app import mats
from app.main import app

client = TestClient(app)
MATS = ["color_grid", "goal", "grid_3x3", "target_rings"]


def test_mat_list():
    assert mats.list_mats() == MATS


@pytest.mark.parametrize("mid", MATS)
def test_mat_contract(mid):
    m = mats.get_mat(mid)
    assert m["size_mm"] == [800, 600]
    assert m["markers"]["dictionary"] == "DICT_4X4_50" and m["markers"]["size_mm"] == 80
    assert {(i["id"], tuple(i["center_mm"])) for i in m["markers"]["items"]} == {
        (0, (60, 60)), (1, (740, 60)), (2, (740, 540)), (3, (60, 540))}


@pytest.mark.parametrize("mid,pt,zone", [
    ("target_rings", (400, 300), "ring_1"), ("target_rings", (400, 359), "ring_1"),
    ("target_rings", (400, 361), "ring_2"), ("target_rings", (540, 300), "ring_2"),
    ("target_rings", (400, 520), "ring_3"), ("target_rings", (700, 300), "outside"),
    ("color_grid", (200, 100), "red"), ("color_grid", (600, 100), "yellow"),
    ("color_grid", (200, 500), "green"), ("color_grid", (600, 500), "blue"),
    ("color_grid", (400, 300), "gap"), ("color_grid", (60, 300), "gap"),
    ("grid_3x3", (220, 120), "cell_1"), ("grid_3x3", (400, 300), "cell_5"), ("grid_3x3", (580, 480), "cell_9"),
    ("grid_3x3", (400, 15), "outside"), ("goal", (400, 100), "goal"), ("goal", (400, 400), "outside"),
    ("goal", (900, 100), "off_mat"), ("goal", (-1, 100), "off_mat"),
])
def test_zone_at(mid, pt, zone):
    assert mats.zone_at(mats.get_mat(mid), *pt) == zone


@pytest.mark.parametrize("mid", MATS)
def test_pale_colours_never_ball_colours(mid):
    m = mats.get_mat(mid)
    colours = [z["fill"] for z in m["zones"]] + [z["stroke"] for z in m["zones"]]
    colours += [d.get("stroke") or d.get("color") for d in m.get("draw", [])]
    for hx in colours:
        r, g, b = (int(hx[i:i + 2], 16) / 255 for i in (1, 3, 5))
        h, s, v = colorsys.rgb_to_hsv(r, g, b)
        assert s < 0.35, f"{hx} not pale"
        hue = h * 360
        assert not (270 <= hue <= 330 and s > 0.15), f"{hx} magenta-ish"
        assert not (165 <= hue <= 200 and s > 0.15), f"{hx} cyan-ish"


@pytest.mark.parametrize("mid", MATS)
def test_topdown_markers_detectable(mid):
    from app import vision
    img = mats.render_topdown(mats.get_mat(mid), 1.0)
    found = vision.detect_markers(cv2.cvtColor(img, cv2.COLOR_BGR2GRAY), {0, 1, 2, 3})
    assert sorted(found) == [0, 1, 2, 3]


@pytest.mark.parametrize("mid", MATS)
def test_tiles_cover_mat_and_keep_markers_whole(mid):
    m = mats.get_mat(mid)
    tiles = mats.tile_layout(m)
    assert len(tiles) == 12
    for t in tiles:
        assert t["w"] <= 277 and t["h"] <= 190
    # every marker is entirely on at least one page
    for c in mats.marker_corners_mm(m).values():
        assert any(t["x0"] <= c[0, 0] and c[2, 0] <= t["x0"] + t["w"] and
                   t["y0"] <= c[0, 1] and c[2, 1] <= t["y0"] + t["h"] for t in tiles)
    # cut regions partition the mat
    area = sum((t["cut"][2] - t["cut"][0]) * (t["cut"][3] - t["cut"][1]) for t in tiles)
    assert abs(area - 800 * 600) < 1e-6


def test_pdf_endpoint():
    r = client.get("/mats/target_rings.pdf")
    assert r.status_code == 200 and r.headers["content-type"] == "application/pdf"
    assert r.content.startswith(b"%PDF")
    assert len(re.findall(rb"/Type /Page\b", r.content)) == 12
    # A4 landscape media box
    assert b"841.8898 595.2756" in r.content or b"841.89 595.28" in r.content


def test_json_endpoint_and_404():
    j = client.get("/mats/grid_3x3.json").json()
    assert [z["id"] for z in j["zones"]] == [f"cell_{i}" for i in range(1, 10)]
    assert client.get("/mats/nope.pdf").status_code == 404
    assert client.get("/mats/goal.png").status_code == 404
    assert len(client.get("/mats").json()["mats"]) == 4


def test_health():
    j = client.get("/health").json()
    assert j["ok"] is True and len(j["mats"]) == 4 and j["games"] == 10
