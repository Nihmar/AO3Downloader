from __future__ import annotations

from pathlib import Path

import pytest

from ao3downloader.ao3 import (
    InvalidURL,
    LoginRequiredError,
    build_search_url,
    normalize_filters,
    parse_search_url,
)
from ao3downloader.ao3.parsers import (
    parse_search_page,
    parse_username,
    parse_work_page,
)

FIXTURES = Path(__file__).parent / "fixtures"


def fixture(name: str) -> str:
    return (FIXTURES / name).read_text(encoding="utf-8")


def test_parse_search_page():
    works, total = parse_search_page(fixture("search_results.html"))
    assert total == 42
    assert [w["id"] for w in works] == [1001, 1002]

    first = works[0]
    assert first["title"] == "The First Work"
    assert first["authors"] == ["alice"]
    assert first["fandoms"] == ["Example Fandom", "Other Fandom"]
    assert first["rating"] == "Explicit"
    assert first["archive_warnings"] == ["Graphic Depictions Of Violence"]
    assert first["categories"] == ["M/M"]
    assert first["relationships"] == ["A/B"]
    assert first["characters"] == ["Alice"]
    assert first["additional_tags"] == ["Hurt/Comfort"]
    assert first["summary"] == "A summary of the first work."
    assert first["language"] == "English"
    assert first["language_code"] == "en"
    assert first["word_count"] == 12345
    assert first["chapters_current"] == 3
    assert first["chapters_total"] == 3
    assert first["complete"] is True
    assert first["kudos"] == 200
    assert first["hits"] == 4000
    assert first["bookmarks"] == 30
    assert first["comments"] == 10
    assert first["updated_at"] == "2025-12-15"
    assert first["ao3_updated_at"] == 1700000000
    assert first["restricted"] is False

    second = works[1]
    assert second["title"] == "Work in Progress"
    assert second["rating"] == "Teen And Up Audiences"
    assert second["complete"] is False
    assert second["chapters_current"] == 1
    assert second["chapters_total"] == 5
    assert second["restricted"] is True
    assert second["updated_at"] == "2025-11-01"
    assert second["bookmarks"] is None
    assert second["summary"] is None


def test_parse_search_page_no_results():
    works, total = parse_search_page(
        "<html><body><p>No results found. You may want to edit your search.</p></body></html>"
    )
    assert works == []
    assert total == 0


def test_parse_work_page():
    work, formats = parse_work_page(fixture("work_page.html"), 1001)
    assert work["title"] == "The First Work"
    assert work["authors"] == ["alice", "carol"]
    assert work["rating"] == "Explicit"
    assert work["archive_warnings"] == ["Graphic Depictions Of Violence"]
    assert work["categories"] == ["M/M"]
    assert work["fandoms"] == ["Example Fandom", "Other Fandom"]
    assert work["characters"] == ["Alice"]
    assert work["relationships"] == ["A/B"]
    assert work["additional_tags"] == ["Hurt/Comfort"]
    assert work["language"] == "English"
    assert work["language_code"] == "en"
    assert work["word_count"] == 12345
    assert work["chapters_current"] == 3
    assert work["chapters_total"] == 3
    assert work["complete"] is True
    assert work["restricted"] is True
    assert work["summary"] == "A summary of the first work. Second paragraph."
    assert work["published_at"] == "2025-12-01"
    assert work["updated_at"] == "2025-12-15"
    assert work["ao3_updated_at"] == 1700000000
    assert work["kudos"] == 200 and work["hits"] == 4000
    assert list(formats) == ["html", "epub", "pdf"]
    assert formats["html"].startswith("https://archiveofourown.org/downloads/1001/")
    assert "updated_at=1700000000" in formats["epub"]


def test_parse_work_page_login_required():
    with pytest.raises(LoginRequiredError):
        parse_work_page(fixture("login_required.html"), 1001)


def test_parse_username():
    html = """
    <nav id="greeting" aria-label="User">
      <ul class="user navigation actions">
        <li><a href="/users/ao3downloader_ci">Hi, ao3downloader_ci!</a></li>
      </ul>
    </nav>
    """
    assert parse_username(html) == "ao3downloader_ci"
    assert parse_username('<div id="login"><a href="/users/login">Log In</a></div>') is None


def test_normalize_and_build_search_url():
    filters = normalize_filters(
        {
            "query": "fluff",
            "fandom_names": ["Example Fandom", "Other Fandom"],
            "rating_id": "13",
            "archive_warning_ids": ["17"],
            "category_ids": ["23"],
            "exclude_rating_ids": ["9", "10"],
            "exclude_fandom_names": ["Bad Fandom"],
            "excluded_tag_names": ["Angst"],
            "complete": "T",
            "crossover": "F",
            "single_chapter": True,
            "language_id": "en",
            "sort_column": "revised_at",
            "sort_direction": "asc",
            "page": 2,
        }
    )
    url = build_search_url(filters)
    assert url.startswith("https://archiveofourown.org/works/search?")
    assert "page=2" in url
    assert "work_search%5Brating_ids%5D=13" in url
    assert "work_search%5Barchive_warning_ids%5D%5B%5D=17" in url
    assert "work_search%5Bcategory_ids%5D%5B%5D=23" in url
    assert "exclude_work_search%5Brating_ids%5D%5B%5D=9" in url
    assert "work_search%5Bfandom_names%5D=Example+Fandom%2C+Other+Fandom" in url
    assert "Bad+Fandom" in url and "Angst" in url
    assert "work_search%5Bcomplete%5D=T" in url
    assert "work_search%5Bcrossover%5D=F" in url
    assert "work_search%5Bsingle_chapter%5D=1" in url
    assert "work_search%5Blanguage_id%5D=en" in url
    assert "work_search%5Bsort_column%5D=revised_at" in url
    assert "work_search%5Bsort_direction%5D=asc" in url


def test_parse_search_url_search_and_tag_page():
    filters = parse_search_url(
        "https://archiveofourown.org/works/search?work_search%5Bquery%5D=fluff"
        "&work_search%5Bfandom_names%5D=Example+Fandom%2C+Other+Fandom"
        "&work_search%5Barchive_warning_ids%5D%5B%5D=17"
        "&work_search%5Brating_ids%5D=13"
        "&work_search%5Bcomplete%5D=T&page=3"
    )
    assert filters["kind"] == "search"
    assert filters["query"] == "fluff"
    assert filters["fandom_names"] == ["Example Fandom", "Other Fandom"]
    assert filters["archive_warning_ids"] == ["17"]
    assert filters["rating_id"] == "13"
    assert filters["complete"] == "T"
    assert filters["page"] == 3

    tag_filters = parse_search_url(
        "https://archiveofourown.org/tags/Harry%20Potter%20-%20J*d*%20K*d*%20Rowling/works"
        "?work_search%5Bsort_column%5D=kudos_count&exclude_work_search%5Brating_ids%5D%5B%5D=9"
    )
    assert tag_filters["fandom_names"] == ["Harry Potter - J. K. Rowling"]
    assert tag_filters["sort_column"] == "kudos_count"
    assert tag_filters["exclude_rating_ids"] == ["9"]


def test_parse_search_url_work_and_invalid():
    assert parse_search_url("https://archiveofourown.org/works/12345") == {
        "kind": "work",
        "work_id": 12345,
    }
    assert parse_search_url("/works/123/chapters/456") == {"kind": "work", "work_id": 123}
    with pytest.raises(InvalidURL):
        parse_search_url("https://example.com/works?work_search[query]=x")
    with pytest.raises(InvalidURL):
        parse_search_url("")


def test_story_text_does_not_trigger_error_detection():
    page = fixture("work_page.html").replace(
        "</body>", "<p>Error 404. This work is only available to registered users.</p></body>"
    )
    page = page.replace('class="updated"', 'class="status"')  # AO3's real markup
    work, _formats = parse_work_page(page, 1001)
    assert work["title"] == "The First Work"
    assert work["updated_at"] == "2025-12-15"

    search = fixture("search_results.html").replace("</body>", "<p>No results found</p></body>")
    assert parse_search_page(search)[0]


def test_parse_collection_work_url_and_hash_tag():
    parsed = parse_search_url("https://archiveofourown.org/collections/yule/works/42/navigate")
    assert parsed == {"kind": "work", "work_id": 42}
    tag = parse_search_url("https://archiveofourown.org/tags/*h*1%20Fan/works")
    assert "#1 Fan" in str(tag)
