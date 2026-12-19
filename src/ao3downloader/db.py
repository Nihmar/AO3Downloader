from __future__ import annotations

import json
import shutil
import sqlite3
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

SCHEMA_VERSION = 2

# Statement-by-statement DDL so migrations can reuse it inside a transaction
# (sqlite3.executescript implicitly commits any pending transaction).
SCHEMA_STATEMENTS: list[str] = [
    """
    CREATE TABLE IF NOT EXISTS works (
        source TEXT NOT NULL DEFAULT 'ao3',
        id INTEGER NOT NULL,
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
        source_updated_at INTEGER,
        restricted INTEGER NOT NULL DEFAULT 0,
        url TEXT,
        folder TEXT,
        first_downloaded_at TEXT,
        last_synced_at TEXT,
        source_meta TEXT NOT NULL DEFAULT '{}',
        PRIMARY KEY (source, id)
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS work_tags (
        source TEXT NOT NULL DEFAULT 'ao3',
        work_id INTEGER NOT NULL,
        kind TEXT NOT NULL,
        name TEXT NOT NULL,
        PRIMARY KEY (source, work_id, kind, name),
        FOREIGN KEY (source, work_id) REFERENCES works(source, id) ON DELETE CASCADE
    )
    """,
    "CREATE INDEX IF NOT EXISTS idx_work_tags_kind_name ON work_tags(kind, name)",
    "CREATE INDEX IF NOT EXISTS idx_work_tags_work ON work_tags(source, work_id)",
    """
    CREATE TABLE IF NOT EXISTS files (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source TEXT NOT NULL DEFAULT 'ao3',
        work_id INTEGER NOT NULL,
        format TEXT NOT NULL,
        relative_path TEXT NOT NULL,
        size INTEGER NOT NULL DEFAULT 0,
        downloaded_at TEXT NOT NULL,
        origin TEXT NOT NULL DEFAULT 'ao3',
        UNIQUE(source, work_id, format),
        FOREIGN KEY (source, work_id) REFERENCES works(source, id) ON DELETE CASCADE
    )
    """,
    "CREATE INDEX IF NOT EXISTS idx_files_work ON files(source, work_id)",
    """
    CREATE TABLE IF NOT EXISTS jobs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source TEXT NOT NULL DEFAULT 'ao3',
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
    )
    """,
    "CREATE INDEX IF NOT EXISTS idx_jobs_status_source ON jobs(status, source)",
    """
    CREATE TABLE IF NOT EXISTS job_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        job_id INTEGER NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
        source TEXT NOT NULL DEFAULT 'ao3',
        work_id INTEGER,
        title TEXT,
        formats TEXT NOT NULL DEFAULT '["html"]',
        status TEXT NOT NULL DEFAULT 'queued',
        error TEXT,
        files_created TEXT NOT NULL DEFAULT '[]',
        message TEXT,
        updated_at TEXT NOT NULL
    )
    """,
    "CREATE INDEX IF NOT EXISTS idx_job_items_job ON job_items(job_id)",
    """
    CREATE TABLE IF NOT EXISTS presets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source TEXT NOT NULL DEFAULT 'ao3',
        name TEXT NOT NULL,
        filters TEXT NOT NULL DEFAULT '{}',
        created_at TEXT NOT NULL,
        UNIQUE(source, name)
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS reading_progress (
        source TEXT NOT NULL DEFAULT 'ao3',
        work_id INTEGER NOT NULL,
        chapter_index INTEGER NOT NULL DEFAULT 0,
        scroll_percent REAL NOT NULL DEFAULT 0,
        chapter_title TEXT,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (source, work_id),
        FOREIGN KEY (source, work_id) REFERENCES works(source, id) ON DELETE CASCADE
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
    )
    """,
]

SCHEMA = ";\n".join(statement.strip() for statement in SCHEMA_STATEMENTS) + ";\n"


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
    conn.execute("PRAGMA busy_timeout = 30000")
    conn.execute("PRAGMA foreign_keys = ON")
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def _columns(conn: sqlite3.Connection, table: str) -> set[str]:
    return {row["name"] for row in conn.execute(f"PRAGMA table_info({table})")}


def _table_exists(conn: sqlite3.Connection, table: str) -> bool:
    row = conn.execute(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", (table,)
    ).fetchone()
    return row is not None


def _requires_multisource_migration(db_path: Path) -> bool:
    if not db_path.exists() or db_path.stat().st_size == 0:
        return False
    conn = sqlite3.connect(db_path, timeout=30)
    conn.row_factory = sqlite3.Row
    try:
        if not _table_exists(conn, "works"):
            return False
        return "source" not in _columns(conn, "works")
    finally:
        conn.close()


def _backup_database(db_path: Path) -> Path | None:
    if not db_path.exists() or db_path.stat().st_size == 0:
        return None
    backup = db_path.with_name(db_path.name + ".bak-multisource")
    try:
        # Flush WAL frames before copying the main database file so the
        # safety backup includes recent commits.
        checkpoint_conn = sqlite3.connect(db_path, timeout=30)
        try:
            checkpoint_conn.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        finally:
            checkpoint_conn.close()
        shutil.copy2(db_path, backup)
    except (OSError, sqlite3.Error):
        return None
    return backup


def _migrate_legacy_database(db_path: Path) -> None:
    """Rebuild an old single-source (AO3) database with composite source keys."""
    _backup_database(db_path)
    conn = sqlite3.connect(db_path, timeout=30)
    conn.row_factory = sqlite3.Row
    try:
        conn.execute("PRAGMA journal_mode = WAL")
        conn.execute("PRAGMA busy_timeout = 30000")
        conn.execute("PRAGMA foreign_keys = OFF")
        conn.execute("BEGIN IMMEDIATE")
        legacy_tables = [
            "work_tags",
            "files",
            "reading_progress",
            "job_items",
            "jobs",
            "presets",
            "works",
        ]
        existing = {
            row["name"]
            for row in conn.execute("SELECT name FROM sqlite_master WHERE type = 'table'")
        }
        present = [table for table in legacy_tables if table in existing]
        for table in present:
            conn.execute(f"ALTER TABLE {table} RENAME TO {table}__legacy")
        # Old named indexes keep their names after RENAME TABLE; remove them so
        # the new schema can recreate its own indexes.
        legacy_names = [f"{table}__legacy" for table in present]
        if legacy_names:
            placeholders = ",".join("?" for _ in legacy_names)
            indexes = conn.execute(
                f"SELECT name FROM sqlite_master WHERE type = 'index' "
                f"AND tbl_name IN ({placeholders}) AND name NOT LIKE 'sqlite_autoindex%'",
                legacy_names,
            ).fetchall()
            for row in indexes:
                conn.execute(f'DROP INDEX IF EXISTS "{row["name"]}"')
        for statement in SCHEMA_STATEMENTS:
            conn.execute(statement)

        def has_legacy(table: str) -> bool:
            return f"{table}__legacy" in {
                row["name"]
                for row in conn.execute("SELECT name FROM sqlite_master WHERE type = 'table'")
            }

        def expr(cols: set[str], name: str, default: str = "NULL") -> str:
            return name if name in cols else default

        if has_legacy("works"):
            cols = _columns(conn, "works__legacy")
            conn.execute(
                f"""
                INSERT INTO works (
                    source, id, title, authors, fandoms, fandom_count, rating,
                    archive_warnings, categories, characters, relationships,
                    additional_tags, language, language_code, word_count,
                    chapters_current, chapters_total, complete, summary, kudos,
                    hits, bookmarks, comments, published_at, updated_at,
                    ao3_updated_at, source_updated_at, restricted, url, folder,
                    first_downloaded_at, last_synced_at, source_meta
                )
                SELECT 'ao3', id, {expr(cols, "title", "'Untitled'")},
                    {expr(cols, "authors", "'[]'")},
                    {expr(cols, "fandoms", "'[]'")},
                    {expr(cols, "fandom_count", "0")},
                    {expr(cols, "rating")},
                    {expr(cols, "archive_warnings", "'[]'")},
                    {expr(cols, "categories", "'[]'")},
                    {expr(cols, "characters", "'[]'")},
                    {expr(cols, "relationships", "'[]'")},
                    {expr(cols, "additional_tags", "'[]'")},
                    {expr(cols, "language")},
                    {expr(cols, "language_code")},
                    {expr(cols, "word_count")},
                    {expr(cols, "chapters_current")},
                    {expr(cols, "chapters_total")},
                    {expr(cols, "complete")},
                    {expr(cols, "summary")},
                    {expr(cols, "kudos")},
                    {expr(cols, "hits")},
                    {expr(cols, "bookmarks")},
                    {expr(cols, "comments")},
                    {expr(cols, "published_at")},
                    {expr(cols, "updated_at")},
                    {expr(cols, "ao3_updated_at")},
                    {expr(cols, "ao3_updated_at")},
                    {expr(cols, "restricted", "0")},
                    {expr(cols, "url")},
                    {expr(cols, "folder")},
                    {expr(cols, "first_downloaded_at")},
                    {expr(cols, "last_synced_at")},
                    '{{}}'
                FROM works__legacy
                """
            )
        if has_legacy("work_tags"):
            conn.execute(
                "INSERT INTO work_tags (source, work_id, kind, name) "
                "SELECT 'ao3', work_id, kind, name FROM work_tags__legacy"
            )
        if has_legacy("files"):
            cols = _columns(conn, "files__legacy")
            conn.execute(
                f"""
                INSERT INTO files (
                    id, source, work_id, format, relative_path, size, downloaded_at, origin
                )
                SELECT {expr(cols, "id", "NULL")}, 'ao3', work_id, format, relative_path,
                    {expr(cols, "size", "0")},
                    {expr(cols, "downloaded_at", "''")},
                    {expr(cols, "origin", "'ao3'")}
                FROM files__legacy
                """
            )
        if has_legacy("jobs"):
            cols = _columns(conn, "jobs__legacy")
            conn.execute(
                f"""
                INSERT INTO jobs (
                    id, source, kind, status, total, completed, failed, message,
                    error, payload, cancel_requested, pause_requested, sort_order,
                    created_at, updated_at
                )
                SELECT id, 'ao3',
                    {expr(cols, "kind", "'download'")},
                    {expr(cols, "status", "'queued'")},
                    {expr(cols, "total", "0")},
                    {expr(cols, "completed", "0")},
                    {expr(cols, "failed", "0")},
                    {expr(cols, "message")},
                    {expr(cols, "error")},
                    {expr(cols, "payload", "'{}'")},
                    {expr(cols, "cancel_requested", "0")},
                    {expr(cols, "pause_requested", "0")},
                    {expr(cols, "sort_order", "id")},
                    {expr(cols, "created_at", "''")},
                    {expr(cols, "updated_at", "''")}
                FROM jobs__legacy
                """
            )
        if has_legacy("job_items"):
            cols = _columns(conn, "job_items__legacy")
            conn.execute(
                f"""
                INSERT INTO job_items (
                    id, job_id, source, work_id, title, formats, status, error,
                    files_created, message, updated_at
                )
                SELECT id, job_id, 'ao3',
                    {expr(cols, "work_id")},
                    {expr(cols, "title")},
                    {expr(cols, "formats", "'[\"html\"]'")},
                    {expr(cols, "status", "'queued'")},
                    {expr(cols, "error")},
                    {expr(cols, "files_created", "'[]'")},
                    {expr(cols, "message")},
                    {expr(cols, "updated_at", "''")}
                FROM job_items__legacy
                """
            )
        if has_legacy("presets"):
            cols = _columns(conn, "presets__legacy")
            conn.execute(
                f"""
                INSERT INTO presets (id, source, name, filters, created_at)
                SELECT id, 'ao3', name,
                    {expr(cols, "filters", "'{}'")},
                    {expr(cols, "created_at", "''")}
                FROM presets__legacy
                """
            )
        if has_legacy("reading_progress"):
            cols = _columns(conn, "reading_progress__legacy")
            conn.execute(
                f"""
                INSERT INTO reading_progress (
                    source, work_id, chapter_index, scroll_percent, chapter_title, updated_at
                )
                SELECT 'ao3', work_id,
                    {expr(cols, "chapter_index", "0")},
                    {expr(cols, "scroll_percent", "0")},
                    {expr(cols, "chapter_title")},
                    {expr(cols, "updated_at", "''")}
                FROM reading_progress__legacy
                """
            )
        for table in present:
            conn.execute(f"DROP TABLE {table}__legacy")
        violations = conn.execute("PRAGMA foreign_key_check").fetchall()
        if violations:
            raise RuntimeError(f"Database migration failed foreign key check: {violations!r}")
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        try:
            conn.execute("PRAGMA foreign_keys = ON")
        except sqlite3.Error:
            pass
        conn.close()


def _recover_jobs(conn: sqlite3.Connection) -> None:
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
        "SELECT id, kind, status, pause_requested FROM jobs WHERE status IN ('queued', 'running')"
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


def init_db(db_path: Path) -> None:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    if _requires_multisource_migration(db_path):
        _migrate_legacy_database(db_path)
    with connect(db_path) as conn:
        conn.execute("PRAGMA journal_mode = WAL")
        for statement in SCHEMA_STATEMENTS:
            conn.execute(statement)
        # Defensive column probes for databases created between schema versions.
        file_columns = _columns(conn, "files")
        if "origin" not in file_columns:
            conn.execute("ALTER TABLE files ADD COLUMN origin TEXT NOT NULL DEFAULT 'ao3'")
        job_columns = _columns(conn, "jobs")
        if "pause_requested" not in job_columns:
            conn.execute("ALTER TABLE jobs ADD COLUMN pause_requested INTEGER NOT NULL DEFAULT 0")
        if "sort_order" not in job_columns:
            conn.execute("ALTER TABLE jobs ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0")
        if "source" not in job_columns:
            conn.execute("ALTER TABLE jobs ADD COLUMN source TEXT NOT NULL DEFAULT 'ao3'")
        work_columns = _columns(conn, "works")
        if "source_meta" not in work_columns:
            conn.execute("ALTER TABLE works ADD COLUMN source_meta TEXT NOT NULL DEFAULT '{}'")
        if "source_updated_at" not in work_columns:
            conn.execute("ALTER TABLE works ADD COLUMN source_updated_at INTEGER")
        job_item_columns = _columns(conn, "job_items")
        if "message" not in job_item_columns:
            conn.execute("ALTER TABLE job_items ADD COLUMN message TEXT")
        conn.execute(f"PRAGMA user_version = {SCHEMA_VERSION}")
        _recover_jobs(conn)
