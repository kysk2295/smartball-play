"""Rule validation, offline generator and the (mocked) Claude path."""
import copy
import json
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app import generate, rules
from app.main import app

client = TestClient(app)
EXAMPLES = rules.all_examples()


# ---------------------------------------------------------------- validation
def test_ten_examples():
    assert len(EXAMPLES) == 10
    assert {r["game_type"] for r in EXAMPLES.values()} == set(rules.GAME_TYPES)


@pytest.mark.parametrize("name", sorted(EXAMPLES))
def test_examples_validate(name):
    r = EXAMPLES[name]
    res = rules.validate(r, has_camera=True)
    assert res["ok"], res
    res_nc = rules.validate(r, has_camera=False)
    assert res_nc["ok"] == (r["mode"] == "SENSOR")


def _bad(name, mutate):
    r = copy.deepcopy(EXAMPLES[name])
    mutate(r)
    return r


BAD = {
    "fuse_min_gt_max": _bad("bomb-pass", lambda r: r["params"].update(fuse_min_s=50, fuse_max_s=20)),
    "mode_mismatch": _bad("target-roll", lambda r: r.update(mode="SENSOR")),
    "vision_two_balls": _bad("bingo", lambda r: r["players"].update(balls=2)),
    "vision_simultaneous": _bad("goal", lambda r: r["players"].update(turns="SIMULTANEOUS")),
    "simultaneous_one_ball": _bad("freeze", lambda r: r["players"].update(balls=1)),
    "out_of_range": _bad("shake-10s", lambda r: r["params"].update(time_s=99)),
    "extra_param": _bad("spin-top", lambda r: r["params"].update(speed=3)),
    "missing_param": _bad("egg-delivery", lambda r: r["params"].pop("legs")),
    "long_text": _bad("curling", lambda r: r["texts"].update(intro="가" * 61)),
    "missing_field": _bad("color-call", lambda r: r.pop("feedback")),
    "wrong_mat": _bad("target-roll", lambda r: r["params"].update(mat="goal")),
    "bad_feedback": _bad("goal", lambda r: r["feedback"].update(on_win="PARTY")),
    "unknown_game": _bad("goal", lambda r: r.update(game_type="DODGEBALL")),
    "points_len": _bad("target-roll", lambda r: r["params"].update(points=[10, 5])),
    "bad_id": _bad("goal", lambda r: r.update(id="Goal Game!")),
    "bad_schema_tag": _bad("goal", lambda r: r.update(schema="smartball.rule/2")),
}


@pytest.mark.parametrize("case", sorted(BAD))
def test_bad_rules_rejected(case):
    res = rules.validate(BAD[case], has_camera=True)
    assert not res["ok"], case
    assert res["errors"]


def test_no_camera_rejects_vision():
    res = rules.validate(EXAMPLES["target-roll"], has_camera=False)
    assert not res["ok"]
    assert any("camera" in e["message"] for e in res["errors"])


def test_non_object():
    assert not rules.validate([1, 2])["ok"]


def test_api_validate_plain_and_wrapped():
    assert client.post("/rules/validate", json=EXAMPLES["goal"]).json()["ok"] is True
    j = client.post("/rules/validate", json={"rule": EXAMPLES["goal"], "has_camera": False}).json()
    assert j["ok"] is False
    j = client.post("/rules/validate?has_camera=false", json=EXAMPLES["goal"]).json()
    assert j["ok"] is False
    j = client.post("/rules/validate", json=BAD["fuse_min_gt_max"]).json()
    assert j["ok"] is False and any(e["path"] == "/params" for e in j["errors"])


def test_api_games():
    assert len(client.get("/games").json()) == 10


# ---------------------------------------------------------------- offline generator
OFFLINE_CASES = [
    ("공을 막 흔들고 싶어", "SHAKE_COUNT"),
    ("폭탄 돌리기 하자", "BOMB_PASS"),
    ("얼음 땡 할래", "FREEZE"),
    ("음악 멈춰 놀이", "FREEZE"),
    ("팽이처럼 돌려 보고 싶어", "SPIN_TOP"),
    ("달걀 배달 게임", "EGG_DELIVERY"),
    ("공 굴려서 과녁 맞히기", "TARGET_ROLL"),
    ("컬링 하고 싶어 굴려서", "CURLING"),
    ("색깔 칸에 넣기", "COLOR_CALL"),
    ("빙고 놀이", "BINGO"),
    ("골대에 골 넣기", "GOAL"),
    ("아무거나 재밌는 거", "SHAKE_COUNT"),
]


@pytest.mark.parametrize("text,gt", OFFLINE_CASES)
def test_offline_keywords(text, gt):
    out = generate.generate(text, players=2, balls=1, has_camera=True)
    assert out["source"] == "offline"
    assert out["rule"]["game_type"] == gt
    assert rules.validate(out["rule"], has_camera=True)["ok"]
    assert out["rule"]["players"]["count"] == 2
    assert "오프라인" in out["explain"]


@pytest.mark.parametrize("text,_", OFFLINE_CASES)
def test_offline_no_camera_never_vision(text, _):
    out = generate.generate(text, players=3, balls=2, has_camera=False)
    assert out["rule"]["mode"] == "SENSOR"
    assert rules.validate(out["rule"], has_camera=False)["ok"]


def test_offline_unsafe_request():
    out = generate.generate("친구 얼굴에 공 던져서 맞히기", players=2, balls=1, has_camera=True)
    r = out["rule"]
    assert r["game_type"] == "GOAL" and r["params"]["allow_throw"] is True
    assert "다칠" in out["explain"]
    assert rules.validate(r, has_camera=True)["ok"]
    out = generate.generate("동생한테 공 던지기", players=2, balls=1, has_camera=False)
    assert out["rule"]["mode"] == "SENSOR" and "다칠" in out["explain"]


def test_offline_numbers_and_balls():
    out = generate.generate("20초 동안 7번 흔들기 3판", players=1, balls=1)
    p = out["rule"]["params"]
    assert p == {"time_s": 20, "target_count": 7} and out["rule"]["rounds"] == 3
    out = generate.generate("얼음 땡", players=2, balls=2)
    assert out["rule"]["players"] == {"count": 2, "balls": 2, "turns": "SIMULTANEOUS"}
    out = generate.generate("얼음 땡", players=2, balls=1)
    assert out["rule"]["players"] == {"count": 2, "balls": 1, "turns": "ALTERNATE"}
    out = generate.generate("100초 흔들기", players=1)
    assert out["rule"]["params"]["time_s"] == 30  # clamped


def test_api_generate_offline():
    j = client.post("/rules/generate", json={"request": "폭탄 놀이", "players": 3, "balls": 1,
                                             "has_camera": True}).json()
    assert j["rule"]["game_type"] == "BOMB_PASS" and j["source"] == "offline" and j["explain"]
    assert client.post("/rules/generate", json={"request": "x", "players": 9}).status_code == 422


# ---------------------------------------------------------------- LLM-facing schema
def _walk(s, path="$"):
    yield path, s
    if isinstance(s, dict):
        for k, v in s.items():
            yield from _walk(v, f"{path}.{k}")
    elif isinstance(s, list):
        for i, v in enumerate(s):
            yield from _walk(v, f"{path}[{i}]")


def test_llm_schema_is_structured_output_subset():
    s = generate.llm_schema()
    rule = s["properties"]["rule"]["properties"]
    assert set(rule["game_type"]["enum"]) == set(rules.GAME_TYPES)
    shapes = {frozenset(v["properties"]) for v in rule["params"]["anyOf"]}
    assert shapes == {frozenset(p["properties"]) for p in generate.param_schemas().values()}
    # 17.7k chars got a 400 "compiled grammar is too large" from the real API; 4.6k is accepted (2027-01-01)
    assert len(json.dumps(s, ensure_ascii=False)) < 6000
    for path, node in _walk(s):
        if isinstance(node, dict):
            for bad in ("if", "then", "else", "minimum", "maximum", "minLength", "maxLength",
                        "minItems", "maxItems", "pattern"):
                assert bad not in node or path.endswith(".properties"), f"{bad} at {path}"
            if node.get("type") == "object":
                assert node.get("additionalProperties") is False, path
    json.dumps(s)  # serialisable


def test_params_of_another_game_rejected():
    raw = copy.deepcopy(EXAMPLES["target-roll"])
    raw["params"] = EXAMPLES["goal"]["params"]  # both have "mat"
    with pytest.raises(ValueError, match="do not belong"):
        generate.normalize(raw, 2, 1)


def test_system_prompt_mentions_all_games():
    p = generate.system_prompt()
    for gt in rules.GAME_TYPES:
        assert gt in p
    assert "60자" in p


# ---------------------------------------------------------------- mocked Claude
class FakeMessages:
    def __init__(self, payload=None, stop_reason="end_turn", exc=None):
        self.payload, self.stop_reason, self.exc = payload, stop_reason, exc
        self.calls = []

    def create(self, **kw):
        self.calls.append(kw)
        if self.exc:
            raise self.exc
        content = [] if self.payload is None else [SimpleNamespace(type="text", text=json.dumps(self.payload, ensure_ascii=False))]
        return SimpleNamespace(stop_reason=self.stop_reason, content=content, stop_details=None)


def fake_client(**kw):
    msgs = FakeMessages(**kw)
    return SimpleNamespace(beta=SimpleNamespace(messages=msgs)), msgs


@pytest.fixture
def online(monkeypatch):
    monkeypatch.delenv("SMARTBALL_OFFLINE", raising=False)
    yield
    generate.set_client_factory(None)


def llm_rule(**over):
    r = copy.deepcopy(EXAMPLES["shake-10s"])
    r.pop("schema")
    r["id"] = "super-shake"
    r["title"] = "슈퍼 흔들기"
    r["params"] = {"time_s": 15, "target_count": 12}
    r["texts"]["round_start"] = ""
    r.update(over)
    return r


def test_llm_success_and_request_shape(online):
    c, msgs = fake_client(payload={"rule": llm_rule(), "explain": "15초 동안 12번 흔들기로 만들었어요."})
    generate.set_client_factory(lambda: c)
    out = generate.generate("엄청 빨리 흔들기", players=2, balls=1, has_camera=True)
    assert out["source"] == "llm"
    assert out["rule"]["params"] == {"time_s": 15, "target_count": 12}
    assert out["rule"]["players"]["count"] == 2
    assert "round_start" not in out["rule"]["texts"]
    assert rules.validate(out["rule"], has_camera=True)["ok"]
    kw = msgs.calls[0]
    assert kw["model"] == generate.MODEL
    assert kw["fallbacks"] == "default" and generate.FALLBACK_BETA in kw["betas"]
    assert kw["output_config"]["effort"] == "low"
    assert kw["output_config"]["format"]["type"] == "json_schema"
    assert "thinking" not in kw and "temperature" not in kw
    assert "엄청 빨리 흔들기" in kw["messages"][0]["content"]


def test_llm_out_of_range_is_clamped(online):
    bad = llm_rule(rounds=9, params={"time_s": 100, "target_count": 1},
                   texts={"intro": "가" * 80, "win": "와", "lose": "앗", "round_start": ""})
    c, _ = fake_client(payload={"rule": bad, "explain": "x"})
    generate.set_client_factory(lambda: c)
    out = generate.generate("흔들기", players=1)
    r = out["rule"]
    assert out["source"] == "llm"
    assert r["rounds"] == 5 and r["params"] == {"time_s": 30, "target_count": 3}
    assert len(r["texts"]["intro"]) == 60
    assert out["adjusted"]
    assert rules.validate(r)["ok"]


def test_llm_bomb_min_max_swapped(online):
    r = copy.deepcopy(EXAMPLES["bomb-pass"])
    r["params"].update(fuse_min_s=50, fuse_max_s=20)
    c, _ = fake_client(payload={"rule": r, "explain": "x"})
    generate.set_client_factory(lambda: c)
    out = generate.generate("폭탄", players=3)
    assert out["rule"]["params"]["fuse_min_s"] == 20 and out["rule"]["params"]["fuse_max_s"] == 50


def test_llm_vision_without_camera_falls_back(online):
    r = copy.deepcopy(EXAMPLES["goal"])
    c, _ = fake_client(payload={"rule": r, "explain": "골대"})
    generate.set_client_factory(lambda: c)
    out = generate.generate("골 넣기", players=2, has_camera=False)
    assert out["source"] == "fallback"
    assert out["rule"]["mode"] == "SENSOR"
    assert rules.validate(out["rule"], has_camera=False)["ok"]


def test_llm_vision_players_forced(online):
    r = copy.deepcopy(EXAMPLES["bingo"])
    r["players"] = {"count": 2, "balls": 2, "turns": "SIMULTANEOUS"}
    c, _ = fake_client(payload={"rule": r, "explain": "빙고"})
    generate.set_client_factory(lambda: c)
    out = generate.generate("빙고", players=2, balls=2)
    assert out["rule"]["players"] == {"count": 2, "balls": 1, "turns": "ALTERNATE"}


def test_llm_unknown_game_type(online):
    c, _ = fake_client(payload={"rule": llm_rule(game_type="DODGEBALL"), "explain": "x"})
    generate.set_client_factory(lambda: c)
    out = generate.generate("피구", players=2)
    assert out["source"] == "offline" and rules.validate(out["rule"])["ok"]


def test_llm_refusal(online):
    c, _ = fake_client(payload=None, stop_reason="refusal")
    generate.set_client_factory(lambda: c)
    out = generate.generate("폭탄", players=2)
    assert out["source"] == "offline" and out["rule"]["game_type"] == "BOMB_PASS"
    assert "AI가 이 요청을 만들지 않아서" in out["explain"]


def test_llm_exception(online):
    c, _ = fake_client(exc=RuntimeError("network down"))
    generate.set_client_factory(lambda: c)
    out = generate.generate("빙고", players=2)
    assert out["source"] == "offline" and out["rule"]["game_type"] == "BINGO"
    assert "AI 연결이 안 돼서" in out["explain"]


def test_llm_bad_json(online):
    msgs = FakeMessages(payload={})
    msgs.create = lambda **kw: SimpleNamespace(stop_reason="end_turn", content=[SimpleNamespace(type="text", text="{oops")])
    generate.set_client_factory(lambda: SimpleNamespace(beta=SimpleNamespace(messages=msgs)))
    assert generate.generate("빙고")["source"] == "offline"


def test_no_credentials_means_offline(online, monkeypatch):
    monkeypatch.setenv("ANTHROPIC_CONFIG_DIR", "/nonexistent-smartball-test")
    monkeypatch.delenv("ANTHROPIC_PROFILE", raising=False)
    generate.set_client_factory(None)
    out = generate.generate("흔들기")
    assert out["source"] == "offline"


def test_real_sdk_serialises_request(online, monkeypatch):
    """Drive the real anthropic SDK against a mock HTTP transport (no network, no cost):
    checks that the SDK accepts our parameters and what goes over the wire."""
    import anthropic
    import httpx2

    seen = {}
    body = {"rule": llm_rule(), "explain": "좋아요"}

    def handler(request):
        seen["headers"] = dict(request.headers)
        seen["json"] = json.loads(request.content)
        return httpx2.Response(200, json={
            "id": "msg_test", "type": "message", "role": "assistant", "model": generate.MODEL,
            "content": [{"type": "text", "text": json.dumps(body, ensure_ascii=False)}],
            "stop_reason": "end_turn", "stop_sequence": None,
            "usage": {"input_tokens": 10, "output_tokens": 10}})

    def factory():
        return anthropic.Anthropic(api_key="test-key", base_url="http://mock.local", max_retries=0,
                                   http_client=anthropic.DefaultHttpxClient(transport=httpx2.MockTransport(handler)))

    generate.set_client_factory(factory)
    out = generate.generate("흔들기", players=1)
    assert out["source"] == "llm", out
    j = seen["json"]
    assert j["model"] == generate.MODEL and j["fallbacks"] == "default"
    assert j["output_config"]["effort"] == "low" and j["output_config"]["format"]["type"] == "json_schema"
    assert generate.FALLBACK_BETA in seen["headers"].get("anthropic-beta", "")
