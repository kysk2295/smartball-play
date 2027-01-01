"""Rule JSON (smartball.rule/1): schema + semantic validation, example games."""
from __future__ import annotations

import copy
import json
from functools import lru_cache

from jsonschema import Draft202012Validator

from .config import GAMES_DIR, SCHEMA_PATH

GAME_TYPES = ["SHAKE_COUNT", "BOMB_PASS", "FREEZE", "SPIN_TOP", "EGG_DELIVERY",
              "TARGET_ROLL", "CURLING", "COLOR_CALL", "BINGO", "GOAL"]
VISION_TYPES = {"TARGET_ROLL", "CURLING", "COLOR_CALL", "BINGO", "GOAL"}
GAME_MAT = {"TARGET_ROLL": "target_rings", "CURLING": "target_rings", "COLOR_CALL": "color_grid",
            "BINGO": "grid_3x3", "GOAL": "goal"}
# example file for each game type (docs/spec/games/*.json)
EXAMPLE_FILE = {"SHAKE_COUNT": "shake-10s", "BOMB_PASS": "bomb-pass", "FREEZE": "freeze",
                "SPIN_TOP": "spin-top", "EGG_DELIVERY": "egg-delivery", "TARGET_ROLL": "target-roll",
                "CURLING": "curling", "COLOR_CALL": "color-call", "BINGO": "bingo", "GOAL": "goal"}


def mode_for(game_type: str) -> str:
    return "VISION" if game_type in VISION_TYPES else "SENSOR"


@lru_cache(maxsize=1)
def schema() -> dict:
    with SCHEMA_PATH.open(encoding="utf-8") as f:
        return json.load(f)


@lru_cache(maxsize=1)
def _validator() -> Draft202012Validator:
    s = schema()
    Draft202012Validator.check_schema(s)
    return Draft202012Validator(s)


@lru_cache(maxsize=None)
def _example(game_type: str) -> dict:
    with (GAMES_DIR / f"{EXAMPLE_FILE[game_type]}.json").open(encoding="utf-8") as f:
        return json.load(f)


def example(game_type: str) -> dict:
    return copy.deepcopy(_example(game_type))


def all_examples() -> dict[str, dict]:
    out = {}
    for p in sorted(GAMES_DIR.glob("*.json")):
        with p.open(encoding="utf-8") as f:
            out[p.stem] = json.load(f)
    return out


def _path(err) -> str:
    return "/" + "/".join(str(p) for p in err.absolute_path)


def validate(rule, has_camera: bool | None = None) -> dict:
    """Returns {"ok": bool, "errors": [{"path","message"}], "warnings": [...]}."""
    errors: list[dict] = []
    warnings: list[dict] = []
    if not isinstance(rule, dict):
        return {"ok": False, "errors": [{"path": "/", "message": "rule must be a JSON object"}], "warnings": []}
    for e in sorted(_validator().iter_errors(rule), key=lambda e: list(e.absolute_path)):
        errors.append({"path": _path(e), "message": e.message})

    gt = rule.get("game_type")
    mode = rule.get("mode")
    players = rule.get("players") if isinstance(rule.get("players"), dict) else {}
    params = rule.get("params") if isinstance(rule.get("params"), dict) else {}
    balls, turns, count = players.get("balls"), players.get("turns"), players.get("count")

    def sem(path, msg):
        errors.append({"path": path, "message": msg, "semantic": True})

    if gt in GAME_TYPES and mode in ("SENSOR", "VISION") and mode != mode_for(gt):
        sem("/mode", f"{gt} must use mode {mode_for(gt)}")
    if gt == "BOMB_PASS":
        lo, hi = params.get("fuse_min_s"), params.get("fuse_max_s")
        if isinstance(lo, int) and isinstance(hi, int) and lo > hi:
            sem("/params", "fuse_min_s must be <= fuse_max_s")
    if mode == "VISION":
        if balls != 1:
            sem("/players/balls", "VISION games use exactly 1 ball")
        if turns != "ALTERNATE":
            sem("/players/turns", "VISION games must use ALTERNATE turns")
        if gt in GAME_MAT and params.get("mat") not in (None, GAME_MAT[gt]):
            sem("/params/mat", f"{gt} must use mat {GAME_MAT[gt]}")
    if turns == "SIMULTANEOUS" and balls != 2:
        sem("/players/turns", "SIMULTANEOUS turns need 2 balls")
    if has_camera is False and mode == "VISION":
        sem("/mode", "no camera: VISION games are not allowed")
    if turns == "ALTERNATE" and balls == 2:
        warnings.append({"path": "/players", "message": "ALTERNATE with 2 balls: the spec describes ALTERNATE as one shared ball"})
    if isinstance(count, int) and isinstance(balls, int) and balls > count:
        warnings.append({"path": "/players", "message": "more balls than players"})
    return {"ok": not errors, "errors": errors, "warnings": warnings}
