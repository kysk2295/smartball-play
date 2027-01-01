"""Time helpers. Stored times are UTC ISO strings with a fixed shape so they sort as text;
"today" and "this week" are Asia/Seoul (backend.md §4)."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo

from .config import LOCAL_TZ

TZ = ZoneInfo(LOCAL_TZ)
FMT = "%Y-%m-%dT%H:%M:%S.%fZ"


def utcnow() -> datetime:
    """Tests monkeypatch this."""
    return datetime.now(timezone.utc)


def fmt(dt: datetime) -> str:
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc).strftime(FMT)


def now_s() -> str:
    return fmt(utcnow())


def parse(s: str) -> datetime:
    """ISO-8601 from the app ('Z' or offset; naive = UTC). Raises ValueError."""
    s = s.strip()
    if s.endswith(("Z", "z")):
        s = s[:-1] + "+00:00"
    dt = datetime.fromisoformat(s)
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def local_day_start(now: datetime | None = None) -> datetime:
    """Start of today in Asia/Seoul, as an aware datetime."""
    loc = (now or utcnow()).astimezone(TZ)
    return loc.replace(hour=0, minute=0, second=0, microsecond=0)


def today_range(now: datetime | None = None) -> tuple[str, str, str]:
    """(local date 'YYYY-MM-DD', start UTC string, end UTC string) for today in Asia/Seoul."""
    start = local_day_start(now)
    return start.date().isoformat(), fmt(start), fmt(start + timedelta(days=1))


def week_range(now: datetime | None = None) -> tuple[str, str, str]:
    """This week (Monday 00:00 Asia/Seoul) -> (monday date, start UTC string, end UTC string)."""
    day = local_day_start(now)
    start = day - timedelta(days=day.weekday())
    return start.date().isoformat(), fmt(start), fmt(start + timedelta(days=7))
