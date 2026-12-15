from __future__ import annotations

import json
import sqlite3
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

SCHEMA = """
CREATE TABLE IF NOT EXISTS works (
    id INTEGER PRIMARY KEY,
    title TEXT NOT NULL,
    authors TEXT NOT NULL DEFAULT '[]',
    fandoms TEXT NOT NULL DEFAULT '[]',
    fandom_count INTEGER NOT NULL DEFAULT 0,
    rating TEXT,
    archive_warnings TEXT NOT NULL DEFAULT '[]',
    categories TEXT NOT NULL DEFAULT '[]',
    characters TEXT NOT NULL DEFAULT '[]',
    relationships TEXT NOT NULL DEFAULT '[]',
    additional_tags TEXT NOT NULL DEFAULT '[]',
    language TEXT,
    language_code TEXT,
    word_count INTEGER,
    chapters_current INTEGER,
    chapters_total INTEGER,
    complete INTEGER,
    summary TEXT,
    kudos INTEGER,
    hits INTEGER,
    bookmarks INTEGER,
    comments INTEGER,
    published_at TEXT,
    updated_at TEXT,
    ao3_updated_at INTEGER,
    restricted INTEGER NOT NULL DEFAULT 0,
    url TEXT,
    folder TEXT,
    first_downloaded_at TEXT,
    last_synced_at TEXT
);

CREATE TABLE IF NOT EXISTS work_tags (
    work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
    kind TEXT NOT NULL,
    name TEXT NOT NULL,
    PRIMARY KEY (work_id, kind, name)
);
CREATE INDEX IF NOT EXISTS idx_work_tags_kind_name ON work_tags(kind, name);
CREATE INDEX IF NOT EXISTS idx_work_tags_work ON work_tags(work_id);

CREATE TABLE IF NOT EXISTS files (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
    format TEXT NOT NULL,
    relative_path TEXT NOT NULL,
    size INTEGER NOT NULL DEFAULT 0,
    downloaded_at TEXT NOT NULL,
    UNIQUE(work_id, format)
);

CREATE TABLE IF NOT EXISTS jobs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    kind TEXT NOT NULL DEFAULT 'download',
    status TEXT NOT NULL DEFAULT 'queued',
    total INTEGER NOT NULL DEFAULT 0,
    completed INTEGER NOT NULL DEFAULT 0,
    failed INTEGER NOT NULL DEFAULT 0,
    message TEXT,
    error TEXT,
    payload TEXT NOT NULL DEFAULT '{}',
    cancel_requested INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS job_items (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    job_id INTEGER NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
    work_id INTEGER,
    title TEXT,
    formats TEXT NOT NULL DEFAULT '["html"]',
    status TEXT NOT NULL DEFAULT 'queued',
    error TEXT,
    files_created TEXT NOT NULL DEFAULT '[]',
    updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_job_items_job ON job_items(job_id);

CREATE TABLE IF NOT EXISTS presets (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    filters TEXT NOT NULL DEFAULT '{}',
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS settings (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
"""


def utcnow() -> str:
    return datetime.now(UTC).isoformat(timespec="seconds")


def json_dumps(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False)


def json_loads(value: str | None, default: Any = None) -> Any:
    if not value:
        return default if default is not None else []
    try:
        return json.loads(value)
    except (TypeError, ValueError):
        return default if default is not None else []


@contextmanager
def connect(db_path: Path) -> Iterator[sqlite3.Connection]:
    conn = sqlite3.connect(db_path, timeout=30)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def init_db(db_path: Path) -> None:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    with connect(db_path) as conn:
        conn.execute("PRAGMA journal_mode = WAL")
        conn.executescript(SCHEMA)
        # Jobs running when the process stopped can never finish.
        now = utcnow()
        conn.execute(
            "UPDATE jobs SET status = 'failed', error = 'Interrupted by server restart', updated_at = ? "
            "WHERE status IN ('queued', 'running')",
            (now,),
        )
        conn.execute(
            "UPDATE job_items SET status = 'failed', error = 'Interrupted by server restart', updated_at = ? "
            "WHERE status IN ('queued', 'running')",
            (now,),
        )
