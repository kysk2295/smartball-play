"""/v1 backend (docs/spec/backend.md v3): device scoping, profiles, balls, catalog, my games,
AI quota, sessions + bests, records. Each test gets its own temp SQLite DB; Claude is never called.
SMARTBALL_TEST_PG=<postgres url> runs the same tests on Postgres (schema wiped before each test)."""
import copy
import json
import os
import uuid
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app import generate, repo, rules, timeutil
from app.main import app

EX = rules.all_examples()
DEV_A = "device-aaaa-1111"
DEV_B = "device-bbbb-2222"


@pytest.fixture(autouse=True)
def db(tmp_path, monkeypatch):
    monkeypatch.setenv("SMARTBALL_DB", str(tmp_path / "t.db"))
    pg = os.environ.get("SMARTBALL_TEST_PG")
    if pg:
        import psycopg

        with psycopg.connect(pg, autocommit=True) as c:
            c.execute("DROP SCHEMA public CASCADE")
            c.execute("CREATE SCHEMA public")
        monkeypatch.setenv("DATABASE_URL", pg)
    repo.reset_repo()
    yield tmp_path / "t.db"
    repo.reset_repo()


@pytest.fixture
def c():
    with TestClient(app) as cl:  # runs the lifespan (DB open, migrations, catalog seed)
        yield cl


def H(dev=DEV_A, **extra):
    return {"X-Device-Id": dev, **extra}


def mk_profile(c, nick="하늘", dev=DEV_A, color="#FF6B6B"):
    r = c.post("/v1/profiles", json={"nickname": nick, "color": color}, headers=H(dev))
    assert r.status_code == 201, r.text
    return r.json()["profile"]["id"]


def sess(players, game_type="SHAKE_COUNT", sid=None, ended_at=None, **kw):
    return {"id": sid or str(uuid.uuid4()), "game_ref": "catalog:shake-10s", "title": "10초 흔들기",
            "game_type": game_type, "mode": rules.mode_for(game_type), "rounds": 1,
            "started_at": "2026-11-09T01:00:00Z", "ended_at": ended_at or "2026-11-09T01:01:00Z",
            "ball_ids": ["chip-1"], "players": players, **kw}


def shake(pid, v, slot=1, result="WIN", key="shakes_in_10s"):
    return {"slot": slot, "profile_id": pid, "score": v, "result": result,
            "metric": {"key": key, "value": v, "unit": "회"}}


def freeze_time(monkeypatch, iso):
    t = timeutil.parse(iso)
    monkeypatch.setattr(timeutil, "utcnow", lambda: t)
    import app.api_v1 as v1
    monkeypatch.setattr(v1, "utcnow", lambda: t)


# ---------------------------------------------------------------- device header / errors
def test_no_device_id(c):
    r = c.get("/v1/me")
    assert r.status_code == 400
    j = r.json()
    assert j["ok"] is False and j["error"] == "NO_DEVICE_ID" and j["hint"]


def test_bad_device_id(c):
    r = c.get("/v1/me", headers=H("x"))
    assert r.status_code == 400 and r.json()["error"] == "BAD_DEVICE_ID"


def test_unknown_v1_route_has_error_shape(c):
    r = c.get("/v1/nope", headers=H())
    assert r.status_code == 404 and r.json()["error"] == "NOT_FOUND" and r.json()["ok"] is False


def test_validation_error_shape(c):
    r = c.post("/v1/profiles", json={}, headers=H())
    assert r.status_code == 422 and r.json()["error"] == "INVALID_INPUT"


@pytest.mark.skipif(bool(os.environ.get("SMARTBALL_TEST_PG")), reason="SQLite file only")
def test_db_file_created_on_start(db, c):
    assert db.exists()


# ---------------------------------------------------------------- start
def test_me_creates_owner(c):
    j = c.get("/v1/me", headers=H()).json()
    assert j["ok"] and j["device_id"] == DEV_A
    assert j["profiles"] == [] and j["balls"] == []
    assert j["quota_left"] == 50 and j["ai"]["daily_limit"] == 50
    created = j["created_at"]
    assert c.get("/v1/me", headers=H()).json()["created_at"] == created


def test_app_config_and_health(c, monkeypatch):
    monkeypatch.setenv("SMARTBALL_FEATURE_AR", "0")
    j = c.get("/v1/app-config", headers=H()).json()
    assert j["ok"] and j["features"] == {"ar": False, "ai": True} and "min_app_version" in j
    h = c.get("/v1/health").json()
    assert h["ok"] and h["db"] == "ok" and h["games"] == 10 and "target_rings" in h["vision"]["mats"]


# ---------------------------------------------------------------- profiles
def test_profiles_crud(c):
    pid = mk_profile(c, " 하늘  별 ")
    lst = c.get("/v1/profiles", headers=H()).json()["profiles"]
    assert [p["nickname"] for p in lst] == ["하늘 별"]
    r = c.patch(f"/v1/profiles/{pid}", json={"nickname": "바다", "color": "#00AAFF"}, headers=H())
    assert r.json()["profile"] == {**r.json()["profile"], "nickname": "바다", "color": "#00AAFF"}
    assert c.delete(f"/v1/profiles/{pid}", headers=H()).json()["ok"]
    assert c.get("/v1/profiles", headers=H()).json()["profiles"] == []
    assert c.delete(f"/v1/profiles/{pid}", headers=H()).status_code == 404


def test_profile_errors(c):
    mk_profile(c, "하늘")
    r = c.post("/v1/profiles", json={"nickname": "하늘"}, headers=H())
    assert r.status_code == 409 and r.json()["error"] == "NICKNAME_TAKEN"
    assert c.post("/v1/profiles", json={"nickname": "   "}, headers=H()).json()["error"] == "NICKNAME_EMPTY"
    assert c.post("/v1/profiles", json={"nickname": "가" * 11}, headers=H()).json()["error"] == "NICKNAME_TOO_LONG"
    for i in range(5):
        mk_profile(c, f"친구{i}")
    r = c.post("/v1/profiles", json={"nickname": "일곱"}, headers=H())
    assert r.status_code == 400 and r.json()["error"] == "PROFILE_LIMIT"
    # same nickname on another phone is fine
    mk_profile(c, "하늘", dev=DEV_B)


def test_profile_rename_conflict(c):
    a = mk_profile(c, "하늘")
    mk_profile(c, "바다")
    assert c.patch(f"/v1/profiles/{a}", json={"nickname": "바다"}, headers=H()).status_code == 409
    assert c.patch(f"/v1/profiles/{a}", json={"nickname": "하늘"}, headers=H()).status_code == 200


def test_delete_profile_removes_records(c):
    a, b = mk_profile(c, "하늘"), mk_profile(c, "바다")
    c.post("/v1/sessions", json=sess([shake(a, 10)]), headers=H())
    c.post("/v1/sessions", json=sess([shake(a, 7), shake(b, 9, slot=2, result="LOSE")]), headers=H())
    c.delete(f"/v1/profiles/{a}", headers=H())
    j = c.get("/v1/records", headers=H()).json()
    assert [x["nickname"] for x in j["bests"]] == ["바다"]
    assert len(j["recent"]) == 1 and [p["slot"] for p in j["recent"][0]["players"]] == [2]


# ---------------------------------------------------------------- balls
def test_balls_put_get_delete(c):
    r = c.put("/v1/balls/AA:BB:CC", json={"ble_name": "SmartBall-A1", "fw_version": "0.3.1", "last_battery": 87},
              headers=H())
    assert r.status_code == 201 and r.json()["created"]
    bid = r.json()["ball"]["id"]
    r = c.put("/v1/balls/AA:BB:CC", json={"last_battery": 80, "nickname": "빨강이"}, headers=H())
    assert r.status_code == 200 and not r.json()["created"]
    b = r.json()["ball"]
    assert b["id"] == bid and b["last_battery"] == 80 and b["fw_version"] == "0.3.1" and b["nickname"] == "빨강이"
    assert len(c.get("/v1/balls", headers=H()).json()["balls"]) == 1
    assert len(c.get("/v1/me", headers=H()).json()["balls"]) == 1
    assert c.delete(f"/v1/balls/{bid}", headers=H()).json()["ok"]
    assert c.get("/v1/balls", headers=H()).json()["balls"] == []
    r = c.delete(f"/v1/balls/{bid}", headers=H())
    assert r.status_code == 404 and r.json()["error"] == "BALL_NOT_FOUND"


def test_ball_bad_battery(c):
    assert c.put("/v1/balls/AA", json={"last_battery": 150}, headers=H()).status_code == 422


# ---------------------------------------------------------------- catalog
def test_catalog_and_etag(c):
    r = c.get("/v1/catalog", headers=H())
    assert r.status_code == 200
    games = r.json()["games"]
    assert len(games) == 10 and {g["rule"]["game_type"] for g in games} == set(rules.GAME_TYPES)
    assert games[0]["rule"]["game_type"] == "SHAKE_COUNT" and all(g["version"] == 1 for g in games)
    etag = r.headers["etag"]
    r2 = c.get("/v1/catalog", headers=H(**{"If-None-Match": etag}))
    assert r2.status_code == 304 and r2.headers["etag"] == etag and r2.content == b""
    assert c.get("/v1/catalog", headers=H(**{"If-None-Match": '"old"'})).status_code == 200


def test_catalog_min_app_version_and_reseed(c, db):
    r = repo.get_repo()
    r._exec("UPDATE catalog_game SET min_app_version = '2.0.0' WHERE id = 'goal'")
    old = c.get("/v1/catalog", headers=H(**{"X-App-Version": "1.4.0"})).json()["games"]
    assert len(old) == 9 and "goal" not in [g["id"] for g in old]
    assert len(c.get("/v1/catalog", headers=H(**{"X-App-Version": "2.1"})).json()["games"]) == 10
    # a changed spec file bumps the version (and the ETag)
    e1 = c.get("/v1/catalog", headers=H()).headers["etag"]
    rule = copy.deepcopy(EX["goal"])
    rule["title"] = "새 골대"
    r.seed_catalog([{"id": "goal", "rule_json": json.dumps(rule, ensure_ascii=False, sort_keys=True), "sort": 100}],
                   timeutil.now_s())
    g = {x["id"]: x for x in c.get("/v1/catalog", headers=H()).json()["games"]}["goal"]
    assert g["version"] == 2 and g["rule"]["title"] == "새 골대"
    assert c.get("/v1/catalog", headers=H()).headers["etag"] != e1


# ---------------------------------------------------------------- my games
def test_games_save_dedupe_patch_delete(c):
    pid = mk_profile(c)
    rule = copy.deepcopy(EX["bomb-pass"])
    r = c.post("/v1/games", json={"rule": rule, "request_text": "폭탄 돌리기", "source": "ai", "profile_id": pid},
               headers=H())
    assert r.status_code == 201 and r.json()["created"]
    g = r.json()["game"]
    assert g["ref"] == f"mine:{g['id']}" and g["game_type"] == "BOMB_PASS" and g["created_by_profile"] == pid
    # same rule with keys in another order -> same game
    shuffled = json.loads(json.dumps(dict(reversed(list(rule.items())))))
    r = c.post("/v1/games", json={"rule": shuffled, "source": "edit"}, headers=H())
    assert r.status_code == 200 and not r.json()["created"] and r.json()["game"]["id"] == g["id"]
    other = copy.deepcopy(EX["shake-10s"])
    g2 = c.post("/v1/games", json={"rule": other}, headers=H()).json()["game"]
    # favorites first, then newest
    c.patch(f"/v1/games/{g['id']}", json={"favorite": True, "title": "무서운 폭탄"}, headers=H())
    lst = c.get("/v1/games", headers=H()).json()["games"]
    assert [x["id"] for x in lst] == [g["id"], g2["id"]]
    assert lst[0]["favorite"] and lst[0]["title"] == "무서운 폭탄" and lst[0]["rule"]["title"] == "무서운 폭탄"
    # title change keeps the hash: re-saving the original rule finds the same game
    assert c.post("/v1/games", json={"rule": rule}, headers=H()).json()["game"]["id"] == g["id"]
    assert c.delete(f"/v1/games/{g['id']}", headers=H()).json()["ok"]
    assert [x["id"] for x in c.get("/v1/games", headers=H()).json()["games"]] == [g2["id"]]
    assert c.patch(f"/v1/games/{g['id']}", json={"favorite": False}, headers=H()).status_code == 404
    # saving it again revives the same id
    r = c.post("/v1/games", json={"rule": rule}, headers=H())
    assert r.json()["game"]["id"] == g["id"]


def test_games_errors(c):
    bad = copy.deepcopy(EX["goal"])
    bad["players"]["balls"] = 2
    r = c.post("/v1/games", json={"rule": bad}, headers=H())
    assert r.status_code == 400 and r.json()["error"] == "INVALID_RULE" and r.json()["errors"]
    r = c.post("/v1/games", json={"rule": EX["goal"], "profile_id": "nope"}, headers=H())
    assert r.status_code == 404 and r.json()["error"] == "PROFILE_NOT_FOUND"
    g = c.post("/v1/games", json={"rule": EX["goal"]}, headers=H()).json()["game"]
    assert c.patch(f"/v1/games/{g['id']}", json={"title": "  "}, headers=H()).json()["error"] == "TITLE_EMPTY"
    assert c.patch(f"/v1/games/{g['id']}", json={"title": "가" * 31}, headers=H()).json()["error"] == "TITLE_TOO_LONG"


# ---------------------------------------------------------------- AI
def test_generate_offline_and_logged(c, db):
    pid = mk_profile(c)
    r = c.post("/v1/rules/generate", json={"request": "폭탄 돌리기 하자", "players": 2, "balls": 1,
                                           "has_camera": True, "profile_ids": [pid]}, headers=H())
    j = r.json()
    assert r.status_code == 200 and j["rule"]["game_type"] == "BOMB_PASS" and j["source"] == "offline"
    assert j["quota_left"] == 49 and rules.validate(j["rule"])["ok"]
    row = repo.get_repo()._one("SELECT * FROM ai_request")
    assert row["kind"] == "generate" and row["request_text"] == "폭탄 돌리기 하자" and row["profile_id"] == pid
    assert row["result_game_type"] == "BOMB_PASS" and row["device_id"] == DEV_A


def test_edit_and_validate(c):
    r = c.post("/v1/rules/edit", json={"rule": EX["bomb-pass"], "request": "더 빨리", "has_camera": True},
               headers=H())
    j = r.json()
    assert r.status_code == 200 and j["changes"] and j["source"] == "offline" and j["quota_left"] == 49
    bad = copy.deepcopy(EX["goal"])
    bad["mode"] = "SENSOR"
    r = c.post("/v1/rules/edit", json={"rule": bad, "request": "더 빨리"}, headers=H())
    assert r.status_code == 400 and r.json()["error"] == "INVALID_RULE"
    assert c.post("/v1/rules/validate", json=EX["goal"], headers=H()).json()["ok"]
    assert not c.post("/v1/rules/validate", json={"rule": EX["goal"], "has_camera": False}, headers=H()).json()["ok"]


class FakeMessages:
    def __init__(self):
        self.calls = 0

    def create(self, **kw):
        self.calls += 1
        rule = copy.deepcopy(EX["shake-10s"])
        rule.pop("schema")
        rule["id"] = "super-shake"
        rule["title"] = "슈퍼 흔들기"
        rule["params"] = {"time_s": 15, "target_count": 12}
        rule["texts"]["round_start"] = ""
        text = json.dumps({"rule": rule, "explain": "15초 동안 12번!"}, ensure_ascii=False)
        return SimpleNamespace(stop_reason="end_turn", content=[SimpleNamespace(type="text", text=text)],
                               usage=SimpleNamespace(input_tokens=321, output_tokens=123))


@pytest.fixture
def fake_llm(monkeypatch):
    monkeypatch.delenv("SMARTBALL_OFFLINE", raising=False)
    msgs = FakeMessages()
    generate.set_client_factory(lambda: SimpleNamespace(beta=SimpleNamespace(messages=msgs)))
    yield msgs
    generate.set_client_factory(None)


def test_quota_exhaustion_goes_offline(c, fake_llm, monkeypatch):
    monkeypatch.setenv("SMARTBALL_AI_DAILY_LIMIT", "2")
    body = {"request": "흔들기 엄청 빨리", "players": 1, "balls": 1, "has_camera": True}
    r1 = c.post("/v1/rules/generate", json=body, headers=H()).json()
    assert r1["source"] == "llm" and r1["quota_left"] == 1
    r2 = c.post("/v1/rules/edit", json={"rule": r1["rule"], "request": "더 길게"}, headers=H()).json()
    assert r2["source"] == "ai" and r2["quota_left"] == 0
    assert fake_llm.calls == 2
    r3 = c.post("/v1/rules/generate", json=body, headers=H()).json()
    assert r3["source"] == "offline" and r3["quota_left"] == 0 and r3["quota_exceeded"]
    assert "AI 사용 횟수" in r3["explain"] and rules.validate(r3["rule"])["ok"]
    r4 = c.post("/v1/rules/edit", json={"rule": r1["rule"], "request": "더 빨리"}, headers=H()).json()
    assert r4["source"] == "offline" and r4["quota_left"] == 0 and r4["changes"]
    assert fake_llm.calls == 2  # Claude not called once the quota is used up
    assert c.get("/v1/me", headers=H()).json()["quota_left"] == 0
    # another phone has its own quota
    assert c.post("/v1/rules/generate", json=body, headers=H(DEV_B)).json()["source"] == "llm"
    rows = repo.get_repo()._all_rows("SELECT source, tokens_in, tokens_out FROM ai_request WHERE device_id = ?",
                                     (DEV_A,))
    assert sorted(r["source"] for r in rows) == ["ai", "llm", "quota", "quota"]
    assert {(r["tokens_in"], r["tokens_out"]) for r in rows if r["source"] != "quota"} == {(321, 123)}


def test_old_rules_endpoints_share_one_quota(c, fake_llm, monkeypatch):
    monkeypatch.setenv("SMARTBALL_AI_DAILY_LIMIT", "2")
    body = {"request": "흔들기 엄청 빨리"}
    r1 = c.post("/rules/generate", json=body).json()
    assert r1["source"] == "llm" and r1["quota_left"] == 1
    # a made-up X-Device-Id does not give the old endpoints a fresh quota
    r2 = c.post("/rules/edit", json={"rule": r1["rule"], "request": "더 길게"}, headers=H()).json()
    assert r2["source"] == "ai" and r2["quota_left"] == 0
    r3 = c.post("/rules/generate", json=body, headers=H(DEV_B)).json()
    assert r3["source"] == "offline" and r3["quota_exceeded"] and "AI 사용 횟수" in r3["explain"]
    r4 = c.post("/rules/edit", json={"rule": r1["rule"], "request": "더 빨리"}).json()
    assert r4["source"] == "offline" and r4["quota_exceeded"] and r4["changes"]
    assert fake_llm.calls == 2
    # the app's own quota is untouched, and no header can name the shared owner
    assert c.get("/v1/me", headers=H()).json()["quota_left"] == 2
    assert c.get("/v1/me", headers=H("_legacy_rules")).json()["error"] == "BAD_DEVICE_ID"


def test_old_rules_endpoints_obey_server_wide_quota(c, fake_llm, monkeypatch):
    monkeypatch.setenv("SMARTBALL_AI_SERVER_DAILY_LIMIT", "1")
    assert c.post("/rules/generate", json={"request": "흔들기"}).json()["source"] == "llm"
    assert c.post("/v1/rules/generate", json={"request": "흔들기"}, headers=H()).json()["quota_exceeded"]
    assert c.post("/rules/generate", json={"request": "흔들기"}).json()["quota_exceeded"]
    assert fake_llm.calls == 1


def test_quota_resets_next_seoul_day(c, monkeypatch):
    monkeypatch.setenv("SMARTBALL_AI_DAILY_LIMIT", "1")
    freeze_time(monkeypatch, "2026-11-09T14:30:00Z")  # 23:30 in Seoul
    c.post("/v1/rules/generate", json={"request": "흔들기"}, headers=H())
    assert c.get("/v1/me", headers=H()).json()["quota_left"] == 0
    freeze_time(monkeypatch, "2026-11-09T15:00:00Z")  # 00:00 next day in Seoul
    assert c.get("/v1/me", headers=H()).json()["quota_left"] == 1


def test_server_wide_quota(c, monkeypatch):
    monkeypatch.setenv("SMARTBALL_AI_SERVER_DAILY_LIMIT", "1")
    c.post("/v1/rules/generate", json={"request": "흔들기"}, headers=H(DEV_B))
    assert c.get("/v1/me", headers=H()).json()["quota_left"] == 0


def test_old_ai_texts_cleared_on_start(db, monkeypatch):
    with TestClient(app) as cl:
        cl.post("/v1/rules/generate", json={"request": "옛날 말"}, headers=H())
        cl.post("/v1/rules/generate", json={"request": "오늘 말"}, headers=H())
    r = repo.get_repo()
    old = timeutil.fmt(timeutil.utcnow() - timedelta(days=31))
    r._exec("UPDATE ai_request SET created_at = ? WHERE request_text = '옛날 말'", (old,))
    repo.reset_repo()
    with TestClient(app):
        texts = {x["request_text"] for x in repo.get_repo()._all_rows("SELECT request_text FROM ai_request")}
    assert texts == {None, "오늘 말"}


# ---------------------------------------------------------------- sessions + bests
def test_session_new_best_higher_is_better(c):
    a, b = mk_profile(c, "하늘"), mk_profile(c, "바다")
    r = c.post("/v1/sessions", json=sess([shake(a, 10), shake(b, 8, slot=2, result="LOSE")]), headers=H())
    assert r.status_code == 200
    assert r.json()["players"] == [{"slot": 1, "new_best": True, "previous_best": None},
                                   {"slot": 2, "new_best": True, "previous_best": None}]
    r = c.post("/v1/sessions", json=sess([shake(a, 9), shake(b, 12, slot=2)]), headers=H())
    assert r.json()["players"] == [{"slot": 1, "new_best": False, "previous_best": 10},
                                   {"slot": 2, "new_best": True, "previous_best": 8}]
    r = c.post("/v1/sessions", json=sess([shake(a, 10)]), headers=H())  # a tie is not a new best
    assert r.json()["players"][0] == {"slot": 1, "new_best": False, "previous_best": 10}
    bests = {x["nickname"]: x["value"] for x in c.get("/v1/records", headers=H()).json()["bests"]}
    assert bests == {"하늘": 10, "바다": 12}


@pytest.mark.parametrize("key,game_type", [("delivery_s", "EGG_DELIVERY"), ("closest_mm", "CURLING"),
                                          ("throws_to_bingo", "BINGO")])
def test_session_lower_is_better(c, key, game_type):
    a = mk_profile(c)

    def p(v):
        return [{"slot": 1, "profile_id": a, "result": "WIN", "metric": {"key": key, "value": v}}]
    c.post("/v1/sessions", json=sess(p(20.5), game_type), headers=H())
    r = c.post("/v1/sessions", json=sess(p(25), game_type), headers=H()).json()
    assert r["players"][0] == {"slot": 1, "new_best": False, "previous_best": 20.5}
    r = c.post("/v1/sessions", json=sess(p(12), game_type), headers=H()).json()
    assert r["players"][0] == {"slot": 1, "new_best": True, "previous_best": 20.5}
    b = c.get("/v1/records", headers=H()).json()["bests"]
    assert b == [{**b[0], "value": 12, "higher_is_better": False, "metric_key": key, "game_type": game_type}]


def test_explicit_higher_is_better_wins(c):
    a = mk_profile(c)
    m = lambda v: [{"slot": 1, "profile_id": a, "metric": {"key": "turns", "value": v, "higher_is_better": False}}]
    c.post("/v1/sessions", json=sess(m(5), "SPIN_TOP"), headers=H())
    assert c.post("/v1/sessions", json=sess(m(3), "SPIN_TOP"), headers=H()).json()["players"][0]["new_best"]


def test_session_idempotent_resend(c):
    a = mk_profile(c)
    body = sess([shake(a, 10)])
    first = c.post("/v1/sessions", json=body, headers=H()).json()
    assert first["duplicate"] is False and first["players"][0]["new_best"]
    again = c.post("/v1/sessions", json=body, headers=H()).json()
    assert again["duplicate"] is True and again["players"] == first["players"]
    # even with different content, the first save wins
    body2 = {**body, "players": [shake(a, 99)]}
    assert c.post("/v1/sessions", json=body2, headers=H()).json()["players"] == first["players"]
    j = c.get("/v1/sessions", headers=H()).json()
    assert len(j["sessions"]) == 1
    assert c.get("/v1/records", headers=H()).json()["bests"][0]["value"] == 10


def test_session_without_metric_and_guests(c):
    a = mk_profile(c)
    body = sess([{"slot": 1, "profile_id": a, "score": 0, "result": "WIN", "metric": None},
                 {"slot": 2, "profile_id": None, "name": "손님", "score": 3, "result": "LOSE"}], "BOMB_PASS")
    r = c.post("/v1/sessions", json=body, headers=H()).json()
    assert r["players"] == [{"slot": 1, "new_best": False, "previous_best": None},
                            {"slot": 2, "new_best": False, "previous_best": None}]
    s = c.get("/v1/sessions", headers=H()).json()["sessions"][0]
    assert [p["name"] for p in s["players"]] == ["하늘", "손님"] and s["mode"] == "SENSOR"


def test_session_errors(c):
    a = mk_profile(c)
    r = c.post("/v1/sessions", json=sess([shake(a, 1), shake(a, 2, slot=1)]), headers=H())
    assert r.status_code == 400 and r.json()["error"] == "DUPLICATE_SLOT"
    r = c.post("/v1/sessions", json=sess([shake(a, 1)], ended_at="어제"), headers=H())
    assert r.status_code == 400 and r.json()["error"] == "BAD_TIME"
    assert c.post("/v1/sessions", json=sess([shake(a, 1)], "DODGEBALL"), headers=H()).status_code == 422
    assert c.post("/v1/sessions", json=sess([]), headers=H()).status_code == 422


def test_sessions_paging(c):
    a = mk_profile(c)
    for i in range(5):
        c.post("/v1/sessions", json=sess([shake(a, i)], ended_at=f"2026-11-0{i + 1}T03:00:00+09:00"), headers=H())
    p1 = c.get("/v1/sessions?limit=2", headers=H()).json()
    assert [s["ended_at"][:10] for s in p1["sessions"]] == ["2026-11-04", "2026-11-03"]
    assert p1["sessions"][0]["ended_at"] == "2026-11-04T18:00:00.000000Z"
    p2 = c.get("/v1/sessions", params={"limit": 2, "before": p1["next_before"]}, headers=H()).json()
    assert [s["ended_at"][:10] for s in p2["sessions"]] == ["2026-11-02", "2026-11-01"]
    p3 = c.get("/v1/sessions", params={"limit": 2, "before": p2["next_before"]}, headers=H()).json()
    assert len(p3["sessions"]) == 1 and p3["next_before"] is None


# ---------------------------------------------------------------- records
def test_records_today_boundary_seoul(c, monkeypatch):
    freeze_time(monkeypatch, "2026-11-10T03:00:00Z")  # Tue 12:00 in Seoul
    a = mk_profile(c)
    c.post("/v1/sessions", json=sess([shake(a, 5)], ended_at="2026-11-09T14:59:59Z"), headers=H())  # Mon 23:59 KST
    c.post("/v1/sessions", json=sess([shake(a, 6)], ended_at="2026-11-09T15:00:00Z"), headers=H())  # Tue 00:00 KST
    c.post("/v1/sessions", json=sess([shake(a, 7)], ended_at="2026-11-10T09:00:00+09:00"), headers=H())
    t = c.get("/v1/records", headers=H()).json()["today"]
    assert t["date"] == "2026-11-10" and t["games"] == 2
    assert [s["players"][0]["score"] for s in t["sessions"]] == [7, 6]
    assert t["new_bests"] == 2 and t["wins"] == 2


def test_records_shape_board_and_profile_filter(c, monkeypatch):
    freeze_time(monkeypatch, "2026-11-12T03:00:00Z")  # Thu; week starts Mon 2026-11-09 KST
    a, b = mk_profile(c, "하늘"), mk_profile(c, "바다")
    c.post("/v1/sessions", json=sess([shake(a, 10), shake(b, 14, slot=2)], ended_at="2026-11-10T01:00:00Z"),
           headers=H())
    c.post("/v1/sessions", json=sess([shake(a, 20)], ended_at="2026-11-08T14:00:00Z"), headers=H())  # last week
    for res in (("WIN", "LOSE"), ("WIN", "LOSE"), ("LOSE", "WIN")):
        c.post("/v1/sessions", json=sess([{"slot": 1, "profile_id": a, "result": res[0]},
                                          {"slot": 2, "profile_id": b, "result": res[1]}], "BOMB_PASS",
                                         ended_at="2026-11-11T01:00:00Z", game_ref="mine:abc"), headers=H())
    j = c.get("/v1/records", headers=H()).json()
    assert set(j) == {"ok", "today", "bests", "recent", "board"}
    assert len(j["recent"]) == 5 and j["recent"][0]["game_ref"] == "mine:abc"
    board = {(g["game_type"], g["by"]): g for g in j["board"]["games"]}
    assert j["board"]["week_start"] == "2026-11-09"
    shk = board[("SHAKE_COUNT", "metric")]
    assert shk["leader"]["nickname"] == "바다" and [e["value"] for e in shk["ranking"]] == [14, 10]
    bomb = board[("BOMB_PASS", "wins")]
    assert bomb["leader"] == {"profile_id": a, "nickname": "하늘", "value": 2}
    # one nickname only
    ja = c.get("/v1/records", params={"profile_id": a}, headers=H()).json()
    assert {x["nickname"] for x in ja["bests"]} == {"하늘"} and ja["bests"][0]["value"] == 20
    assert all(any(p["profile_id"] == a for p in s["players"]) for s in ja["recent"])
    assert c.get("/v1/records", params={"profile_id": "nope"}, headers=H()).status_code == 404


# ---------------------------------------------------------------- device isolation
def test_device_isolation(c):
    a = mk_profile(c, "하늘", dev=DEV_A)
    ball = c.put("/v1/balls/CHIP1", json={"ble_name": "A"}, headers=H(DEV_A)).json()["ball"]
    game = c.post("/v1/games", json={"rule": EX["goal"]}, headers=H(DEV_A)).json()["game"]
    sid = str(uuid.uuid4())
    c.post("/v1/sessions", json=sess([shake(a, 10)], sid=sid), headers=H(DEV_A))

    B = H(DEV_B)
    assert c.get("/v1/profiles", headers=B).json()["profiles"] == []
    assert c.get("/v1/balls", headers=B).json()["balls"] == []
    assert c.get("/v1/games", headers=B).json()["games"] == []
    assert c.get("/v1/sessions", headers=B).json()["sessions"] == []
    rec = c.get("/v1/records", headers=B).json()
    assert rec["bests"] == [] and rec["recent"] == [] and rec["today"]["games"] == 0 and rec["board"]["games"] == []
    me = c.get("/v1/me", headers=B).json()
    assert me["profiles"] == [] and me["balls"] == []
    # cannot touch A's rows
    assert c.patch(f"/v1/profiles/{a}", json={"nickname": "해커"}, headers=B).status_code == 404
    assert c.delete(f"/v1/profiles/{a}", headers=B).status_code == 404
    assert c.delete(f"/v1/balls/{ball['id']}", headers=B).status_code == 404
    assert c.patch(f"/v1/games/{game['id']}", json={"title": "해커"}, headers=B).status_code == 404
    assert c.delete(f"/v1/games/{game['id']}", headers=B).status_code == 404
    assert c.get("/v1/records", params={"profile_id": a}, headers=B).status_code == 404
    assert c.get("/v1/sessions", params={"profile_id": a}, headers=B).status_code == 404
    assert c.post("/v1/games", json={"rule": EX["bingo"], "profile_id": a}, headers=B).status_code == 404
    # B re-sending A's session id is refused, not merged or leaked
    r = c.post("/v1/sessions", json=sess([shake(None, 1)], sid=sid), headers=B)
    assert r.status_code == 409 and r.json()["error"] == "SESSION_ID_TAKEN" and "players" not in r.json()
    # B naming A's profile in a session: stored as a guest, A's best untouched
    r = c.post("/v1/sessions", json=sess([shake(a, 99)]), headers=B).json()
    assert r["players"][0] == {"slot": 1, "new_best": False, "previous_best": None}
    # same chip id on two phones = two separate balls
    c.put("/v1/balls/CHIP1", json={"ble_name": "B"}, headers=B)
    # A still sees everything unchanged
    A = H(DEV_A)
    assert [p["nickname"] for p in c.get("/v1/profiles", headers=A).json()["profiles"]] == ["하늘"]
    assert c.get("/v1/balls", headers=A).json()["balls"][0]["ble_name"] == "A"
    assert c.get("/v1/games", headers=A).json()["games"][0]["title"] == EX["goal"]["title"]
    assert c.get("/v1/records", headers=A).json()["bests"][0]["value"] == 10


# ---------------------------------------------------------------- mats / vision via /v1
def test_v1_mats(c):
    j = c.get("/v1/mats").json()
    assert {m["id"] for m in j["mats"]} >= {"target_rings", "goal"}
    assert c.get("/v1/mats/goal.json").json() == c.get("/mats/goal.json").json()
    r = c.get("/v1/mats/goal.pdf")
    assert r.status_code == 200 and r.content[:4] == b"%PDF"
    r = c.get("/v1/mats/nope.json")
    assert r.status_code == 404 and r.json()["error"] == "UNKNOWN_MAT"


def test_v1_vision_track_and_judge(c):
    import cv2
    import numpy as np
    frame = np.full((480, 640, 3), 255, np.uint8)
    ok, jpg = cv2.imencode(".jpg", frame)
    files = {"image": ("f.jpg", jpg.tobytes(), "image/jpeg")}
    r = c.post("/v1/vision/track", files=files, data={"mat": "target_rings", "ball": "A"}, headers=H())
    assert r.status_code == 200 and r.json()["ok"] is False and r.json()["error"] == "MARKERS_MISSING"
    r = c.post("/v1/vision/judge", files=files, data={"mat": "target_rings"}, headers=H())
    assert r.status_code == 200 and r.json()["ok"] is False and r.json()["retake"]
    r = c.post("/v1/vision/track", files=files, data={"mat": "nope"}, headers=H())
    assert r.status_code == 400 and r.json()["error"] == "UNKNOWN_MAT"
    assert c.post("/v1/vision/track", files=files, data={"mat": "goal"}).json()["error"] == "NO_DEVICE_ID"


def test_track_one_stream_per_device(c, monkeypatch):
    import app.api_v1 as v1
    monkeypatch.setattr(v1, "_tracking", {DEV_A})
    files = {"image": ("f.jpg", b"\xff\xd8xx", "image/jpeg")}
    r = c.post("/v1/vision/track", files=files, data={"mat": "goal"}, headers=H())
    assert r.status_code == 429 and r.json()["error"] == "TRACK_BUSY"
    assert c.post("/v1/vision/track", files=files, data={"mat": "goal"}, headers=H(DEV_B)).status_code == 200


# ---------------------------------------------------------------- old endpoints still work
def test_old_endpoints_alias(c):
    assert c.get("/health").json()["ok"]
    assert len(c.get("/games").json()) == 10
    assert c.post("/rules/generate", json={"request": "폭탄"}).json()["rule"]["game_type"] == "BOMB_PASS"
    assert c.post("/rules/validate", json=EX["goal"]).json()["ok"]
    assert c.get("/mats").json()["mats"]
