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
    origin TEXT NOT NULL DEFAULT 'ao3',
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
    pause_requested INTEGER NOT NULL DEFAULT 0,
    sort_order INTEGER NOT NULL DEFAULT 0,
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

CREATE TABLE IF NOT EXISTS reading_progress (
    work_id INTEGER PRIMARY KEY REFERENCES works(id) ON DELETE CASCADE,
    chapter_index INTEGER NOT NULL DEFAULT 0,
    scroll_percent REAL NOT NULL DEFAULT 0,
    chapter_title TEXT,
    updated_at TEXT NOT NULL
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
        # Migrations for databases created before newer columns existed.
        file_columns = {row["name"] for row in conn.execute("PRAGMA table_info(files)")}
        if "origin" not in file_columns:
            conn.execute("ALTER TABLE files ADD COLUMN origin TEXT NOT NULL DEFAULT 'ao3'")
        job_columns = {row["name"] for row in conn.execute("PRAGMA table_info(jobs)")}
        if "pause_requested" not in job_columns:
            conn.execute("ALTER TABLE jobs ADD COLUMN pause_requested INTEGER NOT NULL DEFAULT 0")
        if "sort_order" not in job_columns:
            conn.execute("ALTER TABLE jobs ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0")
        conn.execute("UPDATE jobs SET sort_order = id WHERE sort_order = 0")
        # Recover jobs that were pending/running when the process stopped so a
        # restart resumes them instead of dropping work. In-flight items go back
        # to the queue; completed items stay done.
        now = utcnow()
        conn.execute(
            "UPDATE jobs SET status = 'cancelled', message = COALESCE(message, 'Cancelled'), "
            "pause_requested = 0, updated_at = ? "
            "WHERE status IN ('queued', 'running', 'paused') AND cancel_requested = 1",
            (now,),
        )
        conn.execute(
            "UPDATE job_items SET status = 'cancelled', error = 'Cancelled', updated_at = ? "
            "WHERE status IN ('queued', 'running') AND job_id IN "
            "(SELECT id FROM jobs WHERE status = 'cancelled')",
            (now,),
        )
        conn.execute(
            "UPDATE job_items SET status = 'queued', error = NULL, updated_at = ? "
            "WHERE status = 'running' AND job_id IN "
            "(SELECT id FROM jobs WHERE status IN ('queued', 'running', 'paused'))",
            (now,),
        )
        active_jobs = conn.execute(
            "SELECT id, kind, status, pause_requested FROM jobs "
            "WHERE status IN ('queued', 'running')"
        ).fetchall()
        for job in active_jobs:
            job_id = job["id"]
            pause_requested = bool(job["status"] == "running" and job["pause_requested"])
            if job["kind"] == "bulk":
                if pause_requested:
                    conn.execute(
                        "UPDATE jobs SET status = 'paused', pause_requested = 0, updated_at = ? "
                        "WHERE id = ?",
                        (now, job_id),
                    )
                else:
                    conn.execute(
                        "UPDATE jobs SET status = 'queued', total = 0, completed = 0, failed = 0, "
                        "message = 'Collecting search result IDs…', pause_requested = 0, "
                        "updated_at = ? WHERE id = ?",
                        (now, job_id),
                    )
                continue
            rows = conn.execute(
                "SELECT status, COUNT(*) AS count FROM job_items WHERE job_id = ? GROUP BY status",
                (job_id,),
            ).fetchall()
            counts = {row["status"]: row["count"] for row in rows}
            total = sum(counts.values())
            completed = counts.get("done", 0) + counts.get("skipped", 0)
            failed = counts.get("failed", 0)
            conn.execute(
                "UPDATE jobs SET status = ?, pause_requested = 0, total = ?, completed = ?, "
                "failed = ?, updated_at = ? WHERE id = ?",
                (
                    "paused" if pause_requested else "queued",
                    total,
                    completed,
                    failed,
                    now,
                    job_id,
                ),
            )
