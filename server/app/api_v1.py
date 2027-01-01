"""/v1 API (docs/spec/backend.md v3 §5). No login: the app's random device id in `X-Device-Id`
scopes every row. Errors: {"ok": false, "error": <CODE>, "hint": <Korean>}."""
from __future__ import annotations

import hashlib
import json
import logging
import re
import threading
import time
import uuid
from typing import Literal

import cv2
from fastapi import APIRouter, Body, Depends, File, Form, Header, Query, Request, UploadFile
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import JSONResponse, Response
from pydantic import BaseModel, Field

from . import __version__, chat, config, edit, generate, mats, rules, vision
from .config import MODEL, offline_forced
from .repo import Repo, get_repo
from .timeutil import fmt, now_s, parse, today_range, utcnow, week_range

log = logging.getLogger("smartball.v1")

router = APIRouter(prefix="/v1")

MAX_IMAGE_BYTES = 20 * 1024 * 1024
MAX_TRACK_BYTES = 4 * 1024 * 1024
DEVICE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]{7,63}$")
ID_RE = r"^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$"
# The old /rules/* endpoints have no device id, so all their callers share this one owner row and its
# daily AI limit. DEVICE_RE rejects a leading "_", so no X-Device-Id header can name it.
LEGACY_DEVICE = "_legacy_rules"
# metrics where a smaller number is better (backend.md §5-7 / spec v1 table)
LOWER_IS_BETTER = {"delivery_s", "closest_mm", "throws_to_bingo"}


class ApiError(Exception):
    def __init__(self, status: int, code: str, hint: str, **extra):
        super().__init__(code)
        self.status, self.code, self.hint, self.extra = status, code, hint, extra


def error_response(e: ApiError) -> JSONResponse:
    return JSONResponse({"ok": False, "error": e.code, "hint": e.hint, **e.extra}, status_code=e.status)


def new_id() -> str:
    return uuid.uuid4().hex


def num(v):
    """REAL -> int when whole (12.0 -> 12) so JSON looks like what the app sent."""
    return int(v) if isinstance(v, float) and v.is_integer() else v


# ---------------------------------------------------------------- device
class Ctx:
    def __init__(self, repo: Repo, device_id: str, owner: dict):
        self.repo, self.device_id, self.owner = repo, device_id, owner


def device(x_device_id: str | None = Header(None, alias="X-Device-Id")) -> Ctx:
    """Every /v1 call (except health and mat files): validate the header and auto-create the owner row."""
    if not x_device_id or not x_device_id.strip():
        raise ApiError(400, "NO_DEVICE_ID", "기기 ID가 없어요. 앱을 다시 열어 줘요.")
    did = x_device_id.strip()
    if not DEVICE_RE.match(did):
        raise ApiError(400, "BAD_DEVICE_ID", "기기 ID 모양이 맞지 않아요. 앱을 다시 설치해 줘요.")
    repo = get_repo()
    return Ctx(repo, did, repo.touch_owner(did, now_s()))


def legacy_ctx() -> Ctx:
    """Shared context of the old /rules/generate and /rules/edit endpoints (main.py)."""
    repo = get_repo()
    return Ctx(repo, LEGACY_DEVICE, repo.touch_owner(LEGACY_DEVICE, now_s()))


# ---------------------------------------------------------------- AI quota
def quota(ctx: Ctx) -> dict:
    limit = ctx.owner.get("ai_quota_day")
    limit = config.ai_daily_limit() if limit is None else int(limit)
    _, start, _ = today_range()
    used = ctx.repo.count_ai(start, ctx.device_id, chat=False)
    left = max(0, limit - used)
    if ctx.repo.count_ai(start) >= config.ai_server_daily_limit():
        left = 0
    return {"quota_left": left, "daily_limit": limit, "used_today": used}


def chat_left(ctx: Ctx) -> int:
    _, start, _ = today_range()
    if ctx.repo.count_ai(start) >= config.ai_server_daily_limit():
        return 0
    return max(0, config.chat_daily_limit() - ctx.repo.count_ai(start, ctx.device_id, chat=True))


def _log_ai(ctx: Ctx, kind: str, text: str | None, out: dict, source: str, ms: float, profile_id: str | None) -> None:
    u = generate.last_usage() or {}
    ctx.repo.insert_ai_request({
        "id": new_id(), "device_id": ctx.device_id, "profile_id": profile_id, "kind": kind,
        "request_text": text, "result_game_type": (out.get("rule") or {}).get("game_type"), "source": source,
        "tokens_in": u.get("in"), "tokens_out": u.get("out"), "ms": round(ms), "created_at": now_s()})


# ---------------------------------------------------------------- start
@router.get("/health")
def v1_health():
    try:
        db_ok = get_repo().ping()
    except Exception as e:  # noqa: BLE001
        log.warning("db check failed: %s", e)
        db_ok = False
    return {"ok": db_ok, "version": __version__, "db": "ok" if db_ok else "error",
            "ai": {"model": MODEL, "mode": "offline (forced)" if offline_forced() else "auto"},
            "vision": {"opencv": cv2.__version__, "mats": mats.list_mats()},
            "games": len(rules.all_examples())}


@router.get("/app-config")
def v1_app_config(ctx: Ctx = Depends(device)):
    return {"ok": True, "server_version": __version__, **config.app_config()}


@router.get("/me")
def v1_me(ctx: Ctx = Depends(device)):
    q = quota(ctx)
    return {"ok": True, "device_id": ctx.device_id, "created_at": ctx.owner["created_at"],
            "profiles": [_profile_out(p) for p in ctx.repo.list_profiles(ctx.device_id)],
            "balls": [_ball_out(b) for b in ctx.repo.list_balls(ctx.device_id)],
            "ai": q, "quota_left": q["quota_left"]}


# ---------------------------------------------------------------- profiles
def _profile_out(p: dict) -> dict:
    return {"id": p["id"], "nickname": p["nickname"], "color": p["color"], "created_at": p["created_at"]}


def _nickname(raw: str) -> str:
    n = " ".join((raw or "").split())
    if not n:
        raise ApiError(400, "NICKNAME_EMPTY", "이름을 적어 줘요.")
    if len(n) > 10:
        raise ApiError(400, "NICKNAME_TOO_LONG", "이름은 10글자까지 돼요.")
    return n


def _profile_or_404(ctx: Ctx, profile_id: str) -> dict:
    p = ctx.repo.get_profile(ctx.device_id, profile_id)
    if not p:
        raise ApiError(404, "PROFILE_NOT_FOUND", "그 이름을 찾지 못했어요.")
    return p


class ProfileIn(BaseModel):
    nickname: str = Field(..., max_length=40)
    color: str | None = Field(None, max_length=20)


class ProfilePatch(BaseModel):
    nickname: str | None = Field(None, max_length=40)
    color: str | None = Field(None, max_length=20)


@router.get("/profiles")
def v1_profiles(ctx: Ctx = Depends(device)):
    return {"ok": True, "profiles": [_profile_out(p) for p in ctx.repo.list_profiles(ctx.device_id)]}


@router.post("/profiles", status_code=201)
def v1_profile_create(body: ProfileIn, ctx: Ctx = Depends(device)):
    nick = _nickname(body.nickname)
    with ctx.repo.tx():
        if len(ctx.repo.list_profiles(ctx.device_id)) >= config.MAX_PROFILES:
            raise ApiError(400, "PROFILE_LIMIT", f"이름은 {config.MAX_PROFILES}개까지 만들 수 있어요.")
        if ctx.repo.nickname_taken(ctx.device_id, nick):
            raise ApiError(409, "NICKNAME_TAKEN", "이미 있는 이름이에요. 다른 이름을 골라 줘요.")
        row = {"id": new_id(), "device_id": ctx.device_id, "nickname": nick, "color": body.color,
               "created_at": now_s(), "deleted_at": None}
        ctx.repo.insert_profile(row)
    return {"ok": True, "profile": _profile_out(row)}


@router.patch("/profiles/{profile_id}")
def v1_profile_patch(profile_id: str, body: ProfilePatch, ctx: Ctx = Depends(device)):
    fields = {}
    with ctx.repo.tx():
        _profile_or_404(ctx, profile_id)
        if body.nickname is not None:
            nick = _nickname(body.nickname)
            if ctx.repo.nickname_taken(ctx.device_id, nick, exclude_id=profile_id):
                raise ApiError(409, "NICKNAME_TAKEN", "이미 있는 이름이에요. 다른 이름을 골라 줘요.")
            fields["nickname"] = nick
        if "color" in body.model_fields_set:
            fields["color"] = body.color
        ctx.repo.update_profile(ctx.device_id, profile_id, fields)
        p = ctx.repo.get_profile(ctx.device_id, profile_id)
    return {"ok": True, "profile": _profile_out(p)}


@router.delete("/profiles/{profile_id}")
def v1_profile_delete(profile_id: str, ctx: Ctx = Depends(device)):
    _profile_or_404(ctx, profile_id)
    ctx.repo.delete_profile(ctx.device_id, profile_id, now_s())
    return {"ok": True, "deleted": profile_id}


# ---------------------------------------------------------------- balls
def _ball_out(b: dict) -> dict:
    return {k: b[k] for k in ("id", "chip_id", "ble_name", "nickname", "fw_version", "last_battery",
                              "created_at", "last_seen_at")}


class BallIn(BaseModel):
    ble_name: str | None = Field(None, max_length=40)
    nickname: str | None = Field(None, max_length=20)
    fw_version: str | None = Field(None, max_length=40)
    last_battery: int | None = Field(None, ge=0, le=100)


@router.get("/balls")
def v1_balls(ctx: Ctx = Depends(device)):
    return {"ok": True, "balls": [_ball_out(b) for b in ctx.repo.list_balls(ctx.device_id)]}


@router.put("/balls/{chip_id}")
def v1_ball_put(chip_id: str, body: BallIn = Body(default_factory=BallIn), ctx: Ctx = Depends(device)):
    if not re.match(r"^[A-Za-z0-9:_.-]{1,64}$", chip_id):
        raise ApiError(400, "BAD_CHIP_ID", "공 칩 ID 모양이 맞지 않아요.")
    fields = body.model_dump(exclude_unset=True)
    ball, created = ctx.repo.upsert_ball(ctx.device_id, chip_id, new_id(), fields, now_s())
    return JSONResponse({"ok": True, "ball": _ball_out(ball), "created": created}, status_code=201 if created else 200)


@router.delete("/balls/{ball_id}")
def v1_ball_delete(ball_id: str, ctx: Ctx = Depends(device)):
    if not ctx.repo.delete_ball(ctx.device_id, ball_id):
        raise ApiError(404, "BALL_NOT_FOUND", "그 공을 찾지 못했어요.")
    return {"ok": True, "deleted": ball_id}


# ---------------------------------------------------------------- catalog
def _ver(s: str | None) -> tuple:
    return tuple(int(x) for x in re.findall(r"\d+", s or "")[:3]) or (0,)


@router.get("/catalog")
def v1_catalog(request: Request, ctx: Ctx = Depends(device),
               x_app_version: str | None = Header(None, alias="X-App-Version")):
    games = []
    for g in ctx.repo.list_catalog():
        if g["min_app_version"] and x_app_version and _ver(x_app_version) < _ver(g["min_app_version"]):
            continue  # new game_type this app version cannot play (backend.md §9-2)
        games.append({"id": g["id"], "version": g["version"], "sort": g["sort"],
                      "min_app_version": g["min_app_version"], "rule": json.loads(g["rule_json"])})
    body = {"ok": True, "games": games}
    raw = json.dumps(body, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    etag = '"' + hashlib.sha256(raw.encode()).hexdigest()[:20] + '"'
    headers = {"ETag": etag, "Cache-Control": "no-cache"}
    inm = request.headers.get("if-none-match", "")
    if etag in [t.strip().removeprefix("W/") for t in inm.split(",")] or inm.strip() == "*":
        return Response(status_code=304, headers=headers)
    return JSONResponse(body, headers=headers)


# ---------------------------------------------------------------- my games
def rule_hash(rule: dict) -> str:
    """Normalized JSON (sorted keys, no spaces) -> sha256. Same rule = same hash."""
    raw = json.dumps(rule, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def _game_out(g: dict) -> dict:
    rule = json.loads(g["rule_json"])
    rule["title"] = g["title"]  # PATCHed title wins; the stored rule (and its hash) stay as saved
    return {"id": g["id"], "ref": f"mine:{g['id']}", "title": g["title"], "game_type": g["game_type"],
            "mode": rule.get("mode"), "favorite": bool(g["favorite"]), "source": g["source"],
            "request_text": g["request_text"], "created_by_profile": g["created_by_profile"],
            "created_at": g["created_at"], "rule": rule}


def _game_or_404(ctx: Ctx, game_id: str) -> dict:
    g = ctx.repo.get_game(ctx.device_id, game_id)
    if not g:
        raise ApiError(404, "GAME_NOT_FOUND", "그 게임을 찾지 못했어요.")
    return g


class GameIn(BaseModel):
    rule: dict
    request_text: str | None = Field(None, max_length=500)
    source: str = Field("ai", pattern=r"^[a-z_]{1,20}$", description="ai | edit")
    profile_id: str | None = Field(None, max_length=64)


class GamePatch(BaseModel):
    title: str | None = Field(None, max_length=60)
    favorite: bool | None = None


@router.get("/games")
def v1_games(ctx: Ctx = Depends(device)):
    return {"ok": True, "games": [_game_out(g) for g in ctx.repo.list_games(ctx.device_id)]}


@router.post("/games")
def v1_game_save(body: GameIn, ctx: Ctx = Depends(device)):
    check = rules.validate(body.rule)
    if not check["ok"]:
        raise ApiError(400, "INVALID_RULE", "이 규칙은 저장할 수 없어요. 다시 만들어 줘요.", errors=check["errors"])
    if body.profile_id is not None:
        _profile_or_404(ctx, body.profile_id)
    h = rule_hash(body.rule)
    with ctx.repo.tx():
        cur = ctx.repo.get_game_by_hash(ctx.device_id, h)
        if cur:
            if cur["deleted_at"]:
                ctx.repo.update_game(ctx.device_id, cur["id"], {"deleted_at": None})
            g, status = ctx.repo.get_game(ctx.device_id, cur["id"]), 200
        else:
            gid = new_id()
            ctx.repo.insert_game({
                "id": gid, "device_id": ctx.device_id, "rule_json": json.dumps(body.rule, ensure_ascii=False),
                "rule_hash": h, "title": body.rule["title"], "game_type": body.rule["game_type"],
                "request_text": body.request_text, "source": body.source, "favorite": 0,
                "created_by_profile": body.profile_id, "created_at": now_s(), "deleted_at": None})
            g, status = ctx.repo.get_game(ctx.device_id, gid), 201
    return JSONResponse({"ok": True, "created": status == 201, "game": _game_out(g)}, status_code=status)


@router.patch("/games/{game_id}")
def v1_game_patch(game_id: str, body: GamePatch, ctx: Ctx = Depends(device)):
    _game_or_404(ctx, game_id)
    fields: dict = {}
    if body.title is not None:
        t = " ".join(body.title.split())
        if not t:
            raise ApiError(400, "TITLE_EMPTY", "게임 이름을 적어 줘요.")
        if len(t) > 30:
            raise ApiError(400, "TITLE_TOO_LONG", "게임 이름은 30글자까지 돼요.")
        fields["title"] = t
    if body.favorite is not None:
        fields["favorite"] = 1 if body.favorite else 0
    ctx.repo.update_game(ctx.device_id, game_id, fields)
    return {"ok": True, "game": _game_out(_game_or_404(ctx, game_id))}


@router.delete("/games/{game_id}")
def v1_game_delete(game_id: str, ctx: Ctx = Depends(device)):
    _game_or_404(ctx, game_id)
    ctx.repo.update_game(ctx.device_id, game_id, {"deleted_at": now_s()})
    return {"ok": True, "deleted": game_id}


# ---------------------------------------------------------------- AI rules
class GenerateV1(BaseModel):
    request: str = Field(..., max_length=500, description="아이가 한 말")
    players: int = Field(1, ge=1, le=4)
    balls: int = Field(1, ge=1, le=2)
    has_camera: bool = True
    profile_ids: list[str] = Field(default_factory=list, max_length=4)


class EditV1(BaseModel):
    rule: dict
    request: str = Field(..., min_length=1, max_length=500)
    has_camera: bool = True
    profile_id: str | None = Field(None, max_length=64)


def _first_profile(ctx: Ctx, ids: list[str]) -> str | None:
    for pid in ids:
        if ctx.repo.get_profile(ctx.device_id, pid):
            return pid
    return None


def generate_with_quota(ctx: Ctx, request: str, players: int, balls: int, has_camera: bool,
                        profile_id: str | None = None) -> dict:
    """Every endpoint that makes a rule goes through here: over the daily limit -> offline rule, no Claude call."""
    generate.reset_usage()
    t0 = time.perf_counter()
    if quota(ctx)["quota_left"] <= 0:
        out, logged = generate.offline_rule(request, players, balls, has_camera, "quota"), "quota"
        out["quota_exceeded"] = True
    else:
        out = generate.generate(request, players, balls, has_camera)
        logged = out.get("source")
    _log_ai(ctx, "generate", request, out, logged, (time.perf_counter() - t0) * 1000, profile_id)
    out["quota_left"] = quota(ctx)["quota_left"]
    return out


def edit_with_quota(ctx: Ctx, rule: dict, request: str, has_camera: bool, profile_id: str | None = None) -> dict:
    """Same as generate_with_quota for edits; `rule` must already be validated."""
    generate.reset_usage()
    t0 = time.perf_counter()
    if quota(ctx)["quota_left"] <= 0:
        out, logged = edit.offline_edit(rule, request, has_camera, "quota"), "quota"
        out["quota_exceeded"] = True
    else:
        out = edit.edit(rule, request, has_camera)
        logged = out.get("source")
    _log_ai(ctx, "edit", request, out, logged, (time.perf_counter() - t0) * 1000, profile_id)
    out["quota_left"] = quota(ctx)["quota_left"]
    return out


@router.post("/rules/generate")
def v1_generate(req: GenerateV1, ctx: Ctx = Depends(device)):
    # only the words and the counts go to the AI; nicknames never do (backend.md §5-5)
    out = generate_with_quota(ctx, req.request, req.players, req.balls, req.has_camera,
                              _first_profile(ctx, req.profile_ids))
    log.info("v1 generate device=%s source=%s game=%s left=%d", ctx.device_id[:8], out["source"],
             out["rule"]["game_type"], out["quota_left"])
    return out


@router.post("/rules/edit")
def v1_edit(req: EditV1, ctx: Ctx = Depends(device)):
    check = rules.validate(req.rule)
    if not check["ok"]:
        raise ApiError(400, "INVALID_RULE", "고칠 규칙이 올바르지 않아요. 게임을 다시 골라 줘요.", errors=check["errors"])
    return edit_with_quota(ctx, req.rule, req.request, req.has_camera,
                           _first_profile(ctx, [req.profile_id] if req.profile_id else []))


# ---------------------------------------------------------------- talking with the ball
class ChatLine(BaseModel):
    who: Literal["child", "ball"]
    text: str = Field(..., max_length=300)


class ChatV1(BaseModel):
    lines: list[ChatLine] = Field(..., min_length=1, max_length=24, description="오래된 말부터, 마지막은 아이 말")
    battery: int | None = Field(None, ge=0, le=100)
    charging: bool | None = None


@router.post("/chat")
def v1_chat(req: ChatV1, ctx: Ctx = Depends(device)):
    """One answer from the ball. What the child said is neither stored nor logged, only counts and timing."""
    lines = [ln.model_dump() for ln in req.lines]
    if lines[-1]["who"] != "child" or not lines[-1]["text"].strip():
        raise ApiError(400, "NO_CHILD_LINE", "무슨 말인지 못 들었어. 다시 말해 줄래?")
    generate.reset_usage()
    t0 = time.perf_counter()
    if chat_left(ctx) <= 0:
        out = chat.offline_chat(lines[-1]["text"], "quota")
    else:
        out = chat.chat(lines, req.battery, req.charging)
    ms = (time.perf_counter() - t0) * 1000
    _log_ai(ctx, "chat", None, {}, out["source"], ms, None)
    out["chat_left"] = chat_left(ctx)
    log.info("v1 chat device=%s source=%s action=%s left=%d %.0fms", ctx.device_id[:8], out["source"],
             out["action"], out["chat_left"], ms)
    return out


@router.post("/rules/validate")
def v1_validate(body: dict = Body(...), has_camera: bool | None = Query(None), ctx: Ctx = Depends(device)):
    rule = body
    if "rule" in body and "schema" not in body:
        rule = body["rule"]
        if has_camera is None and isinstance(body.get("has_camera"), bool):
            has_camera = body["has_camera"]
    return rules.validate(rule, has_camera=has_camera)


# ---------------------------------------------------------------- mats + vision
@router.get("/mats")
def v1_mats():
    return {"ok": True, "mats": [{"id": m, "json": f"/v1/mats/{m}.json", "pdf": f"/v1/mats/{m}.pdf"}
                                 for m in mats.list_mats()]}


@router.get("/mats/{name}")
def v1_mat(name: str):
    stem, _, ext = name.rpartition(".")
    if not stem or stem not in mats.list_mats() or ext not in ("json", "pdf"):
        raise ApiError(404, "UNKNOWN_MAT", "그런 매트는 없어요.", mats=mats.list_mats())
    mat = mats.get_mat(stem)
    if ext == "json":
        return mat
    return Response(mats.build_pdf(mat), media_type="application/pdf",
                    headers={"Content-Disposition": f'inline; filename="smartball-mat-{stem}.pdf"'})


def _check_frame(mat: str, ball: str) -> str:
    if mat not in mats.list_mats():
        raise ApiError(400, "UNKNOWN_MAT", "매트 이름이 맞지 않아요.", mats=mats.list_mats())
    ball = (ball or "A").upper()
    if ball not in ("A", "B"):
        raise ApiError(400, "BAD_BALL", "공은 A 또는 B예요.")
    return ball


@router.post("/vision/judge")
async def v1_judge(image: UploadFile = File(...), mat: str = Form(...), ball: str = Form("A"),
                   debug: bool = Query(False), ctx: Ctx = Depends(device)):
    ball = _check_frame(mat, ball)
    data = await image.read()
    if not data:
        raise ApiError(400, "EMPTY_IMAGE", "사진이 비어 있어요. 다시 찍어 줘!")
    if len(data) > MAX_IMAGE_BYTES:
        raise ApiError(413, "IMAGE_TOO_LARGE", "사진이 너무 커요.")
    t0 = time.perf_counter()
    res = await run_in_threadpool(vision.judge, data, mat, ball)
    out = res.to_api()
    if debug:
        out["debug"] = res.debug | {"ms": round((time.perf_counter() - t0) * 1000)}
    return out


_tracking: set[str] = set()
_tracking_lock = threading.Lock()


@router.post("/vision/track")
async def v1_track(image: UploadFile = File(...), mat: str = Form(...), ball: str = Form("A"),
                   ctx: Ctx = Depends(device)):
    """One stream per device: a second frame while one is still running gets 429 TRACK_BUSY."""
    ball = _check_frame(mat, ball)
    data = await image.read()
    if not data:
        raise ApiError(400, "EMPTY_IMAGE", "사진이 비어 있어요. 다시 보내 줘!")
    if len(data) > MAX_TRACK_BYTES:
        raise ApiError(413, "IMAGE_TOO_LARGE", "사진이 너무 커요. 긴 변 640px로 줄여서 보내 줘!")
    with _tracking_lock:
        if ctx.device_id in _tracking:
            raise ApiError(429, "TRACK_BUSY", "앞 사진을 아직 보고 있어요. 끝나면 다음 장을 보내 줘요.")
        _tracking.add(ctx.device_id)
    try:
        res = await run_in_threadpool(vision.track, data, mat, ball)
    finally:
        with _tracking_lock:
            _tracking.discard(ctx.device_id)
    return res.to_api()


# ---------------------------------------------------------------- sessions
class MetricIn(BaseModel):
    key: str = Field(..., pattern=r"^[a-z][a-z0-9_]{0,39}$")
    value: float
    unit: str | None = Field(None, max_length=10)
    higher_is_better: bool | None = None


class PlayerIn(BaseModel):
    slot: int = Field(..., ge=1, le=4)
    profile_id: str | None = Field(None, max_length=64)
    name: str | None = Field(None, max_length=20)
    score: float | None = None
    result: Literal["WIN", "LOSE", "DRAW", "NONE"] = "NONE"
    metric: MetricIn | None = None


class SessionIn(BaseModel):
    id: str = Field(..., pattern=ID_RE)
    game_ref: str | None = Field(None, max_length=100)
    title: str | None = Field(None, max_length=60)
    game_type: Literal[tuple(rules.GAME_TYPES)]  # type: ignore[valid-type]
    mode: Literal["SENSOR", "VISION"] | None = None
    rounds: int | None = Field(None, ge=1, le=20)
    started_at: str | None = None
    ended_at: str | None = None
    ball_ids: list[str] = Field(default_factory=list, max_length=4)
    app_version: str | None = Field(None, max_length=20)
    players: list[PlayerIn] = Field(..., min_length=1, max_length=4)


def _time(s: str | None, field: str) -> str | None:
    if not s:
        return None
    try:
        return fmt(parse(s))
    except ValueError:
        raise ApiError(400, "BAD_TIME", f"시간 모양이 맞지 않아요 ({field}).") from None


def _player_out(p: dict) -> dict:
    metric = None
    if p["metric_key"] is not None:
        metric = {"key": p["metric_key"], "value": num(p["metric_value"]), "unit": p["metric_unit"],
                  "higher_is_better": bool(p["higher_is_better"])}
    return {"slot": p["slot"], "profile_id": p["profile_id"], "name": p.get("nickname") or p["name"],
            "score": num(p["score"]), "result": p["result"], "metric": metric,
            "new_best": bool(p["new_best"]), "previous_best": num(p["previous_best"])}


def _session_out(s: dict) -> dict:
    return {"id": s["id"], "game_ref": s["game_ref"], "title": s["title"], "game_type": s["game_type"],
            "mode": s["mode"], "rounds": s["rounds"], "started_at": s["started_at"], "ended_at": s["ended_at"],
            "played_at": s["played_at"], "ball_ids": json.loads(s["ball_ids"] or "[]"),
            "app_version": s["app_version"], "players": [_player_out(p) for p in s["players"]]}


def _session_answer(s: dict, duplicate: bool) -> dict:
    return {"ok": True, "id": s["id"], "duplicate": duplicate,
            "players": [{"slot": p["slot"], "new_best": bool(p["new_best"]), "previous_best": num(p["previous_best"])}
                        for p in s["players"]]}


@router.post("/sessions")
def v1_session_save(body: SessionIn, ctx: Ctx = Depends(device)):
    slots = [p.slot for p in body.players]
    if len(set(slots)) != len(slots):
        raise ApiError(400, "DUPLICATE_SLOT", "같은 자리(slot)가 두 번 나왔어요.")
    started, ended = _time(body.started_at, "started_at"), _time(body.ended_at, "ended_at")
    now = now_s()
    played = ended or started or now
    repo = ctx.repo
    with repo.tx():
        old = repo.get_session(body.id)
        if old:
            if old["device_id"] != ctx.device_id:
                raise ApiError(409, "SESSION_ID_TAKEN", "이 판 번호는 이미 쓰였어요. 앱을 업데이트해 줘요.")
            return _session_answer(old, duplicate=True)
        players = []
        for p in sorted(body.players, key=lambda x: x.slot):
            # a profile from another phone (or a deleted one) is stored as a guest: no link, no best
            prof = repo.get_profile(ctx.device_id, p.profile_id) if p.profile_id else None
            row = {"slot": p.slot, "profile_id": prof["id"] if prof else None,
                   "name": prof["nickname"] if prof else p.name, "score": p.score, "result": p.result,
                   "metric_key": None, "metric_value": None, "metric_unit": None, "higher_is_better": None,
                   "new_best": 0, "previous_best": None}
            m = p.metric
            if m is not None:
                hib = m.higher_is_better if m.higher_is_better is not None else m.key not in LOWER_IS_BETTER
                row.update(metric_key=m.key, metric_value=m.value, metric_unit=m.unit, higher_is_better=int(hib))
                if prof:
                    best = repo.get_best(prof["id"], body.game_type, m.key)
                    prev = best["value"] if best else None
                    better = prev is None or (m.value > prev if hib else m.value < prev)
                    row["previous_best"] = prev
                    if better:
                        row["new_best"] = 1
                        repo.upsert_best({"profile_id": prof["id"], "game_type": body.game_type, "metric_key": m.key,
                                          "value": m.value, "unit": m.unit, "higher_is_better": int(hib),
                                          "session_id": body.id, "at": played})
            players.append(row)
        repo.insert_session({
            "id": body.id, "device_id": ctx.device_id, "game_ref": body.game_ref, "title": body.title,
            "game_type": body.game_type, "mode": body.mode or rules.mode_for(body.game_type),
            "rounds": body.rounds, "started_at": started, "ended_at": ended, "played_at": played,
            "ball_ids": json.dumps(body.ball_ids), "app_version": body.app_version, "created_at": now}, players)
        saved = repo.get_session(body.id)
    return _session_answer(saved, duplicate=False)


@router.get("/sessions")
def v1_sessions(before: str | None = Query(None), limit: int = Query(20, ge=1, le=100),
                profile_id: str | None = Query(None), ctx: Ctx = Depends(device)):
    if profile_id:
        _profile_or_404(ctx, profile_id)
    rows = ctx.repo.list_sessions(ctx.device_id, before=_time(before, "before"), profile_id=profile_id, limit=limit)
    return {"ok": True, "sessions": [_session_out(s) for s in rows],
            "next_before": rows[-1]["played_at"] if len(rows) == limit else None}


# ---------------------------------------------------------------- records
def _board(rows: list[dict]) -> list[dict]:
    """This week's leader per game among this phone's nicknames (metric best, else wins)."""
    metric: dict[tuple, dict] = {}
    wins: dict[str, dict] = {}
    for r in rows:
        pid = r["profile_id"]
        if r["metric_key"] is not None:
            g = metric.setdefault((r["game_type"], r["metric_key"]),
                                  {"unit": r["metric_unit"], "hib": bool(r["higher_is_better"]), "by": {}})
            cur = g["by"].get(pid)
            v = r["metric_value"]
            if cur is None or (v > cur["value"] if g["hib"] else v < cur["value"]):
                g["by"][pid] = {"profile_id": pid, "nickname": r["nickname"], "value": v}
        elif r["result"] == "WIN":
            g = wins.setdefault(r["game_type"], {})
            e = g.setdefault(pid, {"profile_id": pid, "nickname": r["nickname"], "value": 0})
            e["value"] += 1
    out = []
    for (gt, key), g in metric.items():
        ranking = sorted(g["by"].values(), key=lambda e: (-e["value"] if g["hib"] else e["value"], e["nickname"]))
        ranking = [{**e, "value": num(e["value"])} for e in ranking]
        out.append({"game_type": gt, "by": "metric", "metric_key": key, "unit": g["unit"],
                    "higher_is_better": g["hib"], "leader": ranking[0], "ranking": ranking})
    for gt, g in wins.items():
        ranking = sorted(g.values(), key=lambda e: (-e["value"], e["nickname"]))
        out.append({"game_type": gt, "by": "wins", "metric_key": None, "unit": "승",
                    "higher_is_better": True, "leader": ranking[0], "ranking": ranking})
    order = {gt: i for i, gt in enumerate(rules.GAME_TYPES)}
    return sorted(out, key=lambda b: (order.get(b["game_type"], 99), b["metric_key"] or ""))


@router.get("/records")
def v1_records(profile_id: str | None = Query(None), ctx: Ctx = Depends(device)):
    if profile_id:
        _profile_or_404(ctx, profile_id)
    repo, now = ctx.repo, utcnow()
    day, start, end = today_range(now)
    today = repo.list_sessions(ctx.device_id, start=start, end=end, profile_id=profile_id, limit=1000)
    mine = [p for s in today for p in s["players"] if profile_id is None or p["profile_id"] == profile_id]
    bests = [{"profile_id": b["profile_id"], "nickname": b["nickname"], "game_type": b["game_type"],
              "metric_key": b["metric_key"], "value": num(b["value"]), "unit": b["unit"],
              "higher_is_better": bool(b["higher_is_better"]), "session_id": b["session_id"], "at": b["at"]}
             for b in repo.list_bests(ctx.device_id, profile_id)]
    recent = repo.list_sessions(ctx.device_id, profile_id=profile_id, limit=10)
    week, wstart, wend = week_range(now)
    return {"ok": True,
            "today": {"date": day, "games": len(today), "wins": sum(p["result"] == "WIN" for p in mine),
                      "new_bests": sum(bool(p["new_best"]) for p in mine),
                      "sessions": [_session_out(s) for s in today]},
            "bests": bests,
            "recent": [_session_out(s) for s in recent],
            "board": {"week_start": week, "games": _board(repo.player_rows(ctx.device_id, wstart, wend))}}
