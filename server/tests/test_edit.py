"""POST /rules/edit: diff, offline keyword edits, the (mocked) Claude path, API errors."""
import copy
import json
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app import edit, generate, rules
from app.main import app

client = TestClient(app)
EX = {gt: rules.example(gt) for gt in rules.GAME_TYPES}


# ---------------------------------------------------------------- diff
def test_diff_dotted_paths_lists_and_missing():
    a = EX["TARGET_ROLL"]
    b = copy.deepcopy(a)
    b["params"]["points"] = [50, 20, 10]
    b["players"]["count"] = 3
    b["texts"]["round_start"] = "시작!"
    ch = edit.diff(a, b)
    assert {"field": "params.points", "from": [30, 20, 10], "to": [50, 20, 10]} in ch
    assert {"field": "players.count", "from": 1, "to": 3} in ch
    assert {"field": "texts.round_start", "from": None, "to": "시작!"} in ch
    assert edit.diff(a, copy.deepcopy(a)) == []


# ---------------------------------------------------------------- offline
def off(gt, text, cam=True):
    out = edit.edit(EX[gt], text, cam)
    assert out["source"] == "offline"
    assert rules.validate(out["rule"], has_camera=cam)["ok"], out
    assert out["changes"] == edit.diff(EX[gt], out["rule"])
    return out


def fields(out):
    return {c["field"]: (c["from"], c["to"]) for c in out["changes"]}


def test_offline_faster_and_players_bomb():
    out = off("BOMB_PASS", "더 무섭게 해 줘, 우리 셋이야")
    p = out["rule"]["params"]
    assert out["rule"]["players"]["count"] == 3
    assert p["fuse_max_s"] < 40 and p["fuse_min_s"] <= p["fuse_max_s"] and p["tick_speedup"] is True
    assert "인원 2→3" in out["explain"] and out["explain"].startswith("오프라인")


def test_offline_shorter_updates_title_number():
    out = off("SHAKE_COUNT", "더 짧게")
    t = out["rule"]["params"]["time_s"]
    assert t < 10 and out["rule"]["title"] == f"{t}초 흔들기"
    assert out["rule"]["texts"]["intro"].startswith(f"{t}초")


def test_offline_longer():
    assert off("EGG_DELIVERY", "더 길게 해 줘")["rule"]["params"]["time_limit_s"] > 40
    assert off("FREEZE", "음악 오래")["rule"]["params"]["play_s"] > 10


@pytest.mark.parametrize("gt,field,harder_is", [
    ("SHAKE_COUNT", "target_count", "up"), ("FREEZE", "hold_s", "up"), ("SPIN_TOP", "attempts", "down"),
    ("CURLING", "stones_per_player", "down"), ("COLOR_CALL", "calls", "up"), ("BINGO", "lines_to_win", "up"),
    ("GOAL", "shots", "down"),
])
def test_offline_harder_easier(gt, field, harder_is):
    base = EX[gt]["params"][field]
    hard = off(gt, "더 어렵게")["rule"]["params"][field]
    easy = off(gt, "쉽게 해 줘")["rule"]["params"][field]
    if harder_is == "up":
        assert hard >= base >= easy and hard > easy
    else:
        assert hard <= base <= easy and hard < easy


def test_offline_enum_steps():
    assert off("FREEZE", "어렵게")["rule"]["params"]["tolerance"] == "HARD"
    assert off("EGG_DELIVERY", "쉽게")["rule"]["params"]["impact_level"] == "EASY"


def test_offline_numbers():
    out = off("SHAKE_COUNT", "20초 동안 4명이서 3판")
    r = out["rule"]
    assert r["params"]["time_s"] == 20 and r["players"]["count"] == 4 and r["rounds"] == 3
    assert fields(out)["rounds"] == (1, 3)
    assert off("SPIN_TOP", "혼자 할래")["rule"]["players"]["count"] == 1
    assert off("GOAL", "99판")["rule"]["rounds"] == 5  # clamped


def test_offline_switch_game():
    out = off("BINGO", "폭탄 돌리기로 바꿔 줘 우리 넷이야")
    assert out["rule"]["game_type"] == "BOMB_PASS" and out["rule"]["players"]["count"] == 4
    assert fields(out)["game_type"] == ("BINGO", "BOMB_PASS")
    assert "대신" in out["explain"]
    # a game word without a switch word is not a switch ("빨리 흔들어" on a shake game stays)
    assert off("SHAKE_COUNT", "빨리 흔들어")["rule"]["game_type"] == "SHAKE_COUNT"
    assert off("FREEZE", "다른 게임 할래")["rule"]["game_type"] != "FREEZE"


def test_offline_no_camera_never_vision():
    assert off("GOAL", "다른 게임 할래", cam=False)["rule"]["mode"] == "SENSOR"
    assert off("TARGET_ROLL", "더 어렵게", cam=False)["rule"]["mode"] == "SENSOR"
    assert off("SHAKE_COUNT", "빙고로 바꿔", cam=False)["rule"]["mode"] == "SENSOR"


def test_offline_unsafe():
    out = off("BOMB_PASS", "동생한테 던지기로 바꿔")
    assert out["rule"]["game_type"] == "GOAL" and out["rule"]["params"]["allow_throw"] is True
    assert "다칠 수" in out["explain"]


def test_offline_nothing_matched():
    out = off("TARGET_ROLL", "음 몰라")
    assert out["changes"] == [] and out["rule"] == EX["TARGET_ROLL"]
    assert "그대로" in out["explain"]


# ---------------------------------------------------------------- mocked Claude
class FakeMessages:
    def __init__(self, payload=None, stop_reason="end_turn", exc=None):
        self.payload, self.stop_reason, self.exc, self.calls = payload, stop_reason, exc, []

    def create(self, **kw):
        self.calls.append(kw)
        if self.exc:
            raise self.exc
        content = [] if self.payload is None else [SimpleNamespace(type="text", text=json.dumps(self.payload, ensure_ascii=False))]
        return SimpleNamespace(stop_reason=self.stop_reason, content=content)


@pytest.fixture
def online(monkeypatch):
    monkeypatch.delenv("SMARTBALL_OFFLINE", raising=False)
    yield
    generate.set_client_factory(None)


def use(payload=None, **kw):
    msgs = FakeMessages(payload, **kw)
    generate.set_client_factory(lambda: SimpleNamespace(beta=SimpleNamespace(messages=msgs)))
    return msgs


def ai_rule(gt="BOMB_PASS", **over):
    r = copy.deepcopy(EX[gt])
    r.pop("schema")
    r["texts"].setdefault("round_start", "")
    for k, v in over.items():
        r[k] = v
    return r


def test_ai_edit_success_and_request_shape(online):
    r = ai_rule(id="whatever-ai", players={"count": 3, "balls": 1, "turns": "ALTERNATE"},
                params={"fuse_min_s": 15, "fuse_max_s": 25, "tick_speedup": True})
    msgs = use({"rule": r, "explain": "시간을 짧게, 3명으로 바꿨어요"})
    out = edit.edit(EX["BOMB_PASS"], "더 무섭게 해 줘, 우리 셋이야", True)
    assert out["source"] == "ai" and out["explain"] == "시간을 짧게, 3명으로 바꿨어요"
    assert out["rule"]["id"] == "bomb-pass"  # same game keeps its id
    assert out["changes"] == [{"field": "players.count", "from": 2, "to": 3},
                              {"field": "params.fuse_max_s", "from": 40, "to": 25}]
    kw = msgs.calls[0]
    assert kw["model"] == generate.MODEL and kw["fallbacks"] == "default"
    assert kw["output_config"]["format"]["type"] == "json_schema"
    assert kw["output_config"]["format"]["schema"] == generate.llm_schema()
    assert kw["system"] == edit.system_prompt()
    content = kw["messages"][0]["content"]
    assert "더 무섭게 해 줘" in content and '"fuse_max_s": 40' in content and "smartball.rule/1" not in content


def test_ai_values_are_clamped_and_reported(online):
    r = ai_rule("SHAKE_COUNT", rounds=9, params={"time_s": 100, "target_count": 5})
    use({"rule": r, "explain": "x"})
    out = edit.edit(EX["SHAKE_COUNT"], "엄청 길게", True)
    assert out["source"] == "ai" and out["rule"]["rounds"] == 5 and out["rule"]["params"]["time_s"] == 30
    assert out["adjusted"]


def test_ai_game_switch(online):
    use({"rule": ai_rule("FREEZE"), "explain": "얼음 땡으로 바꿨어요"})
    out = edit.edit(EX["BINGO"], "얼음 땡으로 바꿔", True)
    assert out["source"] == "ai" and out["rule"]["game_type"] == "FREEZE"
    assert {"field": "game_type", "from": "BINGO", "to": "FREEZE"} in out["changes"]


def test_ai_vision_without_camera_goes_offline(online):
    use({"rule": ai_rule("GOAL"), "explain": "골대"})
    out = edit.edit(EX["SHAKE_COUNT"], "골대로 바꿔", False)
    assert out["source"] == "offline" and out["rule"]["mode"] == "SENSOR"
    assert "검사를 통과하지 못해서" in out["explain"]


def test_ai_unknown_type_refusal_and_errors(online):
    use({"rule": ai_rule(game_type="DODGEBALL"), "explain": "x"})
    assert edit.edit(EX["SHAKE_COUNT"], "더 빨리", True)["source"] == "offline"
    use(None, stop_reason="refusal")
    out = edit.edit(EX["SHAKE_COUNT"], "더 빨리", True)
    assert out["source"] == "offline" and "AI가 이 요청을 고치지 않아서" in out["explain"]
    assert out["rule"]["params"]["time_s"] < 10  # offline still applied the words
    use(exc=RuntimeError("network down"))
    assert "AI 연결이 안 돼서" in edit.edit(EX["SHAKE_COUNT"], "더 빨리", True)["explain"]


# ---------------------------------------------------------------- API
def test_api_edit_offline():
    j = client.post("/rules/edit", json={"rule": EX["BOMB_PASS"], "request": "우리 셋이야", "has_camera": True}).json()
    assert set(j) >= {"rule", "explain", "changes", "source"}
    assert j["changes"] == [{"field": "players.count", "from": 2, "to": 3}] and j["source"] == "offline"


def test_api_edit_errors():
    bad = copy.deepcopy(EX["BOMB_PASS"])
    bad["params"]["fuse_min_s"] = 99
    r = client.post("/rules/edit", json={"rule": bad, "request": "더 빨리"})
    assert r.status_code == 400
    j = r.json()
    assert j["ok"] is False and j["error"] == "INVALID_RULE" and j["hint"] and j["errors"]
    r = client.post("/rules/edit", json={"rule": EX["BOMB_PASS"], "request": ""})
    assert r.status_code == 422 and r.json()["error"] == "INVALID_INPUT" and r.json()["hint"]
    r = client.post("/rules/edit", json={"request": "더 빨리"})
    assert r.status_code == 422 and "rule" in r.json()["hint"]
