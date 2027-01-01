"""POST /v1/chat: the ball talks back. The AI is always a fake here."""
import json
import logging
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app import chat, generate, repo
from app.main import app

H = {"X-Device-Id": "device-chat-0001"}


@pytest.fixture(autouse=True)
def db(tmp_path, monkeypatch):
    monkeypatch.setenv("SMARTBALL_DB", str(tmp_path / "t.db"))
    repo.reset_repo()
    yield
    repo.reset_repo()


@pytest.fixture
def c():
    with TestClient(app) as cl:
        yield cl


class FakeMessages:
    def __init__(self, **over):
        self.calls, self.stop_reason, self.error = [], "end_turn", None
        self.payload = {"reply": "우와, 축구 했구나! 재미있었겠다.", "light": "green", "keep_light": False, "buzz": False,
                        "action": "none", "game_request": ""} | over

    def create(self, **kw):
        self.calls.append(kw)
        if self.error:
            raise self.error
        return SimpleNamespace(stop_reason=self.stop_reason, usage=SimpleNamespace(input_tokens=900, output_tokens=40),
                               content=[SimpleNamespace(type="text", text=json.dumps(self.payload, ensure_ascii=False))])


@pytest.fixture
def ai(monkeypatch):
    monkeypatch.delenv("SMARTBALL_OFFLINE", raising=False)
    msgs = FakeMessages()
    generate.set_client_factory(lambda: SimpleNamespace(beta=SimpleNamespace(messages=msgs)))
    yield msgs
    generate.set_client_factory(None)


def say(c, *lines, **extra):
    """say(c, "child text") or say(c, ("ball", ..), ("child", ..))"""
    ls = [{"who": "child", "text": x} if isinstance(x, str) else {"who": x[0], "text": x[1]} for x in lines]
    return c.post("/v1/chat", json={"lines": ls, **extra}, headers=H)


def test_ai_answer_and_what_is_sent(c, ai):
    r = say(c, ("ball", "안녕! 오늘 뭐 했어?"), "축구 했어", ("ball", "이겼어?"), "응 삼 대 이로", battery=83, charging=False)
    assert r.status_code == 200, r.text
    assert r.json() == {"reply": "우와, 축구 했구나! 재미있었겠다.", "light": "green", "keep_light": False, "buzz": False,
                        "action": "none", "game_request": "", "source": "llm", "chat_left": 99}
    kw = ai.calls[0]
    # the conversation starts with the child, and the ball's own first words are not lost
    assert [m["role"] for m in kw["messages"]] == ["user", "assistant", "user"]
    assert "오늘 뭐 했어?" in kw["messages"][0]["content"] and "축구 했어" in kw["messages"][0]["content"]
    assert "83%" in kw["system"] and "아니다" in kw["system"]
    assert kw["output_config"] == {"effort": "low", "format": {"type": "json_schema", "schema": chat.chat_schema()}}


def test_game_request_is_passed_on(c, ai):
    ai.payload |= {"reply": "좋아, 바로 준비할게!", "action": "make_game", "game_request": "셋이서 폭탄 돌리기"}
    assert say(c, "폭탄 돌리기 하자 우리 셋이야").json()["game_request"] == "셋이서 폭탄 돌리기"
    ai.payload |= {"game_request": " "}  # the AI forgot it: use the child's own words
    assert say(c, "폭탄 돌리기 하자").json()["game_request"] == "폭탄 돌리기 하자"
    ai.payload |= {"action": "none", "game_request": "남은 글"}
    assert say(c, "폭탄 돌리기가 뭐야").json()["game_request"] == ""


def test_bad_values_from_the_ai_are_replaced(c, ai):
    ai.payload |= {"reply": "  **안녕**  😀 반가워  ", "light": "gold", "action": "explode", "buzz": "yes", "keep_light": 1}
    j = say(c, "안녕").json()
    assert (j["reply"], j["light"], j["action"], j["buzz"], j["keep_light"]) == ("안녕 반가워", "yellow", "none", False, False)


def test_long_reply_is_cut_at_a_sentence():
    s = chat.spoken("공룡은 아주 오래전에 살았어. " * 20)
    assert len(s) <= chat.MAX_REPLY and s.endswith("살았어.")
    assert len(chat.spoken("가" * 500)) <= chat.MAX_REPLY + 1


@pytest.mark.parametrize("how", ["error", "refusal", "empty"])
def test_the_ball_still_answers_when_the_ai_fails(c, ai, how):
    if how == "error":
        ai.error = RuntimeError("boom")
    elif how == "refusal":
        ai.stop_reason = "refusal"
    else:
        ai.payload["reply"] = "😀"
    j = say(c, "안녕").json()
    assert j["source"] == "offline" and j["reply"]


def test_offline_lines(c):
    assert say(c, "빨간색으로 빛나 봐").json()["light"] == "red"
    assert say(c, "빨간색으로 빛나 봐").json()["keep_light"] is True
    assert say(c, "이제 그만할래").json()["action"] == "end"
    g = say(c, "폭탄 돌리기 하자").json()
    assert (g["action"], g["game_request"]) == ("make_game", "폭탄 돌리기 하자")
    assert say(c, "공룡 이야기 해 줘").json()["action"] == "none"


def test_chat_limit_is_apart_from_games(c, ai, monkeypatch):
    monkeypatch.setenv("SMARTBALL_CHAT_DAILY_LIMIT", "2")
    left = c.get("/v1/me", headers=H).json()["quota_left"]
    assert [say(c, "안녕").json()["chat_left"] for _ in range(2)] == [1, 0]
    j = say(c, "안녕").json()
    assert (j["source"], j["action"], j["chat_left"]) == ("quota", "end", 0)
    assert len(ai.calls) == 2, "no AI call over the limit"
    assert c.get("/v1/me", headers=H).json()["quota_left"] == left, "talking never uses up making games"


def test_server_wide_cap_covers_chat_and_games(c, ai, monkeypatch):
    monkeypatch.setenv("SMARTBALL_AI_SERVER_DAILY_LIMIT", "1")
    assert say(c, "안녕").json()["source"] == "llm"
    assert say(c, "안녕").json()["source"] == "quota"
    assert c.get("/v1/me", headers=H).json()["quota_left"] == 0


def test_what_the_child_says_is_not_kept(c, ai, caplog):
    secret = "우리 집은 은하수로 칠번지야"
    with caplog.at_level(logging.DEBUG):
        say(c, secret)
        ai.error = RuntimeError("boom")
        say(c, secret)
    assert "은하수" not in caplog.text
    rows = repo.get_repo()._all_rows("SELECT * FROM ai_request ORDER BY created_at, source DESC")
    assert len(rows) == 2 and all(r["kind"] == "chat" and r["request_text"] is None for r in rows)
    assert rows[0]["tokens_in"] == 900


def test_bad_input(c):
    assert say(c, ("ball", "안녕")).json()["error"] == "NO_CHILD_LINE"
    assert say(c, "   ").json()["error"] == "NO_CHILD_LINE"
    assert say(c, "가" * 301).status_code == 422
    assert say(c, *["안녕"] * 25).status_code == 422
    assert c.post("/v1/chat", json={"lines": [{"who": "child", "text": "안녕"}]}).json()["error"] == "NO_DEVICE_ID"
