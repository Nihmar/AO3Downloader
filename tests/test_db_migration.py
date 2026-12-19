from __future__ import annotations

import sqlite3
from pathlib import Path

from ao3downloader import db
from ao3downloader.library import store

LEGACY_SCHEMA = """
CREATE TABLE works (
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
CREATE TABLE work_tags (
    work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
    kind TEXT NOT NULL,
    name TEXT NOT NULL,
    PRIMARY KEY (work_id, kind, name)
);
CREATE TABLE files (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    work_id INTEGER NOT NULL REFERENCES works(id) ON DELETE CASCADE,
    format TEXT NOT NULL,
    relative_path TEXT NOT NULL,
    size INTEGER NOT NULL DEFAULT 0,
    downloaded_at TEXT NOT NULL,
    origin TEXT NOT NULL DEFAULT 'ao3',
    UNIQUE(work_id, format)
);
CREATE TABLE jobs (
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
CREATE TABLE job_items (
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
CREATE TABLE presets (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    filters TEXT NOT NULL DEFAULT '{}',
    created_at TEXT NOT NULL
);
CREATE TABLE reading_progress (
    work_id INTEGER PRIMARY KEY REFERENCES works(id) ON DELETE CASCADE,
    chapter_index INTEGER NOT NULL DEFAULT 0,
    scroll_percent REAL NOT NULL DEFAULT 0,
    chapter_title TEXT,
    updated_at TEXT NOT NULL
);
CREATE TABLE settings (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
"""


def test_legacy_database_migration_preserves_ao3_data(tmp_path: Path):
    db_path = tmp_path / "library.db"
    conn = sqlite3.connect(db_path)
    conn.executescript(LEGACY_SCHEMA)
    conn.execute(
        "INSERT INTO works (id, title, authors, fandoms, rating, complete, url, folder, "
        "ao3_updated_at, first_downloaded_at) VALUES "
        "(1001, 'Old Work', '[\"alice\"]', '[\"Example Fandom\"]', 'Explicit', 1, "
        "'https://archiveofourown.org/works/1001', 'Example Fandom/alice/Old Work (1001)', "
        "1700000000, '2025-01-01T00:00:00+00:00')"
    )
    conn.execute(
        "INSERT INTO work_tags (work_id, kind, name) VALUES (1001, 'fandom', 'Example Fandom')"
    )
    conn.execute(
        "INSERT INTO files (id, work_id, format, relative_path, size, downloaded_at, origin) "
        "VALUES (7, 1001, 'html', 'Example Fandom/alice/Old Work (1001)/Old Work.html', 42, "
        "'2025-01-01T00:00:00+00:00', 'ao3')"
    )
    conn.execute(
        "INSERT INTO reading_progress (work_id, chapter_index, scroll_percent, chapter_title, "
        "updated_at) VALUES (1001, 2, 45.5, 'Chapter 3', '2025-01-02T00:00:00+00:00')"
    )
    conn.execute(
        "INSERT INTO presets (id, name, filters, created_at) VALUES "
        "(3, 'Favorites', '{\"query\": \"fluff\"}', '2025-01-01T00:00:00+00:00')"
    )
    conn.execute(
        "INSERT INTO jobs (id, kind, status, total, payload, sort_order, created_at, updated_at) "
        "VALUES (4, 'download', 'queued', 1, '{\"formats\":[\"html\"]}', 4, "
        "'2025-01-01T00:00:00+00:00', '2025-01-01T00:00:00+00:00')"
    )
    conn.execute(
        "INSERT INTO job_items (id, job_id, work_id, title, formats, status, updated_at) "
        "VALUES (9, 4, 1001, 'Old Work', '[\"html\"]', 'queued', '2025-01-01T00:00:00+00:00')"
    )
    conn.execute("INSERT INTO settings (key, value) VALUES ('runtime_settings', '{}')")
    conn.commit()
    conn.close()

    db.init_db(db_path)
    assert (tmp_path / "library.db.bak-multisource").is_file()
    with db.connect(db_path) as migrated:
        assert migrated.execute("PRAGMA user_version").fetchone()[0] == 2
        work = store.get_work(migrated, 1001)
        assert work["source"] == "ao3"
        assert work["title"] == "Old Work"
        assert work["source_meta"] == {}
        assert work["source_updated_at"] == 1700000000
        assert work["folder"] == "Example Fandom/alice/Old Work (1001)"
        assert work["files"][0]["relative_path"].endswith("Old Work.html")
        assert work["files"][0]["origin"] == "ao3"
        assert work["progress"]["chapter_index"] == 2
        assert work["progress"]["scroll_percent"] == 45.5
        file_row = migrated.execute("SELECT id, source FROM files WHERE format = 'html'").fetchone()
        assert file_row["id"] == 7 and file_row["source"] == "ao3"
        job = migrated.execute("SELECT source, sort_order FROM jobs WHERE id = 4").fetchone()
        assert job["source"] == "ao3" and job["sort_order"] == 4
        item = migrated.execute("SELECT source FROM job_items WHERE id = 9").fetchone()
        assert item["source"] == "ao3"
        presets = store.list_presets(migrated)
        assert presets[0]["id"] == 3 and presets[0]["source"] == "ao3"
        assert store.get_setting(migrated, "runtime_settings") == "{}"

        # Same numeric ID from FFN coexists with AO3 without collisions.
        store.upsert_work(
            migrated,
            {
                "source": "ffn",
                "id": 1001,
                "title": "FFN Work",
                "authors": ["bob"],
                "fandoms": ["Other Fandom"],
                "rating": "T",
                "genres": ["Romance"],
                "complete": False,
                "url": "https://www.fanfiction.net/s/1001/1/FFN-Work",
            },
        )
        store.record_file(
            migrated,
            source="ffn",
            work_id=1001,
            fmt="html",
            relative_path="FanFiction.net/Other Fandom/bob/FFN Work (1001)/FFN Work.html",
            size=10,
        )
        assert store.get_work(migrated, source="ao3", work_id=1001)["title"] == "Old Work"
        assert store.get_work(migrated, source="ffn", work_id=1001)["title"] == "FFN Work"
        result = store.list_works(migrated, {"source": "ffn"})
        assert [w["title"] for w in result["works"]] == ["FFN Work"]
        assert [w["id"] for w in store.list_works(migrated, {"query": "Old Work"})["works"]] == [
            1001
        ]
        assert store.delete_work(migrated, source="ffn", work_id=1001) is True
        assert store.get_work(migrated, source="ao3", work_id=1001) is not None
        assert store.delete_work(migrated, 1001) is True
        assert migrated.execute("SELECT COUNT(*) FROM files").fetchone()[0] == 0

    # Re-running init_db is idempotent and does not create another migration.
    db.init_db(db_path)
    with db.connect(db_path) as conn:
        assert conn.execute("PRAGMA user_version").fetchone()[0] == 2
