"""Storage layer (backend.md §10): one interface, SQLite locally and in tests, Postgres on Railway.

The API code only calls `Repo` methods; every method that touches device data takes the
`device_id` and filters by it, so one phone can never read or change another phone's rows.
SQL lives only inside `SqliteRepo`; `PostgresRepo` reuses it and swaps only the connection layer
(the SQL is written to run on both). The schema comes from numbered files in app/migrations/.
"""
from __future__ import annotations

import json
import logging
import re
import sqlite3
import threading
from abc import ABC, abstractmethod
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Iterator

from . import config
from .timeutil import now_s

log = logging.getLogger("smartball.repo")

MIGRATIONS_DIR = Path(__file__).resolve().parent / "migrations"


class Repo(ABC):
    """Storage interface. Rows are plain dicts; times are UTC ISO strings (timeutil.fmt)."""

    @abstractmethod
    def tx(self) -> Any:
        """Context manager: everything inside is one transaction (nestable)."""

    @abstractmethod
    def ping(self) -> bool: ...

    # owner
    @abstractmethod
    def touch_owner(self, device_id: str, now: str) -> dict: ...

    # profiles
    @abstractmethod
    def list_profiles(self, device_id: str) -> list[dict]: ...
    @abstractmethod
    def get_profile(self, device_id: str, profile_id: str) -> dict | None: ...
    @abstractmethod
    def nickname_taken(self, device_id: str, nickname: str, exclude_id: str | None = None) -> bool: ...
    @abstractmethod
    def insert_profile(self, row: dict) -> None: ...
    @abstractmethod
    def update_profile(self, device_id: str, profile_id: str, fields: dict) -> None: ...
    @abstractmethod
    def delete_profile(self, device_id: str, profile_id: str, now: str) -> None:
        """Soft-delete the nickname and hard-delete its records (bests, session slots, empty sessions)."""

    # balls
    @abstractmethod
    def list_balls(self, device_id: str) -> list[dict]: ...
    @abstractmethod
    def upsert_ball(self, device_id: str, chip_id: str, new_id: str, fields: dict, now: str) -> tuple[dict, bool]: ...
    @abstractmethod
    def delete_ball(self, device_id: str, ball_id: str) -> bool: ...

    # catalog
    @abstractmethod
    def seed_catalog(self, games: list[dict], now: str) -> None:
        """games: [{id, rule_json, sort}] -> insert new, bump version when the JSON changed."""
    @abstractmethod
    def list_catalog(self) -> list[dict]: ...

    # my games
    @abstractmethod
    def list_games(self, device_id: str) -> list[dict]: ...
    @abstractmethod
    def get_game(self, device_id: str, game_id: str) -> dict | None: ...
    @abstractmethod
    def get_game_by_hash(self, device_id: str, rule_hash: str) -> dict | None:
        """Including soft-deleted rows (so a re-save revives the same id)."""
    @abstractmethod
    def insert_game(self, row: dict) -> None: ...
    @abstractmethod
    def update_game(self, device_id: str, game_id: str, fields: dict) -> None: ...

    # AI usage
    @abstractmethod
    def count_ai(self, since: str, device_id: str | None = None, chat: bool | None = None) -> int:
        """Counted AI requests since `since` (quota-blocked ones excluded); device_id None = all devices;
        chat True = only talking, False = only games, None = both."""
    @abstractmethod
    def insert_ai_request(self, row: dict) -> None: ...
    @abstractmethod
    def purge_ai_texts(self, before: str) -> int: ...

    # sessions / records
    @abstractmethod
    def get_session(self, session_id: str) -> dict | None:
        """By id across devices (the id is global); callers must check device_id."""
    @abstractmethod
    def insert_session(self, row: dict, players: list[dict]) -> None: ...
    @abstractmethod
    def get_best(self, profile_id: str, game_type: str, metric_key: str) -> dict | None: ...
    @abstractmethod
    def upsert_best(self, row: dict) -> None: ...
    @abstractmethod
    def list_sessions(self, device_id: str, *, before: str | None = None, start: str | None = None,
                      end: str | None = None, profile_id: str | None = None, limit: int = 20) -> list[dict]:
        """Newest first, each with "players" (current nickname joined)."""
    @abstractmethod
    def list_bests(self, device_id: str, profile_id: str | None = None) -> list[dict]: ...
    @abstractmethod
    def player_rows(self, device_id: str, start: str, end: str) -> list[dict]:
        """Session players with a live profile in [start, end): for the weekly board."""


# ---------------------------------------------------------------- SQLite
class SqliteRepo(Repo):
    def __init__(self, path: Path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._local = threading.local()
        self._all: list[sqlite3.Connection] = []
        self._lock = threading.Lock()
        self.migrate()

    # ------------------------------------------------ connection / tx
    def _conn(self) -> sqlite3.Connection:
        c = getattr(self._local, "conn", None)
        if c is None:
            c = sqlite3.connect(self.path, isolation_level=None, timeout=10, check_same_thread=False)
            c.row_factory = sqlite3.Row
            c.execute("PRAGMA journal_mode=WAL")
            c.execute("PRAGMA foreign_keys=ON")
            c.execute("PRAGMA busy_timeout=10000")
            self._local.conn = c
            self._local.depth = 0
            with self._lock:
                self._all.append(c)
        return c

    def close(self) -> None:
        with self._lock:
            for c in self._all:
                try:
                    c.close()
                except sqlite3.Error:
                    pass
            self._all.clear()
        self._local = threading.local()

    @contextmanager
    def tx(self) -> Iterator[None]:
        c = self._conn()
        if self._local.depth == 0:
            c.execute("BEGIN IMMEDIATE")
        self._local.depth += 1
        try:
            yield
        except BaseException:
            self._local.depth -= 1
            if self._local.depth == 0:
                c.execute("ROLLBACK")
            raise
        self._local.depth -= 1
        if self._local.depth == 0:
            c.execute("COMMIT")

    def _all_rows(self, sql: str, args: tuple | list = ()) -> list[dict]:
        return [dict(r) for r in self._conn().execute(sql, args).fetchall()]

    def _one(self, sql: str, args: tuple | list = ()) -> dict | None:
        r = self._conn().execute(sql, args).fetchone()
        return dict(r) if r else None

    def _exec(self, sql: str, args: tuple | list = ()) -> int:
        return self._conn().execute(sql, args).rowcount

    def _insert(self, table: str, row: dict) -> None:
        cols = list(row)
        self._exec(f"INSERT INTO {table} ({', '.join(cols)}) VALUES ({', '.join('?' * len(cols))})",
                   [row[k] for k in cols])

    def _set(self, table: str, fields: dict, where: str, args: list) -> int:
        if not fields:
            return 0
        sets = ", ".join(f"{k} = ?" for k in fields)
        return self._exec(f"UPDATE {table} SET {sets} WHERE {where}", list(fields.values()) + args)

    def migrate(self) -> list[str]:
        c = self._conn()
        c.execute("CREATE TABLE IF NOT EXISTS schema_migrations (version TEXT PRIMARY KEY, applied_at TEXT NOT NULL)")
        done = {r["version"] for r in c.execute("SELECT version FROM schema_migrations")}
        applied = []
        for f in sorted(MIGRATIONS_DIR.glob("*.sql")):
            ver = f.stem
            if ver in done:
                continue
            sql = f.read_text(encoding="utf-8")
            c.executescript("BEGIN;\n" + sql + f"\nINSERT INTO schema_migrations VALUES ('{ver}', '{now_s()}');\nCOMMIT;")
            applied.append(ver)
            log.info("migration applied: %s", ver)
        return applied

    def ping(self) -> bool:
        try:
            return self._conn().execute("SELECT 1").fetchone()[0] == 1
        except sqlite3.Error:
            return False

    # ------------------------------------------------ owner
    def touch_owner(self, device_id: str, now: str) -> dict:
        self._exec("INSERT INTO owner (device_id, created_at, last_seen_at) VALUES (?, ?, ?) "
                   "ON CONFLICT (device_id) DO UPDATE SET last_seen_at = excluded.last_seen_at",
                   (device_id, now, now))
        return self._one("SELECT * FROM owner WHERE device_id = ?", (device_id,))

    # ------------------------------------------------ profiles
    def list_profiles(self, device_id):
        return self._all_rows("SELECT * FROM profile WHERE device_id = ? AND deleted_at IS NULL "
                              "ORDER BY created_at, id", (device_id,))

    def get_profile(self, device_id, profile_id):
        return self._one("SELECT * FROM profile WHERE device_id = ? AND id = ? AND deleted_at IS NULL",
                         (device_id, profile_id))

    def nickname_taken(self, device_id, nickname, exclude_id=None):
        return self._one("SELECT id FROM profile WHERE device_id = ? AND deleted_at IS NULL "
                         "AND LOWER(nickname) = LOWER(?) AND id <> ?",
                         (device_id, nickname, exclude_id or "")) is not None

    def insert_profile(self, row):
        self._insert("profile", row)

    def update_profile(self, device_id, profile_id, fields):
        self._set("profile", fields, "device_id = ? AND id = ? AND deleted_at IS NULL", [device_id, profile_id])

    def delete_profile(self, device_id, profile_id, now):
        with self.tx():
            if not self._set("profile", {"deleted_at": now}, "device_id = ? AND id = ? AND deleted_at IS NULL",
                             [device_id, profile_id]):
                return
            self._exec("DELETE FROM best WHERE profile_id = ?", (profile_id,))
            self._exec("DELETE FROM session_player WHERE profile_id = ? AND session_id IN "
                       "(SELECT id FROM session WHERE device_id = ?)", (profile_id, device_id))
            self._exec("DELETE FROM session WHERE device_id = ? AND NOT EXISTS "
                       "(SELECT 1 FROM session_player sp WHERE sp.session_id = session.id)", (device_id,))

    # ------------------------------------------------ balls
    def list_balls(self, device_id):
        return self._all_rows("SELECT * FROM ball WHERE device_id = ? ORDER BY last_seen_at DESC, id", (device_id,))

    def upsert_ball(self, device_id, chip_id, new_id, fields, now):
        with self.tx():
            cur = self._one("SELECT * FROM ball WHERE device_id = ? AND chip_id = ?", (device_id, chip_id))
            if cur:
                self._set("ball", {**fields, "last_seen_at": now}, "id = ?", [cur["id"]])
            else:
                self._insert("ball", {"id": new_id, "device_id": device_id, "chip_id": chip_id,
                                      "ble_name": None, "nickname": None, "fw_version": None, "last_battery": None,
                                      **fields, "created_at": now, "last_seen_at": now})
            row = self._one("SELECT * FROM ball WHERE device_id = ? AND chip_id = ?", (device_id, chip_id))
        return row, cur is None

    def delete_ball(self, device_id, ball_id):
        return self._exec("DELETE FROM ball WHERE device_id = ? AND id = ?", (device_id, ball_id)) > 0

    # ------------------------------------------------ catalog
    def seed_catalog(self, games, now):
        with self.tx():
            for g in games:
                cur = self._one("SELECT rule_json, version FROM catalog_game WHERE id = ?", (g["id"],))
                if cur is None:
                    self._insert("catalog_game", {"id": g["id"], "rule_json": g["rule_json"], "version": 1,
                                                  "sort": g["sort"], "published": 1, "min_app_version": None,
                                                  "updated_at": now})
                elif cur["rule_json"] != g["rule_json"]:
                    self._set("catalog_game", {"rule_json": g["rule_json"], "version": cur["version"] + 1,
                                               "updated_at": now}, "id = ?", [g["id"]])

    def list_catalog(self):
        return self._all_rows("SELECT * FROM catalog_game WHERE published = 1 ORDER BY sort, id")

    # ------------------------------------------------ my games
    def list_games(self, device_id):
        return self._all_rows("SELECT * FROM my_game WHERE device_id = ? AND deleted_at IS NULL "
                              "ORDER BY favorite DESC, created_at DESC, id", (device_id,))

    def get_game(self, device_id, game_id):
        return self._one("SELECT * FROM my_game WHERE device_id = ? AND id = ? AND deleted_at IS NULL",
                         (device_id, game_id))

    def get_game_by_hash(self, device_id, rule_hash):
        return self._one("SELECT * FROM my_game WHERE device_id = ? AND rule_hash = ?", (device_id, rule_hash))

    def insert_game(self, row):
        self._insert("my_game", row)

    def update_game(self, device_id, game_id, fields):
        self._set("my_game", fields, "device_id = ? AND id = ?", [device_id, game_id])

    # ------------------------------------------------ AI usage
    def count_ai(self, since, device_id=None, chat=None):
        sql = "SELECT COUNT(*) AS n FROM ai_request WHERE created_at >= ? AND source <> 'quota'"
        args: list = [since]
        if device_id is not None:
            sql += " AND device_id = ?"
            args.append(device_id)
        if chat is not None:
            sql += " AND kind = 'chat'" if chat else " AND kind <> 'chat'"
        return self._one(sql, args)["n"]

    def insert_ai_request(self, row):
        self._insert("ai_request", row)

    def purge_ai_texts(self, before):
        return self._exec("UPDATE ai_request SET request_text = NULL WHERE created_at < ? AND request_text IS NOT NULL",
                          (before,))

    # ------------------------------------------------ sessions / records
    def _players(self, session_ids: list[str]) -> dict[str, list[dict]]:
        out: dict[str, list[dict]] = {s: [] for s in session_ids}
        if not session_ids:
            return out
        rows = self._all_rows(
            "SELECT sp.*, p.nickname AS nickname, p.color AS color FROM session_player sp "
            "LEFT JOIN profile p ON p.id = sp.profile_id AND p.deleted_at IS NULL "
            f"WHERE sp.session_id IN ({', '.join('?' * len(session_ids))}) ORDER BY sp.session_id, sp.slot",
            session_ids)
        for r in rows:
            out[r["session_id"]].append(r)
        return out

    def get_session(self, session_id):
        s = self._one("SELECT * FROM session WHERE id = ?", (session_id,))
        if s:
            s["players"] = self._players([session_id])[session_id]
        return s

    def insert_session(self, row, players):
        with self.tx():
            self._insert("session", row)
            for p in players:
                self._insert("session_player", {**p, "session_id": row["id"]})

    def get_best(self, profile_id, game_type, metric_key):
        return self._one("SELECT * FROM best WHERE profile_id = ? AND game_type = ? AND metric_key = ?",
                         (profile_id, game_type, metric_key))

    def upsert_best(self, row):
        self._exec("INSERT INTO best (profile_id, game_type, metric_key, value, unit, higher_is_better, session_id, at) "
                   "VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (profile_id, game_type, metric_key) DO UPDATE SET "
                   "value = excluded.value, unit = excluded.unit, higher_is_better = excluded.higher_is_better, "
                   "session_id = excluded.session_id, at = excluded.at",
                   (row["profile_id"], row["game_type"], row["metric_key"], row["value"], row["unit"],
                    row["higher_is_better"], row["session_id"], row["at"]))

    def list_sessions(self, device_id, *, before=None, start=None, end=None, profile_id=None, limit=20):
        sql = "SELECT * FROM session WHERE device_id = ?"
        args: list = [device_id]
        if before:
            sql += " AND played_at < ?"
            args.append(before)
        if start:
            sql += " AND played_at >= ?"
            args.append(start)
        if end:
            sql += " AND played_at < ?"
            args.append(end)
        if profile_id:
            sql += " AND EXISTS (SELECT 1 FROM session_player sp WHERE sp.session_id = session.id AND sp.profile_id = ?)"
            args.append(profile_id)
        sql += " ORDER BY played_at DESC, id DESC LIMIT ?"
        args.append(int(limit))
        rows = self._all_rows(sql, args)
        players = self._players([r["id"] for r in rows])
        for r in rows:
            r["players"] = players[r["id"]]
        return rows

    def list_bests(self, device_id, profile_id=None):
        sql = ("SELECT b.*, p.nickname AS nickname FROM best b JOIN profile p ON p.id = b.profile_id "
               "WHERE p.device_id = ? AND p.deleted_at IS NULL")
        args: list = [device_id]
        if profile_id:
            sql += " AND b.profile_id = ?"
            args.append(profile_id)
        return self._all_rows(sql + " ORDER BY p.created_at, b.game_type, b.metric_key", args)

    def player_rows(self, device_id, start, end):
        return self._all_rows(
            "SELECT sp.*, s.game_type AS game_type, s.played_at AS played_at, p.nickname AS nickname "
            "FROM session_player sp JOIN session s ON s.id = sp.session_id "
            "JOIN profile p ON p.id = sp.profile_id AND p.deleted_at IS NULL "
            "WHERE s.device_id = ? AND s.played_at >= ? AND s.played_at < ?", (device_id, start, end))


# ---------------------------------------------------------------- Postgres (Railway)
class PostgresRepo(SqliteRepo):
    """Same SQL as SqliteRepo; `?` placeholders become `%s`, one connection per thread."""

    def __init__(self, url: str):
        import psycopg  # only needed when DATABASE_URL is set

        self._pg = psycopg
        self.path = url  # get_repo() compares this to notice a changed URL
        self._local = threading.local()
        self._all = []
        self._lock = threading.Lock()
        self.migrate()

    def _conn(self):
        c = getattr(self._local, "conn", None)
        if c is not None and c.closed:
            c = None  # dropped by the server (redeploy, idle timeout): open a new one
        if c is None:
            from psycopg.rows import dict_row

            c = self._pg.connect(self.path, autocommit=True, row_factory=dict_row, connect_timeout=10)
            self._local.conn = c
            self._local.depth = 0
            with self._lock:
                self._all.append(c)
        return c

    def close(self) -> None:
        with self._lock:
            for c in self._all:
                try:
                    c.close()
                except self._pg.Error:
                    pass
            self._all.clear()
        self._local = threading.local()

    @contextmanager
    def tx(self) -> Iterator[None]:
        c = self._conn()
        if self._local.depth == 0:
            c.execute("BEGIN")
        self._local.depth += 1
        try:
            yield
        except BaseException:
            self._local.depth -= 1
            if self._local.depth == 0:
                c.execute("ROLLBACK")
            raise
        self._local.depth -= 1
        if self._local.depth == 0:
            c.execute("COMMIT")

    @staticmethod
    def _sql(sql: str) -> str:
        return sql.replace("?", "%s")

    def _all_rows(self, sql, args=()):
        return [dict(r) for r in self._conn().execute(self._sql(sql), list(args)).fetchall()]

    def _one(self, sql, args=()):
        r = self._conn().execute(self._sql(sql), list(args)).fetchone()
        return dict(r) if r else None

    def _exec(self, sql, args=()):
        return self._conn().execute(self._sql(sql), list(args)).rowcount

    def migrate(self) -> list[str]:
        c = self._conn()
        c.execute("CREATE TABLE IF NOT EXISTS schema_migrations (version TEXT PRIMARY KEY, applied_at TEXT NOT NULL)")
        applied = []
        with self.tx():
            # one deploy migrates at a time (two replicas starting together)
            c.execute("SELECT pg_advisory_xact_lock(7212001)")
            done = {r["version"] for r in c.execute("SELECT version FROM schema_migrations")}
            for f in sorted(MIGRATIONS_DIR.glob("*.sql")):
                ver = f.stem
                if ver in done:
                    continue
                # SQLite REAL is 8 bytes; Postgres REAL is 4, so scores would lose digits
                sql = re.sub(r"\bREAL\b", "DOUBLE PRECISION", f.read_text(encoding="utf-8"))
                c.execute(sql)
                c.execute("INSERT INTO schema_migrations VALUES (%s, %s)", (ver, now_s()))
                applied.append(ver)
                log.info("migration applied: %s", ver)
        return applied

    def ping(self) -> bool:
        try:
            return self._conn().execute("SELECT 1 AS ok").fetchone()["ok"] == 1
        except self._pg.Error:
            return False


# ---------------------------------------------------------------- the process-wide repo
_repo: SqliteRepo | None = None  # PostgresRepo is a SqliteRepo too
_repo_lock = threading.Lock()


def get_repo() -> Repo:
    """Opens (and migrates, seeds, cleans) the DB: Postgres when DATABASE_URL is set, else the SQLite file
    at config.db_path(). Re-opens if the target changed (tests)."""
    global _repo
    url = config.database_url()
    path = url or config.db_path()
    if _repo is not None and _repo.path == path:
        return _repo
    with _repo_lock:
        if _repo is None or _repo.path != path:
            if _repo is not None:
                _repo.close()
            r = PostgresRepo(url) if url else SqliteRepo(path)
            _startup(r)
            _repo = r
    return _repo


def reset_repo() -> None:
    global _repo
    with _repo_lock:
        if _repo is not None:
            _repo.close()
        _repo = None


def _startup(r: Repo) -> None:
    from datetime import timedelta

    from . import rules
    from .timeutil import fmt, utcnow

    order = {gt: i for i, gt in enumerate(rules.GAME_TYPES)}
    games = []
    for rid, rule in rules.all_examples().items():
        games.append({"id": rule.get("id", rid), "rule_json": json.dumps(rule, ensure_ascii=False, sort_keys=True),
                      "sort": (order.get(rule.get("game_type"), 99) + 1) * 10})
    r.seed_catalog(games, now_s())
    n = r.purge_ai_texts(fmt(utcnow() - timedelta(days=config.AI_TEXT_KEEP_DAYS)))
    if n:
        log.info("cleared %d AI request texts older than %d days", n, config.AI_TEXT_KEEP_DAYS)
