"""FastAPI app. Run:  uvicorn app.main:app --host 0.0.0.0 --port 8000"""
from __future__ import annotations

import logging
import time
from contextlib import asynccontextmanager

from fastapi import Body, FastAPI, File, Form, HTTPException, Query, Request, UploadFile
from fastapi.encoders import jsonable_encoder
from fastapi.exception_handlers import http_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, Response
from pydantic import BaseModel, Field
from starlette.exceptions import HTTPException as StarletteHTTPException

from . import __version__, api_v1, mats, rules, vision
from .config import MODEL, offline_forced
from .repo import get_repo

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
log = logging.getLogger("smartball")


@asynccontextmanager
async def lifespan(_: FastAPI):
    """Creates/migrates server/data/smartball.db (SMARTBALL_DB), seeds the catalog, clears old AI texts."""
    get_repo()
    yield


app = FastAPI(title="SmartBall Play server", version=__version__, lifespan=lifespan)
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"],
                   expose_headers=["ETag"])
app.include_router(api_v1.router)

MAX_IMAGE_BYTES = 20 * 1024 * 1024
MAX_TRACK_BYTES = 4 * 1024 * 1024


def api_error(status: int, code: str, hint: str, **extra) -> JSONResponse:
    """backend.md §1 error shape: {"ok": false, "error": <code>, "hint": <Korean for the child/parent>}."""
    return JSONResponse({"ok": False, "error": code, "hint": hint, **extra}, status_code=status)


@app.exception_handler(RequestValidationError)
async def invalid_input(_: Request, exc: RequestValidationError):
    # keeps FastAPI's "detail" list (old clients) and adds the §1 error shape
    errs = jsonable_encoder(exc.errors())
    where = ".".join(str(p) for p in errs[0].get("loc", [])[1:]) if errs else ""
    return api_error(422, "INVALID_INPUT", f"보낸 값이 맞지 않아요{f' ({where})' if where else ''}.", detail=errs)


@app.exception_handler(api_v1.ApiError)
async def v1_error(_: Request, exc: api_v1.ApiError):
    return api_v1.error_response(exc)


_HTTP_CODES = {404: ("NOT_FOUND", "그런 주소는 없어요."), 405: ("METHOD_NOT_ALLOWED", "이 주소는 그렇게 부를 수 없어요.")}


@app.exception_handler(StarletteHTTPException)
async def http_error(request: Request, exc: StarletteHTTPException):
    # /v1 always answers in the {"ok": false, "error", "hint"} shape; old endpoints keep {"detail"}
    if request.url.path.startswith("/v1"):
        code, hint = _HTTP_CODES.get(exc.status_code, (f"HTTP_{exc.status_code}", "요청을 처리하지 못했어요."))
        return api_error(exc.status_code, code, hint)
    return await http_exception_handler(request, exc)


@app.get("/health")
def health():
    return {"ok": True, "version": __version__, "mats": mats.list_mats(), "games": len(rules.all_examples()),
            "model": MODEL, "llm": "offline (forced)" if offline_forced() else "auto"}


# ---------------------------------------------------------------- mats
@app.get("/mats")
def list_mats():
    return {"mats": [{"id": m, "json": f"/mats/{m}.json", "pdf": f"/mats/{m}.pdf"} for m in mats.list_mats()]}


@app.get("/mats/{name}")
def get_mat(name: str):
    stem, _, ext = name.rpartition(".")
    if not stem or stem not in mats.list_mats() or ext not in ("json", "pdf"):
        raise HTTPException(404, f"unknown mat file {name!r}; try one of {mats.list_mats()} with .json or .pdf")
    mat = mats.get_mat(stem)
    if ext == "json":
        return mat
    return Response(mats.build_pdf(mat), media_type="application/pdf",
                    headers={"Content-Disposition": f'inline; filename="smartball-mat-{stem}.pdf"'})


# ---------------------------------------------------------------- vision
@app.post("/vision/judge")
async def vision_judge(image: UploadFile = File(...), mat: str = Form(...), ball: str = Form("A"),
                       debug: bool = Query(False)):
    if mat not in mats.list_mats():
        raise HTTPException(400, f"unknown mat {mat!r}; one of {mats.list_mats()}")
    ball = (ball or "A").upper()
    if ball not in ("A", "B"):
        raise HTTPException(400, "ball must be A or B")
    data = await image.read()
    if not data:
        raise HTTPException(400, "empty image")
    if len(data) > MAX_IMAGE_BYTES:
        raise HTTPException(413, "image too large")
    t0 = time.perf_counter()
    res = vision.judge(data, mat, ball)
    out = res.to_api()
    ms = (time.perf_counter() - t0) * 1000
    log.info("judge mat=%s ball=%s ok=%s zone=%s retake=%s %.0fms %s", mat, ball, res.ok, res.zone, res.retake,
             ms, res.debug)
    if debug:
        out["debug"] = res.debug | {"ms": round(ms)}
    return out


@app.post("/vision/track")
async def vision_track(image: UploadFile = File(...), mat: str = Form(...), ball: str = Form("A")):
    """Spec §3-3b: live AR frame (long side <= 640 px) -> H (mat mm -> sent-image px) + ball or null."""
    if mat not in mats.list_mats():
        return api_error(400, "UNKNOWN_MAT", "매트 이름이 맞지 않아요.", mats=mats.list_mats())
    ball = (ball or "A").upper()
    if ball not in ("A", "B"):
        return api_error(400, "BAD_BALL", "공은 A 또는 B예요.")
    data = await image.read()
    if not data:
        return api_error(400, "EMPTY_IMAGE", "사진이 비어 있어요. 다시 보내 줘!")
    if len(data) > MAX_TRACK_BYTES:
        return api_error(413, "IMAGE_TOO_LARGE", "사진이 너무 커요. 긴 변 640px로 줄여서 보내 줘!")
    return vision.track(data, mat, ball).to_api()


# ---------------------------------------------------------------- rules
@app.get("/games")
def games():
    return rules.all_examples()


@app.post("/rules/validate")
def rules_validate(body: dict = Body(...), has_camera: bool | None = Query(None)):
    """Body: a rule object, or {"rule": {...}, "has_camera": false}."""
    rule = body
    if "rule" in body and "schema" not in body:
        rule = body["rule"]
        if has_camera is None and isinstance(body.get("has_camera"), bool):
            has_camera = body["has_camera"]
    return rules.validate(rule, has_camera=has_camera)


class GenerateRequest(BaseModel):
    request: str = Field(..., max_length=500, description="아이가 한 말")
    players: int = Field(1, ge=1, le=4)
    balls: int = Field(1, ge=1, le=2)
    has_camera: bool = True


@app.post("/rules/generate")
def rules_generate(req: GenerateRequest):
    # no device id here: all callers share one daily limit, so this public URL can't run up the API bill
    out = api_v1.generate_with_quota(api_v1.legacy_ctx(), req.request, req.players, req.balls, req.has_camera)
    log.info("generate source=%s game=%s request=%r", out.get("source"), out["rule"]["game_type"], req.request)
    return out


class EditRequest(BaseModel):
    rule: dict = Field(..., description="지금 규칙 (smartball.rule/1)")
    request: str = Field(..., min_length=1, max_length=500, description="고치기 요청 (아이·부모가 한 말)")
    has_camera: bool = True


@app.post("/rules/edit")
def rules_edit(req: EditRequest):
    """backend.md §2-2: {rule, request, has_camera} -> {rule, explain, changes, source}."""
    check = rules.validate(req.rule)
    if not check["ok"]:
        return api_error(400, "INVALID_RULE", "고칠 규칙이 올바르지 않아요. 게임을 다시 골라 줘요.",
                         errors=check["errors"])
    out = api_v1.edit_with_quota(api_v1.legacy_ctx(), req.rule, req.request, req.has_camera)
    log.info("edit source=%s game=%s changes=%d request=%r", out["source"], out["rule"]["game_type"],
             len(out["changes"]), req.request)
    return out


@app.exception_handler(Exception)
async def unhandled(_, exc: Exception):
    log.exception("unhandled error")
    return api_error(500, type(exc).__name__, "서버에 문제가 생겼어요. 잠시 뒤에 다시 해 줘요.")
