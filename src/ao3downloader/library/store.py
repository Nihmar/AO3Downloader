from __future__ import annotations

import re
import sqlite3
from datetime import date, timedelta
from typing import Any

from .. import db
from ..ao3.filters import (
    LANGUAGES,
    category_name,
    normalize_filters,
    rating_name,
    warning_name,
)

_LANGUAGE_NAMES = {item["code"]: item["name"] for item in LANGUAGES}
SOURCE_IDS = {"ao3", "ffn", "wattpad"}

WORK_COLUMNS = [
    "source",
    "id",
    "title",
    "authors",
    "fandoms",
    "fandom_count",
    "rating",
    "archive_warnings",
    "categories",
    "characters",
    "relationships",
    "additional_tags",
    "language",
    "language_code",
    "word_count",
    "chapters_current",
    "chapters_total",
    "complete",
    "summary",
    "kudos",
    "hits",
    "bookmarks",
    "comments",
    "published_at",
    "updated_at",
    "ao3_updated_at",
    "source_updated_at",
    "restricted",
    "url",
    "folder",
    "first_downloaded_at",
    "last_synced_at",
    "source_meta",
]


def normalize_source(source: str | None) -> str:
    value = str(source or "ao3").strip().lower()
    if value not in SOURCE_IDS:
        raise ValueError(f"Unknown source: {source}")
    return value


def _resolve_key(args: tuple, source: str | None = None, work_id: Any = None) -> tuple[str, int]:
    """Accept both legacy ``(work_id, source=...)`` and ``(source, work_id)`` calls."""
    items = list(args)
    if len(items) >= 2:
        first, second = items[0], items[1]
        if isinstance(first, str) and not isinstance(second, str):
            source = first
            work_id = second
        elif isinstance(second, str) and not isinstance(first, str):
            work_id = first
            source = second
    elif len(items) == 1:
        first = items[0]
        if isinstance(first, str) and not isinstance(work_id, int):
            # get_work(conn, source="ffn", work_id=...) is handled via kwargs;
            # a lone string is treated as a source only when work_id was given.
            if work_id is not None:
                source = first
            else:
                work_id = first
        else:
            work_id = first
    if work_id is None:
        raise TypeError("work_id is required")
    return normalize_source(source), int(work_id)


def _keys_by_source(keys: list[tuple[str, int]]) -> dict[str, list[int]]:
    grouped: dict[str, list[int]] = {}
    for source, work_id in keys:
        grouped.setdefault(source, []).append(int(work_id))
    return grouped


def _tag_rows(source: str, work: dict) -> list[tuple[str, int, str, str]]:
    work_id = int(work["id"])
    source_meta = work.get("source_meta") if isinstance(work.get("source_meta"), dict) else {}
    genres = work.get("genres")
    if genres is None:
        genres = source_meta.get("genres") or []
    mapping = {
        "fandom": work.get("fandoms") or [],
        "author": work.get("authors") or [],
        "character": work.get("characters") or [],
        "relationship": work.get("relationships") or [],
        "freeform": work.get("additional_tags") or [],
        "warning": work.get("archive_warnings") or [],
        "category": work.get("categories") or [],
        "genre": genres,
    }
    rows: list[tuple[str, int, str, str]] = []
    seen: set[tuple[str, str]] = set()
    for kind, names in mapping.items():
        for name in names:
            name = (name or "").strip()
            if not name or (kind, name) in seen:
                continue
            seen.add((kind, name))
            rows.append((source, work_id, kind, name))
    rating = (work.get("rating") or "").strip()
    if rating:
        rows.append((source, work_id, "rating", rating))
    return rows


def upsert_work(conn: sqlite3.Connection, work: dict, folder: str | None = None) -> None:
    now = db.utcnow()
    source = normalize_source(work.get("source"))
    authors = work.get("authors") or []
    fandoms = work.get("fandoms") or []
    complete = work.get("complete")
    complete_value = None if complete is None else (1 if complete else 0)
    source_meta = work.get("source_meta")
    if not isinstance(source_meta, dict):
        source_meta = {}
    source_updated_at = work.get("source_updated_at")
    if source_updated_at is None and source == "ao3":
        source_updated_at = work.get("ao3_updated_at")
    params = {
        "source": source,
        "id": int(work["id"]),
        "title": work.get("title") or f"Work {work['id']}",
        "authors": db.json_dumps(authors),
        "fandoms": db.json_dumps(fandoms),
        "fandom_count": len(fandoms),
        "rating": work.get("rating"),
        "archive_warnings": db.json_dumps(work.get("archive_warnings") or []),
        "categories": db.json_dumps(work.get("categories") or []),
        "characters": db.json_dumps(work.get("characters") or []),
        "relationships": db.json_dumps(work.get("relationships") or []),
        "additional_tags": db.json_dumps(work.get("additional_tags") or []),
        "language": work.get("language"),
        "language_code": work.get("language_code"),
        "word_count": work.get("word_count"),
        "chapters_current": work.get("chapters_current"),
        "chapters_total": work.get("chapters_total"),
        "complete": complete_value,
        "summary": work.get("summary"),
        "kudos": work.get("kudos"),
        "hits": work.get("hits"),
        "bookmarks": work.get("bookmarks"),
        "comments": work.get("comments"),
        "published_at": work.get("published_at"),
        "updated_at": work.get("updated_at"),
        "ao3_updated_at": work.get("ao3_updated_at"),
        "source_updated_at": source_updated_at,
        "restricted": 1 if work.get("restricted") else 0,
        "url": work.get("url"),
        "folder": folder,
        "first_downloaded_at": None,
        "last_synced_at": now,
        "source_meta": db.json_dumps(source_meta),
    }
    existing = conn.execute(
        "SELECT id FROM works WHERE source = ? AND id = ?", (source, params["id"])
    ).fetchone()
    if existing is None:
        conn.execute(
            f"""
            INSERT INTO works ({", ".join(WORK_COLUMNS)})
            VALUES ({", ".join(":" + c for c in WORK_COLUMNS)})
            """,
            params,
        )
    else:
        update_cols = [
            c for c in WORK_COLUMNS if c not in {"source", "id", "folder", "first_downloaded_at"}
        ]
        assignments = ", ".join(f"{c} = :{c}" for c in update_cols)
        if folder:
            assignments += ", folder = :folder"
        conn.execute(f"UPDATE works SET {assignments} WHERE source = :source AND id = :id", params)
    conn.execute("DELETE FROM work_tags WHERE source = ? AND work_id = ?", (source, params["id"]))
    conn.executemany(
        "INSERT OR IGNORE INTO work_tags (source, work_id, kind, name) VALUES (?, ?, ?, ?)",
        _tag_rows(source, work),
    )


def set_work_folder(
    conn: sqlite3.Connection,
    *args,
    source: str | None = None,
    work_id: int | None = None,
    folder: str | None = None,
) -> None:
    items = list(args)
    if items and isinstance(items[0], str) and items[0].lower() in SOURCE_IDS and len(items) >= 3:
        source = items.pop(0)
    if items:
        work_id = items[0]
    if items and len(items) > 1:
        folder = items[1]
    src, wid = _resolve_key((work_id,), source=source)
    if folder is None:
        raise TypeError("folder is required")
    conn.execute("UPDATE works SET folder = ? WHERE source = ? AND id = ?", (folder, src, wid))


def get_work_folder(
    conn: sqlite3.Connection, *args, source: str | None = None, work_id: int | None = None
) -> str | None:
    src, wid = _resolve_key(args, source=source, work_id=work_id)
    row = conn.execute(
        "SELECT folder FROM works WHERE source = ? AND id = ?", (src, wid)
    ).fetchone()
    return row["folder"] if row else None


def _row_to_work(row: sqlite3.Row, files: list[dict] | None = None) -> dict:
    work = dict(row)
    for key in (
        "authors",
        "fandoms",
        "archive_warnings",
        "categories",
        "characters",
        "relationships",
        "additional_tags",
    ):
        work[key] = db.json_loads(work.get(key), [])
    source_meta = work.get("source_meta")
    if isinstance(source_meta, str):
        parsed_meta = db.json_loads(source_meta, {})
        work["source_meta"] = parsed_meta if isinstance(parsed_meta, dict) else {}
    elif not isinstance(source_meta, dict):
        work["source_meta"] = {}
    if work.get("complete") is not None:
        work["complete"] = bool(work["complete"])
    work["restricted"] = bool(work.get("restricted"))
    work["source"] = work.get("source") or "ao3"
    work["files"] = files or []
    return work


def _file_key(row: sqlite3.Row) -> tuple[str, int]:
    return (row["source"] or "ao3", int(row["work_id"]))


def _files_by_work(
    conn: sqlite3.Connection, keys: list[tuple[str, int]]
) -> dict[tuple[str, int], list[dict]]:
    if not keys:
        return {}
    grouped = _keys_by_source(keys)
    clauses: list[str] = []
    params: list[Any] = []
    for source, ids in grouped.items():
        placeholders = ",".join("?" for _ in ids)
        clauses.append(f"(source = ? AND work_id IN ({placeholders}))")
        params.extend([source, *ids])
    where_sql = " OR ".join(clauses)
    rows = conn.execute(
        f"SELECT source, work_id, format, relative_path, size, downloaded_at, origin FROM files "
        f"WHERE {where_sql} ORDER BY format",
        params,
    ).fetchall()
    result: dict[tuple[str, int], list[dict]] = {}
    for row in rows:
        result.setdefault(_file_key(row), []).append(
            {
                "format": row["format"],
                "relative_path": row["relative_path"],
                "size": row["size"],
                "downloaded_at": row["downloaded_at"],
                "origin": row["origin"],
            }
        )
    return result


def get_progress(
    conn: sqlite3.Connection, *args, source: str | None = None, work_id: int | None = None
) -> dict | None:
    src, wid = _resolve_key(args, source=source, work_id=work_id)
    row = conn.execute(
        "SELECT chapter_index, scroll_percent, chapter_title, updated_at "
        "FROM reading_progress WHERE source = ? AND work_id = ?",
        (src, wid),
    ).fetchone()
    if row is None:
        return None
    return {
        "chapter_index": int(row["chapter_index"]),
        "scroll_percent": float(row["scroll_percent"]),
        "chapter_title": row["chapter_title"],
        "updated_at": row["updated_at"],
    }


def delete_progress(conn: sqlite3.Connection, *, source: str, work_id: int) -> bool:
    return (
        conn.execute(
            "DELETE FROM reading_progress WHERE source = ? AND work_id = ?",
            (normalize_source(source), int(work_id)),
        ).rowcount
        > 0
    )


# A work is finished near the end of its last known chapter, so a finished WIP
# goes back to "reading" when an update brings new chapters.
FINISHED_PERCENT = 95
_FINISHED_SQL = (
    f"rp.chapter_index + 1 >= COALESCE(w.chapters_current, 1) "
    f"AND rp.scroll_percent >= {FINISHED_PERCENT}"
)
_PROGRESS_SQL = (
    "EXISTS (SELECT 1 FROM reading_progress rp WHERE rp.source = w.source AND rp.work_id = w.id"
)
_READING_STATUS_SQL = {
    "unread": f"NOT {_PROGRESS_SQL})",
    "reading": f"{_PROGRESS_SQL} AND NOT ({_FINISHED_SQL}))",
    "finished": f"{_PROGRESS_SQL} AND {_FINISHED_SQL})",
}


def reading_status(work: dict) -> str:
    progress = work.get("progress")
    if not progress:
        return "unread"
    last_chapter = progress["chapter_index"] + 1 >= (work.get("chapters_current") or 1)
    if last_chapter and progress["scroll_percent"] >= FINISHED_PERCENT:
        return "finished"
    return "reading"


def formats_for_works(
    conn: sqlite3.Connection, source: str, work_ids: list[int]
) -> dict[int, list[str]]:
    """Downloaded formats of the given works; works not in the library are absent."""
    if not work_ids:
        return {}
    formats: dict[int, list[str]] = {}
    for row in conn.execute(
        f"SELECT work_id, format FROM files WHERE source = ? "
        f"AND work_id IN ({','.join('?' for _ in work_ids)}) ORDER BY format",
        (source, *work_ids),
    ):
        formats.setdefault(int(row["work_id"]), []).append(row["format"])
    return formats


def incomplete_work_keys(conn: sqlite3.Connection, source: str | None = None) -> list[dict]:
    rows = conn.execute(
        "SELECT source, id FROM works WHERE complete = 0 AND (? IS NULL OR source = ?) ORDER BY id",
        (source, source),
    )
    return [{"source": row["source"], "id": int(row["id"])} for row in rows]


def progress_for_works(
    conn: sqlite3.Connection, keys: list[tuple[str, int]]
) -> dict[tuple[str, int], dict]:
    if not keys:
        return {}
    grouped = _keys_by_source(keys)
    clauses: list[str] = []
    params: list[Any] = []
    for source, ids in grouped.items():
        placeholders = ",".join("?" for _ in ids)
        clauses.append(f"(source = ? AND work_id IN ({placeholders}))")
        params.extend([source, *ids])
    rows = conn.execute(
        f"SELECT source, work_id, chapter_index, scroll_percent, chapter_title, updated_at "
        f"FROM reading_progress WHERE {' OR '.join(clauses)}",
        params,
    ).fetchall()
    return {
        _file_key(row): {
            "chapter_index": int(row["chapter_index"]),
            "scroll_percent": float(row["scroll_percent"]),
            "chapter_title": row["chapter_title"],
            "updated_at": row["updated_at"],
        }
        for row in rows
    }


def save_progress(
    conn: sqlite3.Connection,
    *args,
    source: str | None = None,
    work_id: int | None = None,
    chapter_index: int | None = None,
    scroll_percent: float | None = None,
    chapter_title: str | None = None,
) -> dict:
    items = list(args)
    if items and isinstance(items[0], str) and items[0].lower() in SOURCE_IDS:
        source = items.pop(0)
    if items:
        if work_id is None:
            work_id = items.pop(0)
        elif isinstance(work_id, int) and len(items) >= 1:
            pass
    # Remaining positional values: chapter_index, scroll_percent, chapter_title
    if items:
        if chapter_index is None:
            chapter_index = items.pop(0)
        else:
            items.pop(0)
    if items:
        if scroll_percent is None:
            scroll_percent = items.pop(0)
        else:
            items.pop(0)
    if items:
        if chapter_title is None:
            chapter_title = items.pop(0)
    src, wid = _resolve_key((work_id,), source=source)
    chapter_index = max(0, int(chapter_index or 0))
    scroll_percent = max(0.0, min(100.0, float(scroll_percent or 0.0)))
    now = db.utcnow()
    conn.execute(
        """
        INSERT INTO reading_progress
            (source, work_id, chapter_index, scroll_percent, chapter_title, updated_at)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(source, work_id) DO UPDATE SET
            chapter_index = excluded.chapter_index,
            scroll_percent = excluded.scroll_percent,
            chapter_title = excluded.chapter_title,
            updated_at = excluded.updated_at
        """,
        (src, wid, chapter_index, scroll_percent, chapter_title, now),
    )
    return get_progress(conn, source=src, work_id=wid) or {}


def get_work(
    conn: sqlite3.Connection, *args, source: str | None = None, work_id: int | None = None
) -> dict | None:
    src, wid = _resolve_key(args, source=source, work_id=work_id)
    row = conn.execute("SELECT * FROM works WHERE source = ? AND id = ?", (src, wid)).fetchone()
    if row is None:
        return None
    files = _files_by_work(conn, [(src, wid)]).get((src, wid), [])
    work = _row_to_work(row, files)
    work["progress"] = get_progress(conn, source=src, work_id=wid)
    return work


def record_file(
    conn: sqlite3.Connection,
    *args,
    source: str | None = None,
    work_id: int | None = None,
    fmt: str | None = None,
    relative_path: str | None = None,
    size: int | None = None,
    downloaded_at: str | None = None,
    origin: str | None = None,
) -> None:
    items = list(args)
    if items and isinstance(items[0], str) and items[0].lower() in SOURCE_IDS:
        source = items.pop(0)
    fields = ["work_id", "fmt", "relative_path", "size", "downloaded_at", "origin"]
    values = {
        "work_id": work_id,
        "fmt": fmt,
        "relative_path": relative_path,
        "size": size,
        "downloaded_at": downloaded_at,
        "origin": origin,
    }
    for field in fields:
        if not items:
            break
        if values[field] is None:
            values[field] = items.pop(0)
        else:
            items.pop(0)
    if values["work_id"] is None or values["fmt"] is None or values["relative_path"] is None:
        raise TypeError("record_file requires work_id, fmt, and relative_path")
    src, wid = _resolve_key((values["work_id"],), source=source)
    now = values["downloaded_at"] or db.utcnow()
    origin_value = values["origin"] or ("ao3" if src == "ao3" else src)
    size_value = int(values["size"] or 0)
    conn.execute(
        """
        INSERT INTO files (source, work_id, format, relative_path, size, downloaded_at, origin)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(source, work_id, format) DO UPDATE SET
            relative_path = excluded.relative_path,
            size = excluded.size,
            downloaded_at = excluded.downloaded_at,
            origin = excluded.origin
        """,
        (src, wid, values["fmt"], values["relative_path"], size_value, now, origin_value),
    )
    conn.execute(
        "UPDATE works SET first_downloaded_at = COALESCE(first_downloaded_at, ?) "
        "WHERE source = ? AND id = ?",
        (now, src, wid),
    )


def get_file(
    conn: sqlite3.Connection,
    *args,
    source: str | None = None,
    work_id: int | None = None,
    fmt: str | None = None,
) -> dict | None:
    items = list(args)
    if items and isinstance(items[0], str) and items[0].lower() in SOURCE_IDS and len(items) >= 3:
        source = items.pop(0)
    if items:
        if work_id is None:
            work_id = items.pop(0)
        else:
            items.pop(0)
    if items:
        if fmt is None:
            fmt = items.pop(0)
    src, wid = _resolve_key((work_id,), source=source)
    row = conn.execute(
        "SELECT * FROM files WHERE source = ? AND work_id = ? AND format = ?", (src, wid, fmt)
    ).fetchone()
    return dict(row) if row else None


def delete_file_record(
    conn: sqlite3.Connection,
    *args,
    source: str | None = None,
    work_id: int | None = None,
    fmt: str | None = None,
) -> dict | None:
    row = get_file(conn, *args, source=source, work_id=work_id, fmt=fmt)
    if row:
        conn.execute(
            "DELETE FROM files WHERE source = ? AND work_id = ? AND format = ?",
            (row["source"], row["work_id"], row["format"]),
        )
    return row


def delete_work(
    conn: sqlite3.Connection, *args, source: str | None = None, work_id: int | None = None
) -> bool:
    src, wid = _resolve_key(args, source=source, work_id=work_id)
    cursor = conn.execute("DELETE FROM works WHERE source = ? AND id = ?", (src, wid))
    return cursor.rowcount > 0


# --------------------------------------------------------------------- filters
def _escape_like(value: str) -> str:
    return "%" + value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"


def _as_names(value: Any) -> list[str]:
    if value is None or value == "":
        return []
    if isinstance(value, str):
        parts = value.split(",")
    elif isinstance(value, (list, tuple, set)):
        parts = value
    else:
        parts = [value]
    result: list[str] = []
    for part in parts:
        text = str(part).strip()
        if text and text not in result:
            result.append(text)
    return result


def _parse_constraint(column: str, expression: str) -> list[tuple[str, list[Any]]]:
    expr = (expression or "").strip().replace(" ", "").replace("&gt;", ">").replace("&lt;", "<")
    if not expr:
        return []
    match = re.fullmatch(r"(>=|<=|>|<)?(\d+)(?:-(\d+))?", expr)
    if not match:
        return []
    op, first, second = match.groups()
    if second is not None:
        low, high = sorted((int(first), int(second)))
        return [(f"{column} BETWEEN ? AND ?", [low, high])]
    value = int(first)
    if op == ">":
        return [(f"{column} > ?", [value])]
    if op == ">=":
        return [(f"{column} >= ?", [value])]
    if op == "<":
        return [(f"{column} < ?", [value])]
    if op == "<=":
        return [(f"{column} <= ?", [value])]
    return [(f"{column} = ?", [value])]


def _relative_cutoff(expression: str) -> str | None:
    expr = expression.strip().lower()
    if re.fullmatch(r"\d{4}-\d{2}-\d{2}", expr):
        return expr
    match = re.search(r"(\d+)?\s*(day|week|month|year)s?\s*ago", expr)
    if not match:
        return None
    amount = int(match.group(1) or 1)
    days = amount * {"day": 1, "week": 7, "month": 30, "year": 365}[match.group(2)]
    try:
        return (date.today() - timedelta(days=days)).isoformat()
    except OverflowError:
        return None


def _build_filters(filters: dict) -> tuple[list[str], list[Any], dict]:
    raw_filters = dict(filters or {})
    raw_source = raw_filters.get("source")
    f = normalize_filters(raw_filters)
    if raw_source:
        f["source"] = str(raw_source).strip().lower()
    # Library-only sorts (downloaded_at, fandom, chapters) are unknown to AO3.
    if raw_filters.get("sort_column") in _SORT_COLUMNS:
        f["sort_column"] = raw_filters["sort_column"]
    # FFN/source-specific extras are kept outside AO3's normalized filter set.
    genre_names = _as_names(raw_filters.get("genre_names") or raw_filters.get("genres"))
    exclude_genre_names = _as_names(raw_filters.get("exclude_genre_names"))
    if genre_names:
        f["genre_names"] = genre_names
    if exclude_genre_names:
        f["exclude_genre_names"] = exclude_genre_names
    where: list[str] = []
    params: list[Any] = []

    def add(clause: str, values: list[Any] | None = None) -> None:
        where.append(clause)
        if values:
            params.extend(values)

    def tag_exists(kind: str | None, name: str) -> None:
        if kind is None:
            add(
                "EXISTS (SELECT 1 FROM work_tags t WHERE t.source = w.source "
                "AND t.work_id = w.id "
                "AND t.kind IN ('fandom','character','relationship','freeform','genre') "
                "AND t.name COLLATE NOCASE = ?)",
                [name],
            )
        else:
            add(
                "EXISTS (SELECT 1 FROM work_tags t WHERE t.source = w.source "
                "AND t.work_id = w.id AND t.kind = ? AND t.name COLLATE NOCASE = ?)",
                [kind, name],
            )

    def tag_excludes(kind: str | None, name: str) -> None:
        if kind is None:
            add(
                "NOT EXISTS (SELECT 1 FROM work_tags t WHERE t.source = w.source "
                "AND t.work_id = w.id AND t.name COLLATE NOCASE = ?)",
                [name],
            )
        else:
            add(
                "NOT EXISTS (SELECT 1 FROM work_tags t WHERE t.source = w.source "
                "AND t.work_id = w.id AND t.kind = ? AND t.name COLLATE NOCASE = ?)",
                [kind, name],
            )

    if f.get("source"):
        add("w.source = ?", [f["source"]])
    if f["query"]:
        like = _escape_like(f["query"])
        add(
            "(w.title LIKE ? ESCAPE '\\' OR COALESCE(w.summary, '') LIKE ? ESCAPE '\\' "
            "OR EXISTS (SELECT 1 FROM work_tags t WHERE t.source = w.source "
            "AND t.work_id = w.id AND t.name LIKE ? ESCAPE '\\'))",
            [like, like, like],
        )
    if f["title"]:
        add("w.title LIKE ? ESCAPE '\\'", [_escape_like(f["title"])])
    if f["creators"]:
        add(
            "EXISTS (SELECT 1 FROM work_tags t WHERE t.source = w.source "
            "AND t.work_id = w.id AND t.kind = 'author' "
            "AND t.name LIKE ? ESCAPE '\\')",
            [_escape_like(f["creators"])],
        )

    for name in f["fandom_names"]:
        tag_exists("fandom", name)
    for name in f["character_names"]:
        tag_exists("character", name)
    for name in f["relationship_names"]:
        tag_exists("relationship", name)
    for name in f["freeform_names"]:
        tag_exists("freeform", name)
    for name in f["other_tag_names"]:
        tag_exists(None, name)
    for name in genre_names:
        tag_exists("genre", name)
    for name in exclude_genre_names:
        tag_excludes("genre", name)

    if f["rating_id"] and rating_name(f["rating_id"]):
        tag_exists("rating", rating_name(f["rating_id"]) or "")
    # AO3 renamed "Underage" to "Underage Sex"; the library can hold both.
    warning_match = (
        "EXISTS (SELECT 1 FROM work_tags t WHERE t.source = w.source AND t.work_id = w.id "
        "AND t.kind = 'warning' AND t.name COLLATE NOCASE IN (?, ?))"
    )
    for warning_id in f["archive_warning_ids"]:
        name = warning_name(warning_id)
        if name:
            add(warning_match, [name, name.removesuffix(" Sex")])
    for category_id in f["category_ids"]:
        name = category_name(category_id)
        if name:
            tag_exists("category", name)

    for name in f["excluded_tag_names"]:
        tag_excludes(None, name)
    for kind, field in (
        ("fandom", "exclude_fandom_names"),
        ("character", "exclude_character_names"),
        ("relationship", "exclude_relationship_names"),
        ("freeform", "exclude_freeform_names"),
    ):
        for name in f[field]:
            tag_excludes(kind, name)
    for rating_id in f["exclude_rating_ids"]:
        name = rating_name(rating_id)
        if name:
            tag_excludes("rating", name)
    for warning_id in f["exclude_archive_warning_ids"]:
        name = warning_name(warning_id)
        if name:
            add(f"NOT {warning_match}", [name, name.removesuffix(" Sex")])
    for category_id in f["exclude_category_ids"]:
        name = category_name(category_id)
        if name:
            tag_excludes("category", name)

    if f["complete"] == "T":
        add("w.complete = 1")
    elif f["complete"] == "F":
        add("COALESCE(w.complete, 0) = 0")
    if f["crossover"] == "T":
        add("w.fandom_count > 1")
    elif f["crossover"] == "F":
        add("w.fandom_count <= 1")
    if f["single_chapter"]:
        add("w.chapters_current = 1")

    if f["language_id"]:
        code = f["language_id"]
        name = _LANGUAGE_NAMES.get(code)
        if name:
            add(
                "(w.language_code = ? OR COALESCE(w.language, '') COLLATE NOCASE = ?)",
                [code, name],
            )
        else:
            add("w.language_code = ?", [code])

    if f["format"]:
        add(
            "EXISTS (SELECT 1 FROM files fi WHERE fi.source = w.source "
            "AND fi.work_id = w.id AND fi.format = ?)",
            [f["format"]],
        )

    date_col = "COALESCE(w.updated_at, w.published_at)"
    if f["date_from"] and re.fullmatch(r"\d{4}-\d{2}-\d{2}", f["date_from"]):
        add(f"{date_col} >= ?", [f["date_from"]])
    if f["date_to"] and re.fullmatch(r"\d{4}-\d{2}-\d{2}", f["date_to"]):
        add(f"{date_col} <= ?", [f["date_to"]])
    if f["revised_at"]:
        cutoff = _relative_cutoff(f["revised_at"])
        if cutoff:
            # AO3 semantics: "< 2 weeks ago" is recent, "> 2 weeks ago" is older.
            older = f["revised_at"].replace("&gt;", ">").lstrip().startswith(">")
            add(f"{date_col} {'<=' if older else '>='} ?", [cutoff])

    words_from = f["words_from"] if f["words_from"].isdigit() else None
    words_to = f["words_to"] if f["words_to"].isdigit() else None
    if words_from and words_to:
        low, high = sorted((int(words_from), int(words_to)))
        add("COALESCE(w.word_count, 0) BETWEEN ? AND ?", [low, high])
    elif words_from:
        add("COALESCE(w.word_count, 0) >= ?", [int(words_from)])
    elif words_to:
        add("COALESCE(w.word_count, 0) <= ?", [int(words_to)])
    if f["word_count"]:
        for clause, values in _parse_constraint("COALESCE(w.word_count, 0)", f["word_count"]):
            add(clause, values)
    for field, column in (
        ("hits", "COALESCE(w.hits, 0)"),
        ("kudos_count", "COALESCE(w.kudos, 0)"),
        ("comments_count", "COALESCE(w.comments, 0)"),
        ("bookmarks_count", "COALESCE(w.bookmarks, 0)"),
    ):
        if f[field]:
            for clause, values in _parse_constraint(column, f[field]):
                add(clause, values)

    status = str(raw_filters.get("reading_status") or "").strip().lower()
    if status in _READING_STATUS_SQL:
        add(_READING_STATUS_SQL[status])
        f["reading_status"] = status

    return where, params, f


_SORT_COLUMNS = {
    "authors_to_sort_on": "w.authors COLLATE NOCASE",
    "title_to_sort_on": "w.title COLLATE NOCASE",
    "created_at": "w.published_at",
    "revised_at": "w.updated_at",
    "word_count": "COALESCE(w.word_count, 0)",
    "hits": "COALESCE(w.hits, 0)",
    "kudos_count": "COALESCE(w.kudos, 0)",
    "comments_count": "COALESCE(w.comments, 0)",
    "bookmarks_count": "COALESCE(w.bookmarks, 0)",
    "downloaded_at": (
        "(SELECT MAX(fi.downloaded_at) FROM files fi "
        "WHERE fi.source = w.source AND fi.work_id = w.id)"
    ),
    "last_read": (
        "(SELECT rp.updated_at FROM reading_progress rp "
        "WHERE rp.source = w.source AND rp.work_id = w.id)"
    ),
    "fandom": "w.fandoms COLLATE NOCASE",
    "chapters": "w.chapters_current",
}


def list_works(
    conn: sqlite3.Connection,
    filters: dict | None = None,
    page: int = 1,
    per_page: int = 20,
    source: str | None = None,
) -> dict:
    raw_filters = dict(filters or {})
    if source and not raw_filters.get("source"):
        raw_filters["source"] = source
    where, params, f = _build_filters(raw_filters)
    page = max(1, int(page or f.get("page") or 1))
    per_page = max(1, min(100, int(per_page or 20)))
    where_sql = f"WHERE {' AND '.join(where)}" if where else ""
    total = conn.execute(f"SELECT COUNT(*) AS c FROM works w {where_sql}", params).fetchone()["c"]

    sort_column = f["sort_column"]
    direction = f["sort_direction"] or "desc"
    if sort_column and sort_column != "_score":
        column = _SORT_COLUMNS.get(sort_column, "w.title COLLATE NOCASE")
        if f["sort_direction"] == "" and sort_column in {
            "authors_to_sort_on",
            "title_to_sort_on",
            "fandom",
        }:
            direction = "asc"
        order_sql = f"{column} {direction.upper()}, w.id DESC, w.source"
    else:
        order_sql = (
            f"COALESCE(w.updated_at, w.published_at) {direction.upper()}, w.id DESC, w.source"
        )

    offset = (page - 1) * per_page
    rows = conn.execute(
        f"SELECT w.* FROM works w {where_sql} ORDER BY {order_sql} LIMIT ? OFFSET ?",
        [*params, per_page, offset],
    ).fetchall()
    keys = [(row["source"] or "ao3", int(row["id"])) for row in rows]
    files_map = _files_by_work(conn, keys)
    progress_map = progress_for_works(conn, keys)
    works = []
    for row, key in zip(rows, keys, strict=False):
        work = _row_to_work(row, files_map.get(key, []))
        work["progress"] = progress_map.get(key)
        works.append(work)
    pages = (total + per_page - 1) // per_page if total else 0
    library_filters = dict(f)
    library_filters["page"] = page
    return {
        "works": works,
        "total": total,
        "page": page,
        "pages": pages,
        "per_page": per_page,
        "filters": library_filters,
    }


def matching_works(conn: sqlite3.Connection, filters: dict | None = None) -> list[dict]:
    """Every work matching ``filters``, with only what bulk actions need."""
    where, params, _ = _build_filters(dict(filters or {}))
    where_sql = f"WHERE {' AND '.join(where)}" if where else ""
    rows = conn.execute(
        "SELECT w.source, w.id, w.title, (SELECT GROUP_CONCAT(fi.format) FROM files fi "
        f"WHERE fi.source = w.source AND fi.work_id = w.id) AS formats FROM works w {where_sql}",
        params,
    )
    return [
        {
            "source": row["source"],
            "id": int(row["id"]),
            "title": row["title"],
            "files": [{"format": fmt} for fmt in (row["formats"] or "").split(",") if fmt],
        }
        for row in rows
    ]


def duplicate_groups(conn: sqlite3.Connection) -> list[list[dict]]:
    """Works that look like copies of one story, the copy to keep first.

    Copies share title, authors and language: usually one story posted on two
    sites. ``likely`` marks those that also match the first copy in chapters and
    length; the others may be different stories and need a look.
    """
    groups: dict[tuple, list[dict]] = {}
    for row in conn.execute(
        "SELECT w.source, w.id, w.title, w.authors, w.language, w.word_count, "
        "w.chapters_current, w.chapters_total, w.complete, w.updated_at, "
        "rp.work_id IS NOT NULL AS started, "
        "(SELECT GROUP_CONCAT(fi.format) FROM files fi "
        "WHERE fi.source = w.source AND fi.work_id = w.id) AS formats "
        "FROM works w LEFT JOIN reading_progress rp "
        "ON rp.source = w.source AND rp.work_id = w.id ORDER BY w.id"
    ):
        work = dict(row)
        work["authors"] = db.json_loads(work["authors"], [])
        work["complete"] = bool(work["complete"])
        work["started"] = bool(work["started"])
        work["files"] = [{"format": f} for f in (work.pop("formats") or "").split(",") if f]
        title = str(work["title"] or "").casefold()
        title = re.sub(r"\W+", " ", title).strip() or title
        authors = tuple(sorted(str(name).strip().casefold() for name in work["authors"]))
        groups.setdefault((title, authors, work["language"]), []).append(work)

    result = []
    for (title, authors, _), works in groups.items():
        if not title or len(works) < 2:
            continue
        # Anonymous works share an "author" without being by the same person.
        anonymous = not authors or any(a == "anonymous" or "orphan_account" in a for a in authors)
        works.sort(
            key=lambda w: (
                w["started"],
                w["complete"],
                w["chapters_current"] or 0,
                w["source"] == "ao3",
                w["word_count"] or 0,
            ),
            reverse=True,
        )
        keep = works[0]
        keep["likely"] = False
        for work in works[1:]:
            low, high = sorted((work["word_count"] or 0, keep["word_count"] or 0))
            work["likely"] = (
                high > 0
                and low >= high * (1 if anonymous else 0.9)
                and work["chapters_current"] == keep["chapters_current"]
            )
        if anonymous:
            works = [keep, *(w for w in works[1:] if w["likely"])]
        if len(works) > 1:
            result.append(works)
    result.sort(key=lambda works: (not works[1]["likely"], str(works[0]["title"]).casefold()))
    return result


def facets(
    conn: sqlite3.Connection, source: str | None = None, filters: dict | None = None
) -> dict:
    source_filter = source or ((filters or {}).get("source") if isinstance(filters, dict) else None)
    if source_filter:
        source_filter = normalize_source(source_filter)
    where = "WHERE w.source = ?" if source_filter else ""
    params: list[Any] = [source_filter] if source_filter else []
    tag_where = f"{where} AND" if source_filter else "WHERE"
    result: dict[str, Any] = {}
    for kind, key in (
        ("fandom", "fandoms"),
        ("author", "authors"),
        ("character", "characters"),
        ("relationship", "relationships"),
        ("freeform", "freeform"),
        ("genre", "genres"),
        ("warning", "warnings"),
        ("category", "categories"),
        ("rating", "ratings"),
    ):
        rows = conn.execute(
            f"SELECT t.name AS name, COUNT(*) AS count FROM work_tags t "
            f"JOIN works w ON w.source = t.source AND w.id = t.work_id "
            f"{tag_where} t.kind = ? "
            f"GROUP BY t.name ORDER BY count DESC, t.name COLLATE NOCASE LIMIT 300",
            [*params, kind],
        ).fetchall()
        result[key] = [{"name": row["name"], "count": row["count"]} for row in rows]
    language_where = (
        f"{where} AND w.language IS NOT NULL" if where else "WHERE w.language IS NOT NULL"
    )
    rows = conn.execute(
        f"SELECT w.language AS language, w.language_code AS language_code, COUNT(*) AS count "
        f"FROM works w {language_where} "
        f"GROUP BY w.language, w.language_code ORDER BY count DESC LIMIT 200",
        params,
    ).fetchall()
    result["languages"] = [
        {"name": row["language"], "code": row["language_code"], "count": row["count"]}
        for row in rows
    ]
    rows = conn.execute(
        f"SELECT f.format AS format, COUNT(*) AS count FROM files f "
        f"JOIN works w ON w.source = f.source AND w.id = f.work_id "
        f"{where} GROUP BY f.format ORDER BY f.format",
        params,
    ).fetchall()
    result["formats"] = [{"name": row["format"], "count": row["count"]} for row in rows]
    result["sources"] = [
        {"name": row["source"], "count": row["count"]}
        for row in conn.execute(
            "SELECT source, COUNT(*) AS count FROM works GROUP BY source ORDER BY source"
        ).fetchall()
    ]
    result["total_works"] = conn.execute(
        f"SELECT COUNT(*) AS c FROM works w {where}", params
    ).fetchone()["c"]
    return result


# -------------------------------------------------------------------- presets
def list_presets(conn: sqlite3.Connection, source: str | None = None) -> list[dict]:
    if source:
        source = normalize_source(source)
        rows = conn.execute(
            "SELECT id, source, name, filters, created_at FROM presets "
            "WHERE source = ? ORDER BY name COLLATE NOCASE",
            (source,),
        ).fetchall()
    else:
        rows = conn.execute(
            "SELECT id, source, name, filters, created_at FROM presets ORDER BY name COLLATE NOCASE"
        ).fetchall()
    return [
        {
            "id": row["id"],
            "source": row["source"] or "ao3",
            "name": row["name"],
            "filters": db.json_loads(row["filters"], {}),
            "created_at": row["created_at"],
        }
        for row in rows
    ]


def create_preset(conn: sqlite3.Connection, name: str, filters: dict, source: str = "ao3") -> dict:
    source = normalize_source(source)
    name = name.strip()
    if not name:
        raise ValueError("Preset name cannot be empty.")
    if source == "ao3":
        normalized = normalize_filters(filters)
    else:
        normalized = dict(filters or {})
        normalized.setdefault("source", source)
    now = db.utcnow()
    cursor = conn.execute(
        "INSERT INTO presets (source, name, filters, created_at) VALUES (?, ?, ?, ?)",
        (source, name, db.json_dumps(normalized), now),
    )
    return {
        "id": cursor.lastrowid,
        "source": source,
        "name": name,
        "filters": normalized,
        "created_at": now,
    }


def delete_preset(conn: sqlite3.Connection, preset_id: int) -> bool:
    cursor = conn.execute("DELETE FROM presets WHERE id = ?", (preset_id,))
    return cursor.rowcount > 0


# ------------------------------------------------------------------- settings
def get_setting(conn: sqlite3.Connection, key: str, default: str | None = None) -> str | None:
    row = conn.execute("SELECT value FROM settings WHERE key = ?", (key,)).fetchone()
    return row["value"] if row else default


def set_setting(conn: sqlite3.Connection, key: str, value: str) -> None:
    conn.execute(
        "INSERT INTO settings (key, value) VALUES (?, ?) "
        "ON CONFLICT(key) DO UPDATE SET value = excluded.value",
        (key, value),
    )


def delete_setting(conn: sqlite3.Connection, key: str) -> None:
    conn.execute("DELETE FROM settings WHERE key = ?", (key,))
