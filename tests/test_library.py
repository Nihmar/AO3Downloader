from __future__ import annotations

import sqlite3
from pathlib import Path

import pytest

from ao3downloader import db
from ao3downloader.ao3 import build_search_url, normalize_filters, parse_search_url
from ao3downloader.library import store
from ao3downloader.library.paths import (
    filename_for_format,
    folder_for_work,
    safe_join,
    sanitize_component,
)


def make_work(**overrides) -> dict:
    work = {
        "id": 1001,
        "title": "The First Work",
        "authors": ["alice"],
        "fandoms": ["Example Fandom", "Other Fandom"],
        "rating": "Explicit",
        "archive_warnings": ["Graphic Depictions Of Violence"],
        "categories": ["M/M"],
        "characters": ["Alice"],
        "relationships": ["A/B"],
        "additional_tags": ["Hurt/Comfort"],
        "language": "English",
        "language_code": "en",
        "word_count": 12345,
        "chapters_current": 3,
        "chapters_total": 3,
        "complete": True,
        "summary": "A summary of the first work.",
        "kudos": 200,
        "hits": 4000,
        "bookmarks": 30,
        "comments": 10,
        "published_at": "2025-12-01",
        "updated_at": "2025-12-15",
        "ao3_updated_at": 1700000000,
        "restricted": False,
        "url": "https://archiveofourown.org/works/1001",
    }
    work.update(overrides)
    return work


@pytest.fixture
def conn(tmp_path: Path):
    db_path = tmp_path / "library.db"
    db.init_db(db_path)
    with db.connect(db_path) as connection:
        store.upsert_work(connection, make_work())
        store.upsert_work(
            connection,
            make_work(
                id=1002,
                title="Work in Progress",
                authors=["bob"],
                fandoms=["Example Fandom"],
                rating="Teen And Up Audiences",
                archive_warnings=["No Archive Warnings Apply"],
                categories=["F/M"],
                characters=[],
                relationships=["A/B"],
                additional_tags=["Fluff"],
                word_count=500,
                chapters_current=1,
                chapters_total=5,
                complete=False,
                summary=None,
                kudos=5,
                hits=20,
                bookmarks=None,
                comments=None,
                published_at="2025-11-01",
                updated_at="2025-11-01",
                ao3_updated_at=1700000100,
                restricted=True,
            ),
        )
        store.record_file(connection, 1001, "html", "f/a/title/w.html", 100)
        store.record_file(connection, 1001, "epub", "f/a/title/w.epub", 200)
        store.record_file(connection, 1001, "html", "f/a/title/w2.html", 150)
        store.record_file(connection, 1002, "html", "f/b/title2/w.html", 50)
        yield connection


def names(result: dict) -> list[int]:
    return [w["id"] for w in result["works"]]


def test_list_works_default_sort_and_files(conn):
    result = store.list_works(conn)
    assert result["total"] == 2
    assert names(result) == [1001, 1002]
    first = result["works"][0]
    assert first["complete"] is True
    assert first["authors"] == ["alice"]
    assert [(f["format"], f["relative_path"]) for f in first["files"]] == [
        ("epub", "f/a/title/w.epub"),
        ("html", "f/a/title/w2.html"),
    ]


@pytest.mark.parametrize(
    ("filters", "expected"),
    [
        ({"fandom_names": ["Example Fandom"]}, [1001, 1002]),
        ({"fandom_names": ["Other Fandom"]}, [1001]),
        ({"rating_id": "13"}, [1001]),
        ({"rating_id": "11"}, [1002]),
        ({"archive_warning_ids": ["17"]}, [1001]),
        ({"category_ids": ["23"]}, [1001]),
        ({"category_ids": ["22"]}, [1002]),
        ({"complete": "T"}, [1001]),
        ({"complete": "F"}, [1002]),
        ({"query": "fluff"}, [1002]),
        ({"query": "summary"}, [1001]),
        ({"query": "hurt/comfort"}, [1001]),
        ({"freeform_names": ["Hurt/Comfort"]}, [1001]),
        ({"excluded_tag_names": ["Fluff"]}, [1001]),
        ({"exclude_freeform_names": ["Fluff"]}, [1001]),
        ({"exclude_rating_ids": ["13"]}, [1002]),
        ({"exclude_fandom_names": ["Other Fandom"]}, [1002]),
        ({"format": "epub"}, [1001]),
        ({"format": "html"}, [1001, 1002]),
        ({"crossover": "T"}, [1001]),
        ({"crossover": "F"}, [1002]),
        ({"word_count": ">1000"}, [1001]),
        ({"words_from": "100", "words_to": "1000"}, [1002]),
        ({"date_from": "2025-12-01"}, [1001]),
        ({"date_to": "2025-11-30"}, [1002]),
        ({"creators": "ali"}, [1001]),
        ({"language_id": "en"}, [1001, 1002]),
        ({"single_chapter": True}, [1002]),
        ({"hits": ">1000"}, [1001]),
        ({"title": "progress"}, [1002]),
        ({"query": "100%_no_match"}, []),
    ],
)
def test_list_works_filters(conn, filters, expected):
    result = store.list_works(conn, filters)
    assert sorted(names(result)) == sorted(expected)


def test_list_works_sort_and_pagination(conn):
    result = store.list_works(conn, {"sort_column": "title_to_sort_on", "sort_direction": "asc"})
    assert names(result) == [1001, 1002]
    result = store.list_works(conn, {"sort_column": "title_to_sort_on", "sort_direction": "desc"})
    assert names(result) == [1002, 1001]
    result = store.list_works(conn, {"sort_column": "word_count"}, per_page=1, page=2)
    assert result["total"] == 2
    assert names(result) == [1002]
    assert result["pages"] == 2
    assert result["page"] == 2


def test_facets(conn):
    data = store.facets(conn)
    assert data["total_works"] == 2
    fandom_counts = {item["name"]: item["count"] for item in data["fandoms"]}
    assert fandom_counts["Example Fandom"] == 2
    assert fandom_counts["Other Fandom"] == 1
    assert {item["name"] for item in data["formats"]} == {"html", "epub"}
    assert data["ratings"][0]["name"] in {"Explicit", "Teen And Up Audiences"}


def test_presets(conn):
    created = store.create_preset(conn, "My Preset", {"fandom_names": ["Example Fandom"]})
    assert created["name"] == "My Preset"
    assert created["filters"]["fandom_names"] == ["Example Fandom"]
    presets = store.list_presets(conn)
    assert len(presets) == 1
    with pytest.raises(sqlite3.IntegrityError):
        store.create_preset(conn, "My Preset", {})
    assert store.delete_preset(conn, created["id"]) is True
    assert store.delete_preset(conn, created["id"]) is False


def test_delete_work_and_file(conn):
    file_row = store.delete_file_record(conn, 1001, "epub")
    assert file_row["format"] == "epub"
    work = store.get_work(conn, 1001)
    assert [f["format"] for f in work["files"]] == ["html"]
    assert store.delete_work(conn, 1002) is True
    assert store.get_work(conn, 1002) is None
    assert store.get_work(conn, 1001) is not None


def test_paths():
    assert sanitize_component('a/b\\c:d*e?"f<g>h|i', "fallback") == "a b c d e f g h i"
    assert sanitize_component("  ..  ", "fallback") == "fallback"
    assert sanitize_component("x" * 200, "fallback", max_length=20) == "x" * 20
    work = make_work(title="Title/With:Bad*Chars", authors=["A/B"], fandoms=["Fan/dom"])
    folder = folder_for_work(work)
    assert folder == "Fan dom/A B/Title With Bad Chars (1001)"
    assert filename_for_format("Title/With:Bad*Chars", 1001, "html") == "Title With Bad Chars.html"
    base = Path("/tmp/base")
    assert safe_join(base, "a/b") == Path("/tmp/base/a/b")
    with pytest.raises(ValueError):
        safe_join(base, "../escape")


def test_filter_url_roundtrip():
    # Keeps the imported helpers exercised alongside library tests.
    url = build_search_url({"query": "test", "single_chapter": True})
    parsed = parse_search_url(url)
    assert parsed["query"] == "test"
    assert parsed["single_chapter"] is True
    assert normalize_filters({})["page"] == 1


def test_library_only_sorts_are_applied(conn):
    ids = [1001, 1002, 1003]
    asc = store.list_works(conn, {"sort_column": "chapters", "sort_direction": "asc"})
    desc = store.list_works(conn, {"sort_column": "chapters", "sort_direction": "desc"})
    chapters = [work["chapters_current"] or 0 for work in asc["works"]]
    assert asc["filters"]["sort_column"] == "chapters"
    assert chapters == sorted(chapters) and len(set(chapters)) > 1
    assert [w["id"] for w in asc["works"]] != [w["id"] for w in desc["works"]]
    for work_id, day in zip(ids, ("03", "01", "02"), strict=True):
        store.upsert_work(conn, make_work(id=work_id))
        store.record_file(
            conn,
            source="ao3",
            work_id=work_id,
            fmt="html",
            relative_path=f"{work_id}.html",
            size=1,
            downloaded_at=f"2026-01-{day}T00:00:00Z",
        )
    result = store.list_works(
        conn, {"sort_column": "downloaded_at", "sort_direction": "desc", "format": "html"}
    )
    assert [w["id"] for w in result["works"]] == [1001, 1003, 1002]


def test_relative_dates_and_renamed_underage_warning(conn):
    old = make_work(id=1, updated_at="2001-01-01", archive_warnings=["Underage"])
    new = make_work(id=2, updated_at="2999-01-01", archive_warnings=["Underage Sex"])
    store.upsert_work(conn, old)
    store.upsert_work(conn, new)

    def ids(filters):
        return {w["id"] for w in store.list_works(conn, filters)["works"]} & {1, 2}

    assert ids({"revised_at": "< 2 weeks ago"}) == {2}
    assert ids({"revised_at": "> 2 weeks ago"}) == {1}
    assert ids({"revised_at": "< 99999999999 years ago"}) == {1, 2}
    assert ids({"archive_warning_ids": ["20"]}) == {1, 2}
    assert ids({"exclude_archive_warning_ids": ["20"]}) == set()


def test_sanitize_component_bytes_and_reserved_names():
    assert len(sanitize_component("漢" * 100, "x", max_length=100).encode()) <= 200
    assert sanitize_component("CON", "x") == "_CON"
    assert sanitize_component("Conquest", "x") == "Conquest"


def test_duplicate_groups_suggest_only_real_copies(conn):
    def add(work_id, title, words, **extra):
        work = make_work(id=work_id, title=title, word_count=words, **extra)
        store.upsert_work(conn, work)

    # Cross-posted: slightly different count, punctuation and case.
    add(1, "Dark Lord's Fall!", 10000)
    add(2, "dark lord’s fall", 10400, source="ffn")
    # Same title and author, but the longer one is probably another story.
    add(3, "Drabble", 100)
    add(4, "Drabble", 5000)
    # A copy being read is the one to keep, even if it is not the AO3 one.
    add(5, "Half Read", 900)
    add(6, "Half Read", 900, source="ffn")
    store.save_progress(conn, source="ffn", work_id=6, chapter_index=0, scroll_percent=10)
    # Never duplicates: other author, other language, anonymous works.
    add(7, "Same Name", 700)
    add(8, "Same Name", 700, authors=["bob"])
    add(9, "Same Name", 700, language="Italiano")
    add(10, "Love", 811, authors=["Anonymous"])
    add(11, "Love", 835, authors=["Anonymous"])

    found = [
        [(work["id"], work["likely"]) for work in works] for works in store.duplicate_groups(conn)
    ]
    assert found == [
        [(1, False), (2, True)],
        [(6, False), (5, True)],
        [(4, False), (3, False)],
    ]
