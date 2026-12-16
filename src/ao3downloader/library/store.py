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

WORK_COLUMNS = [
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
    "restricted",
    "url",
    "folder",
    "first_downloaded_at",
    "last_synced_at",
]


def _tag_rows(work: dict) -> list[tuple[int, str, str]]:
    work_id = int(work["id"])
    mapping = {
        "fandom": work.get("fandoms") or [],
        "author": work.get("authors") or [],
        "character": work.get("characters") or [],
        "relationship": work.get("relationships") or [],
        "freeform": work.get("additional_tags") or [],
        "warning": work.get("archive_warnings") or [],
        "category": work.get("categories") or [],
    }
    rows: list[tuple[int, str, str]] = []
    seen: set[tuple[str, str]] = set()
    for kind, names in mapping.items():
        for name in names:
            name = (name or "").strip()
            if not name or (kind, name) in seen:
                continue
            seen.add((kind, name))
            rows.append((work_id, kind, name))
    rating = (work.get("rating") or "").strip()
    if rating:
        rows.append((work_id, "rating", rating))
    return rows


def upsert_work(conn: sqlite3.Connection, work: dict, folder: str | None = None) -> None:
    now = db.utcnow()
    authors = work.get("authors") or []
    fandoms = work.get("fandoms") or []
    complete = work.get("complete")
    complete_value = None if complete is None else (1 if complete else 0)
    params = {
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
        "restricted": 1 if work.get("restricted") else 0,
        "url": work.get("url"),
        "folder": folder,
        "first_downloaded_at": None,
        "last_synced_at": now,
    }
    existing = conn.execute("SELECT id FROM works WHERE id = ?", (params["id"],)).fetchone()
    if existing is None:
        conn.execute(
            f"""
            INSERT INTO works ({", ".join(WORK_COLUMNS)})
            VALUES ({", ".join(":" + c for c in WORK_COLUMNS)})
            """,
            params,
        )
    else:
        update_cols = [c for c in WORK_COLUMNS if c not in {"id", "folder", "first_downloaded_at"}]
        assignments = ", ".join(f"{c} = :{c}" for c in update_cols)
        if folder:
            assignments += ", folder = :folder"
        conn.execute(f"UPDATE works SET {assignments} WHERE id = :id", params)
    conn.execute("DELETE FROM work_tags WHERE work_id = ?", (params["id"],))
    conn.executemany(
        "INSERT OR IGNORE INTO work_tags (work_id, kind, name) VALUES (?, ?, ?)",
        _tag_rows(work),
    )


def set_work_folder(conn: sqlite3.Connection, work_id: int, folder: str) -> None:
    conn.execute("UPDATE works SET folder = ? WHERE id = ?", (folder, work_id))


def get_work_folder(conn: sqlite3.Connection, work_id: int) -> str | None:
    row = conn.execute("SELECT folder FROM works WHERE id = ?", (work_id,)).fetchone()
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
    if work.get("complete") is not None:
        work["complete"] = bool(work["complete"])
    work["restricted"] = bool(work.get("restricted"))
    work["files"] = files or []
    return work


def _files_by_work(conn: sqlite3.Connection, work_ids: list[int]) -> dict[int, list[dict]]:
    if not work_ids:
        return {}
    placeholders = ",".join("?" for _ in work_ids)
    rows = conn.execute(
        f"SELECT work_id, format, relative_path, size, downloaded_at, origin FROM files "
        f"WHERE work_id IN ({placeholders}) ORDER BY format",
        work_ids,
    ).fetchall()
    result: dict[int, list[dict]] = {}
    for row in rows:
        result.setdefault(row["work_id"], []).append(
            {
                "format": row["format"],
                "relative_path": row["relative_path"],
                "size": row["size"],
                "downloaded_at": row["downloaded_at"],
                "origin": row["origin"],
            }
        )
    return result


def get_progress(conn: sqlite3.Connection, work_id: int) -> dict | None:
    row = conn.execute(
        "SELECT chapter_index, scroll_percent, chapter_title, updated_at "
        "FROM reading_progress WHERE work_id = ?",
        (work_id,),
    ).fetchone()
    if row is None:
        return None
    return {
        "chapter_index": int(row["chapter_index"]),
        "scroll_percent": float(row["scroll_percent"]),
        "chapter_title": row["chapter_title"],
        "updated_at": row["updated_at"],
    }


def progress_for_works(conn: sqlite3.Connection, work_ids: list[int]) -> dict[int, dict]:
    if not work_ids:
        return {}
    placeholders = ",".join("?" for _ in work_ids)
    rows = conn.execute(
        f"SELECT work_id, chapter_index, scroll_percent, chapter_title, updated_at "
        f"FROM reading_progress WHERE work_id IN ({placeholders})",
        work_ids,
    ).fetchall()
    return {
        int(row["work_id"]): {
            "chapter_index": int(row["chapter_index"]),
            "scroll_percent": float(row["scroll_percent"]),
            "chapter_title": row["chapter_title"],
            "updated_at": row["updated_at"],
        }
        for row in rows
    }


def save_progress(
    conn: sqlite3.Connection,
    work_id: int,
    chapter_index: int,
    scroll_percent: float,
    chapter_title: str | None = None,
) -> dict:
    now = db.utcnow()
    conn.execute(
        """
        INSERT INTO reading_progress
            (work_id, chapter_index, scroll_percent, chapter_title, updated_at)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(work_id) DO UPDATE SET
            chapter_index = excluded.chapter_index,
            scroll_percent = excluded.scroll_percent,
            chapter_title = excluded.chapter_title,
            updated_at = excluded.updated_at
        """,
        (
            work_id,
            max(0, int(chapter_index)),
            max(0.0, min(100.0, float(scroll_percent))),
            chapter_title,
            now,
        ),
    )
    return get_progress(conn, work_id) or {}


def get_work(conn: sqlite3.Connection, work_id: int) -> dict | None:
    row = conn.execute("SELECT * FROM works WHERE id = ?", (work_id,)).fetchone()
    if row is None:
        return None
    files = _files_by_work(conn, [work_id]).get(work_id, [])
    work = _row_to_work(row, files)
    work["progress"] = get_progress(conn, work_id)
    return work


def record_file(
    conn: sqlite3.Connection,
    work_id: int,
    fmt: str,
    relative_path: str,
    size: int,
    downloaded_at: str | None = None,
    origin: str = "ao3",
) -> None:
    now = downloaded_at or db.utcnow()
    conn.execute(
        """
        INSERT INTO files (work_id, format, relative_path, size, downloaded_at, origin)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(work_id, format) DO UPDATE SET
            relative_path = excluded.relative_path,
            size = excluded.size,
            downloaded_at = excluded.downloaded_at,
            origin = excluded.origin
        """,
        (work_id, fmt, relative_path, size, now, origin),
    )
    conn.execute(
        "UPDATE works SET first_downloaded_at = COALESCE(first_downloaded_at, ?) WHERE id = ?",
        (now, work_id),
    )


def get_file(conn: sqlite3.Connection, work_id: int, fmt: str) -> dict | None:
    row = conn.execute(
        "SELECT * FROM files WHERE work_id = ? AND format = ?", (work_id, fmt)
    ).fetchone()
    return dict(row) if row else None


def delete_file_record(conn: sqlite3.Connection, work_id: int, fmt: str) -> dict | None:
    row = get_file(conn, work_id, fmt)
    if row:
        conn.execute("DELETE FROM files WHERE work_id = ? AND format = ?", (work_id, fmt))
    return row


def delete_work(conn: sqlite3.Connection, work_id: int) -> bool:
    cursor = conn.execute("DELETE FROM works WHERE id = ?", (work_id,))
    return cursor.rowcount > 0


# --------------------------------------------------------------------- filters
def _escape_like(value: str) -> str:
    return "%" + value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"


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
    unit = match.group(2)
    today = date.today()
    if unit == "day":
        cutoff = today - timedelta(days=amount)
    elif unit == "week":
        cutoff = today - timedelta(weeks=amount)
    elif unit == "month":
        cutoff = today - timedelta(days=30 * amount)
    else:
        cutoff = today - timedelta(days=365 * amount)
    return cutoff.isoformat()


def _build_filters(filters: dict) -> tuple[list[str], list[Any]]:
    f = normalize_filters(filters)
    where: list[str] = []
    params: list[Any] = []

    def add(clause: str, values: list[Any] | None = None) -> None:
        where.append(clause)
        if values:
            params.extend(values)

    def tag_exists(kind: str | None, name: str) -> None:
        if kind is None:
            add(
                "EXISTS (SELECT 1 FROM work_tags t WHERE t.work_id = w.id "
                "AND t.kind IN ('fandom','character','relationship','freeform') "
                "AND t.name COLLATE NOCASE = ?)",
                [name],
            )
        else:
            add(
                "EXISTS (SELECT 1 FROM work_tags t WHERE t.work_id = w.id "
                "AND t.kind = ? AND t.name COLLATE NOCASE = ?)",
                [kind, name],
            )

    def tag_excludes(kind: str | None, name: str) -> None:
        if kind is None:
            add(
                "NOT EXISTS (SELECT 1 FROM work_tags t WHERE t.work_id = w.id "
                "AND t.name COLLATE NOCASE = ?)",
                [name],
            )
        else:
            add(
                "NOT EXISTS (SELECT 1 FROM work_tags t WHERE t.work_id = w.id "
                "AND t.kind = ? AND t.name COLLATE NOCASE = ?)",
                [kind, name],
            )

    if f["query"]:
        like = _escape_like(f["query"])
        add(
            "(w.title LIKE ? ESCAPE '\\' OR COALESCE(w.summary, '') LIKE ? ESCAPE '\\' "
            "OR EXISTS (SELECT 1 FROM work_tags t WHERE t.work_id = w.id "
            "AND t.name LIKE ? ESCAPE '\\'))",
            [like, like, like],
        )
    if f["title"]:
        add("w.title LIKE ? ESCAPE '\\'", [_escape_like(f["title"])])
    if f["creators"]:
        add(
            "EXISTS (SELECT 1 FROM work_tags t WHERE t.work_id = w.id AND t.kind = 'author' "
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

    if f["rating_id"] and rating_name(f["rating_id"]):
        tag_exists("rating", rating_name(f["rating_id"]) or "")
    for warning_id in f["archive_warning_ids"]:
        name = warning_name(warning_id)
        if name:
            tag_exists("warning", name)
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
            tag_excludes("warning", name)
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
            "EXISTS (SELECT 1 FROM files fi WHERE fi.work_id = w.id AND fi.format = ?)",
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
            add(f"{date_col} >= ?", [cutoff])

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

    return where, params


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
    "downloaded_at": "w.first_downloaded_at",
    "fandom": "w.fandoms COLLATE NOCASE",
    "chapters": "w.chapters_current",
}


def list_works(
    conn: sqlite3.Connection,
    filters: dict | None = None,
    page: int = 1,
    per_page: int = 20,
) -> dict:
    f = normalize_filters(filters)
    page = max(1, int(page or f.get("page") or 1))
    per_page = max(1, min(100, int(per_page or 20)))
    where, params = _build_filters(f)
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
        order_sql = f"{column} {direction.upper()}, w.id DESC"
    else:
        order_sql = f"COALESCE(w.updated_at, w.published_at) {direction.upper()}, w.id DESC"

    offset = (page - 1) * per_page
    rows = conn.execute(
        f"SELECT w.* FROM works w {where_sql} ORDER BY {order_sql} LIMIT ? OFFSET ?",
        [*params, per_page, offset],
    ).fetchall()
    work_ids = [row["id"] for row in rows]
    files_map = _files_by_work(conn, work_ids)
    progress_map = progress_for_works(conn, work_ids)
    works = []
    for row in rows:
        work = _row_to_work(row, files_map.get(row["id"], []))
        work["progress"] = progress_map.get(row["id"])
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


def facets(conn: sqlite3.Connection) -> dict:
    result: dict[str, Any] = {}
    for kind, key in (
        ("fandom", "fandoms"),
        ("author", "authors"),
        ("character", "characters"),
        ("relationship", "relationships"),
        ("freeform", "freeform"),
        ("warning", "warnings"),
        ("category", "categories"),
        ("rating", "ratings"),
    ):
        rows = conn.execute(
            "SELECT name, COUNT(*) AS count FROM work_tags WHERE kind = ? "
            "GROUP BY name ORDER BY count DESC, name COLLATE NOCASE LIMIT 300",
            (kind,),
        ).fetchall()
        result[key] = [{"name": row["name"], "count": row["count"]} for row in rows]
    rows = conn.execute(
        "SELECT language, language_code, COUNT(*) AS count FROM works "
        "WHERE language IS NOT NULL GROUP BY language, language_code ORDER BY count DESC LIMIT 200"
    ).fetchall()
    result["languages"] = [
        {"name": row["language"], "code": row["language_code"], "count": row["count"]}
        for row in rows
    ]
    rows = conn.execute(
        "SELECT format, COUNT(*) AS count FROM files GROUP BY format ORDER BY format"
    ).fetchall()
    result["formats"] = [{"name": row["format"], "count": row["count"]} for row in rows]
    result["total_works"] = conn.execute("SELECT COUNT(*) AS c FROM works").fetchone()["c"]
    return result


# -------------------------------------------------------------------- presets
def list_presets(conn: sqlite3.Connection) -> list[dict]:
    rows = conn.execute(
        "SELECT id, name, filters, created_at FROM presets ORDER BY name COLLATE NOCASE"
    )
    return [
        {
            "id": row["id"],
            "name": row["name"],
            "filters": db.json_loads(row["filters"], {}),
            "created_at": row["created_at"],
        }
        for row in rows.fetchall()
    ]


def create_preset(conn: sqlite3.Connection, name: str, filters: dict) -> dict:
    name = name.strip()
    if not name:
        raise ValueError("Preset name cannot be empty.")
    normalized = normalize_filters(filters)
    now = db.utcnow()
    cursor = conn.execute(
        "INSERT INTO presets (name, filters, created_at) VALUES (?, ?, ?)",
        (name, db.json_dumps(normalized), now),
    )
    return {"id": cursor.lastrowid, "name": name, "filters": normalized, "created_at": now}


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
