"""Paths and environment settings."""
import os
from pathlib import Path

SERVER_DIR = Path(__file__).resolve().parent.parent
MATS_DIR = SERVER_DIR / "mats"
MATS_OUT_DIR = MATS_DIR / "out"
SPEC_DIR = Path(os.environ.get("SMARTBALL_SPEC_DIR", SERVER_DIR.parent / "docs" / "spec"))
SCHEMA_PATH = SPEC_DIR / "rule.schema.json"
GAMES_DIR = SPEC_DIR / "games"

# Claude model for /rules/generate
MODEL = os.environ.get("SMARTBALL_MODEL", "claude-opus-5-5")
LLM_TIMEOUT_S = float(os.environ.get("SMARTBALL_LLM_TIMEOUT", "40"))


def offline_forced() -> bool:
    """SMARTBALL_OFFLINE=1 skips the LLM entirely (demo safety / tests)."""
    return os.environ.get("SMARTBALL_OFFLINE", "").strip().lower() in ("1", "true", "yes")

# Ball geometry (H0.8: 100 mm sphere). Used for blob size and camera-tilt (parallax) correction.
BALL_DIAMETER_MM = float(os.environ.get("SMARTBALL_BALL_DIAMETER_MM", "100"))


# ---------------------------------------------------------------- /v1 backend (docs/spec/backend.md)
def db_path() -> Path:
    """SQLite file (local mode). Tests point SMARTBALL_DB at a temp file."""
    return Path(os.environ.get("SMARTBALL_DB", SERVER_DIR / "data" / "smartball.db"))


def database_url() -> str | None:
    """Postgres URL (Railway sets DATABASE_URL). When empty the server uses the SQLite file."""
    return os.environ.get("DATABASE_URL", "").strip() or None


def _int_env(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, default))
    except ValueError:
        return default


def ai_daily_limit() -> int:
    """AI generate+edit calls per device per day (Asia/Seoul). Over it -> offline rule, quota_left 0."""
    return _int_env("SMARTBALL_AI_DAILY_LIMIT", 50)


def chat_daily_limit() -> int:
    """Times the ball answers with AI per device per day. Counted apart from games, so chatting never uses them up."""
    return _int_env("SMARTBALL_CHAT_DAILY_LIMIT", 100)


def ai_server_daily_limit() -> int:
    """All devices together per day, games and chat (cost cap, backend.md §7)."""
    return _int_env("SMARTBALL_AI_SERVER_DAILY_LIMIT", 2000)


AI_TEXT_KEEP_DAYS = 30          # ai_request.request_text is cleared after this
MAX_PROFILES = 6                # nicknames per phone
LOCAL_TZ = "Asia/Seoul"         # "today" / "this week"


def app_config() -> dict:
    """GET /v1/app-config. Feature flags via env: SMARTBALL_FEATURE_AR=0 turns AR mat games off."""
    def flag(name: str) -> bool:
        return os.environ.get(name, "1").strip().lower() not in ("0", "false", "no")
    notice = os.environ.get("SMARTBALL_NOTICE", "").strip()
    return {"min_app_version": os.environ.get("SMARTBALL_MIN_APP_VERSION", "0.0.0"),
            "features": {"ar": flag("SMARTBALL_FEATURE_AR"), "ai": flag("SMARTBALL_FEATURE_AI")},
            "notices": [notice] if notice else []}
