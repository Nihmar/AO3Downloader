from __future__ import annotations

import io
import threading
import zipfile
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import pytest

from ao3downloader.ao3 import AO3RateLimited, InvalidURL
from ao3downloader.config import Settings
from ao3downloader.library.epub import build_epub_bytes
from ao3downloader.sources.ffn import (
    FFNBlockedError,
    FFNClient,
    build_assembled_html,
    parse_category_catalog,
    parse_ffn_html,
)
from ao3downloader.sources.ffn import filters as ffn_filters
from ao3downloader.sources.ffn import parsers as ffn_parsers

FIXTURES = Path(__file__).parent / "fixtures"


def fixture(name: str) -> str:
    return (FIXTURES / name).read_text(encoding="utf-8")


class MockFFN:
    def __init__(self) -> None:
        self.requests: list[dict] = []
        self.handler = lambda req: (404, {}, "not found")
        outer = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *args):
                return

            def _handle(self):
                split = urlsplit(self.path)
                req = {
                    "method": self.command,
                    "path": split.path,
                    "query": parse_qs(split.query),
                    "headers": {k.lower(): v for k, v in self.headers.items()},
                }
                outer.requests.append(req)
                status, headers, payload = outer.handler(req)
                if isinstance(payload, str):
                    payload = payload.encode("utf-8")
                self.send_response(status)
                for key, value in headers.items():
                    self.send_header(key, value)
                if not any(key.lower() == "content-length" for key in headers):
                    self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                if payload:
                    self.wfile.write(payload)

            do_GET = _handle

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.base_url = f"http://127.0.0.1:{self.server.server_address[1]}"
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def close(self) -> None:
        self.server.shutdown()
        self.server.server_close()


@contextmanager
def ffn_server(handler):
    server = MockFFN()
    server.handler = handler
    try:
        yield server
    finally:
        server.close()


def make_ffn_client(tmp_path: Path, base_url: str, **overrides) -> FFNClient:
    settings = Settings(
        data_dir=tmp_path,
        ffn_enabled=True,
        ffn_base_url=base_url,
        ffn_min_interval=overrides.pop("ffn_min_interval", 0),
        ffn_timeout=overrides.pop("ffn_timeout", 5),
        ffn_retries=overrides.pop("ffn_retries", 0),
        timeout=5,
        retries=0,
    )
    return FFNClient(settings)


def test_ffn_filters_urls_and_parse_url():
    normalized = ffn_filters.normalize_filters(
        {
            "keywords": "test",
            "category_id": "999",
            "genres": ["Hurt/Comfort", "Romance"],
            "rating": "T",
            "status": "complete",
            "language_id": "English",
            "words": "6",
            "sort": "updated",
            "page": 2,
            "character_ids": ["1", "2"],
        }
    )
    assert normalized["query"] == "test"
    assert normalized["category_id"] == "999"
    assert normalized["genres"] == ["Hurt/Comfort", "Romance"]
    assert normalized["rating"] == "T"
    assert normalized["status"] == "complete"
    assert normalized["language_id"] == "1"
    assert normalized["words"] == "6"
    assert normalized["sort"] == "dateupdate"
    url = ffn_filters.build_search_url(normalized)
    assert "keywords=test" in url
    assert "categoryid=999" in url
    assert "genreid1=20" in url and "genreid2=2" in url
    assert "censorid=3" in url
    assert "statusid=2" in url
    assert "languageid=1" in url
    assert "sort=dateupdate" in url
    assert "ppage=2" in url
    # Authoritative FFN language IDs (from combo5.js array_languages).
    assert ffn_filters.language_to_id("Russian") == "10"
    assert ffn_filters.language_to_id("Korean") == "36"
    assert ffn_filters.language_to_id("Indonesian") == "32"
    assert [item["value"] for item in ffn_filters.FFN_SORT_FILTERS] == [
        "",
        "dateupdate",
        "datesubmit",
    ]

    parsed = ffn_filters.parse_url("https://www.fanfiction.net/s/2001/2/Test-Story")
    assert parsed == {
        "kind": "work",
        "source": "ffn",
        "work_id": 2001,
        "chapter": 2,
    }
    category = ffn_filters.parse_url("https://www.fanfiction.net/book/Example-Fandom/")
    assert category["kind"] == "search"
    assert category["source"] == "ffn"
    assert category["category_path"] == "/book/Example-Fandom/"
    assert category["fandom_names"] == ["Example Fandom"]
    search = ffn_filters.parse_url(
        "https://www.fanfiction.net/search/?keywords=test&categoryid=224&type=story"
        "&censorid=4&statusid=2&ppage=3&genreid1=2"
    )
    assert search["query"] == "test"
    assert search["category_id"] == "224"
    assert search["rating"] == "M"
    assert search["status"] == "complete"
    assert search["page"] == 3
    assert search["genres"] == ["Romance"]
    with pytest.raises(InvalidURL):
        ffn_filters.parse_url("https://example.com/s/1/")
    assert ffn_filters.category_id_from_html("<script>var t = {cid1: 999};</script>") == "999"


def test_ffn_parsers_search_story_chapter_and_book():
    works, total = ffn_parsers.parse_search_page(
        fixture("ffn_search.html"), base_url="https://www.fanfiction.net"
    )
    assert total == 2
    assert [work["id"] for work in works] == [2001, 2002]
    first, second = works
    assert first["source"] == "ffn"
    assert first["title"] == "Test Story"
    assert first["authors"] == ["WriterA"]
    assert first["fandoms"] == ["Example Fandom"]
    assert first["rating"] == "T"
    assert first["language"] == "English"
    assert first["language_code"] == "en"
    assert first["genres"] == ["Fantasy", "Adventure"]
    assert first["word_count"] == 1234
    assert first["chapters_current"] == 2
    assert first["chapters_total"] == 2
    assert first["complete"] is True
    assert first["characters"] == ["Alice B.", "Bob C."]
    assert first["summary"] == "A short test summary."
    assert first["published_at"] == "2023-11-14"
    assert first["updated_at"] == "2023-11-16"
    assert first["url"] == "https://www.fanfiction.net/s/2001/1/Test-Story"
    assert first["source_meta"]["favorites"] == 7
    assert first["source_meta"]["follows"] == 3
    assert second["fandoms"] == ["Alpha", "Beta"]
    assert second["genres"] == ["Romance", "Hurt/Comfort"]
    assert second["relationships"] == ["Alice B./Bob C."]
    assert second["characters"] == ["Carol D."]
    assert second["complete"] is False

    parsed = ffn_parsers.parse_story_page(
        fixture("ffn_story.html"), 2001, base_url="https://www.fanfiction.net"
    )
    work = parsed["work"]
    assert work["title"] == "Test Story"
    assert work["authors"] == ["WriterA"]
    assert work["fandoms"] == ["Example Fandom"]
    assert work["complete"] is True
    assert work["chapters_current"] == 2
    assert work["chapters_total"] == 2
    assert [c["title"] for c in parsed["chapters"]] == ["Chapter One", "Chapter Two"]
    assert parsed["slug"] == "Test-Story"
    assert "First chapter text" in parsed["first_chapter"]["html"]
    second_chapter = ffn_parsers.parse_chapter_page(
        fixture("ffn_chapter2.html"),
        2001,
        base_url="https://www.fanfiction.net",
        chapter_index=2,
    )
    assert second_chapter["title"] == "Chapter Two"
    assert "Second chapter text" in second_chapter["html"]

    assembled = build_assembled_html(
        work,
        [
            parsed["first_chapter"],
            {"title": second_chapter["title"], "html": second_chapter["html"]},
        ],
    )
    assert "alert(" not in assembled
    assert "onclick" not in assembled
    book = parse_ffn_html(assembled, work_id=2001)
    assert book.title == "Test Story"
    assert book.authors == ["WriterA"]
    assert book.profile == "ffn"
    assert book.fandoms == ["Example Fandom"]
    assert [chapter.title for chapter in book.chapters] == ["Chapter One", "Chapter Two"]
    assert "First chapter text" in book.chapters[0].html
    assert "Second chapter text" in book.chapters[1].html
    assert "script" not in book.chapters[0].html.lower()
    assert "https://example.org/pixel.png" not in book.chapters[0].html

    epub = build_epub_bytes(book, work_id=2001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(epub)) as archive:
        first_chapter = archive.read("OEBPS/text/note-2.xhtml").decode("utf-8")
        second_xhtml = archive.read("OEBPS/text/note-3.xhtml").decode("utf-8")
        opf = archive.read("OEBPS/content.opf").decode("utf-8")
    assert "First chapter text" in first_chapter
    assert "Second chapter text" in second_xhtml
    assert "<dc:title>Test Story</dc:title>" in opf
    assert "<dc:source>" not in opf


def test_ffn_category_catalog_parsing_and_fandom_search(tmp_path):
    catalog = parse_category_catalog(fixture("ffn_category_popup.html"))
    assert [item["id"] for item in catalog] == [
        "3211",
        "545",
        "224",
        "999",
        "600",
        "1495",
        "15528",
        "1059",
        "28",
    ]
    assert catalog[0] == {"id": "3211", "name": "+Anima", "section": "Anime/Manga"}
    assert catalog[4] == {"id": "600", "name": "Harry Potter & Co", "section": "Books"}
    assert {item["name"] for item in catalog if item["id"] in {"1495", "1059"}} == {"Young Justice"}

    popup_requests = 0

    def handler(req):
        nonlocal popup_requests
        if req["path"] == "/search/" and req["query"].get("popup") == ["1"]:
            popup_requests += 1
            return 200, {"Content-Type": "text/html"}, fixture("ffn_category_popup.html")
        if req["path"] == "/search/":
            return 200, {"Content-Type": "text/html"}, fixture("ffn_search.html")
        return 404, {}, "not found"

    with ffn_server(handler) as srv:
        client = make_ffn_client(tmp_path, srv.base_url)
        results = client.autocomplete("fandom", "young")
        assert results == ["Young Justice (Cartoons)", "Young Justice (Comics)"]
        assert client.autocomplete("fandom", "") == []
        assert client.autocomplete("character", "young") == []
        assert popup_requests == 1

        found = client.search({"query": "test", "fandom_names": ["Example Fandom"]})
        assert found["filters"]["category_id"] == "999"
        assert found["filters"]["fandom_names"] == ["Example Fandom"]
        assert popup_requests == 1
        search_req = next(
            req
            for req in srv.requests
            if req["path"] == "/search/" and req["query"].get("keywords")
        )
        assert search_req["query"]["categoryid"] == ["999"]
        assert search_req["query"]["keywords"] == ["test"]

        category_only = client.search({"fandom_names": ["Harry Potter"]})
        assert category_only["filters"]["category_id"] == "224"
        category_req = next(
            req
            for req in srv.requests
            if req["path"] == "/search/"
            and req["query"].get("categoryid") == ["224"]
            and "keywords" not in req["query"]
        )
        assert category_req["query"]["type"] == ["story"]

        with pytest.raises(ValueError, match="Unknown FanFiction.Net fandom"):
            client.search({"query": "x", "fandom_names": ["Not A Real Fandom"]})
        client.close()


def test_ffn_client_search_fetch_download_and_errors(tmp_path):
    def handler(req):
        if req["path"] == "/search/":
            return 200, {"Content-Type": "text/html"}, fixture("ffn_search.html")
        if req["path"] == "/book/Example-Fandom/":
            return 200, {"Content-Type": "text/html"}, fixture("ffn_category.html")
        if req["path"] == "/s/2001/1/":
            return 200, {"Content-Type": "text/html"}, fixture("ffn_story.html")
        if req["path"] == "/s/2001/2/Test-Story":
            return 200, {"Content-Type": "text/html"}, fixture("ffn_chapter2.html")
        return 404, {}, "not found"

    with ffn_server(handler) as srv:
        client = make_ffn_client(tmp_path, srv.base_url)
        result = client.search({"query": "test", "category_id": "999"})
        assert result["source"] == "ffn"
        assert result["total"] == 2
        assert result["per_page"] == 50
        assert [w["id"] for w in result["works"]] == [2001, 2002]
        search_req = srv.requests[0]
        assert search_req["query"]["keywords"] == ["test"]
        assert search_req["query"]["categoryid"] == ["999"]
        assert search_req["query"]["type"] == ["story"]
        # Cached second call avoids another HTTP request.
        client.search({"query": "test", "category_id": "999"})
        assert len(srv.requests) == 1

        # Category search resolves the numeric category ID once.
        category_result = client.search({"category_path": "/book/Example-Fandom/"})
        assert category_result["source"] == "ffn"
        assert category_result["filters"]["category_id"] == "999"
        assert category_result["per_page"] == 25
        assert any(req["path"] == "/book/Example-Fandom/" for req in srv.requests)

        fetch = client.fetch_work(2001)
        assert fetch["source"] == "ffn"
        assert fetch["formats"] == ["html"]
        assert fetch["chapter_count"] == 2
        assert fetch["work"]["title"] == "Test Story"
        destination = tmp_path / "story.html"
        progress_events = []
        size = client.download_work_file_with_progress(
            fetch,
            "html",
            destination,
            progress=lambda done, total, title: progress_events.append((done, total, title)),
        )
        assert size == destination.stat().st_size
        assert progress_events == [
            (1, 2, "Chapter One"),
            (2, 2, "Chapter Two"),
        ]
        assert any(req["path"] == "/s/2001/2/Test-Story" for req in srv.requests)
        stored = destination.read_text(encoding="utf-8")
        assert "First chapter text" in stored and "Second chapter text" in stored
        book = parse_ffn_html(stored)
        assert len(book.chapters) == 2
        with pytest.raises(Exception, match="not available"):
            client.download_work_file(fetch, "epub", tmp_path / "story.epub")
        client.close()

    def blocked_handler(req):
        return (
            200,
            {"Content-Type": "text/html"},
            "<html><head><title>Just a moment...</title></head><body></body></html>",
        )

    with ffn_server(blocked_handler) as srv:
        client = make_ffn_client(tmp_path, srv.base_url)
        with pytest.raises(FFNBlockedError):
            client.search({"query": "test"})
        client.close()

    def limited_handler(req):
        return 429, {"Retry-After": "1"}, "slow down"

    with ffn_server(limited_handler) as srv:
        client = make_ffn_client(tmp_path, srv.base_url)
        with pytest.raises(AO3RateLimited):
            client.search({"query": "test"})
        client.close()


def test_challenge_detection_ignores_story_text():
    from ao3downloader.sources.base import looks_like_challenge

    assert looks_like_challenge("<html><title>Just a moment...</title>", 200)
    assert looks_like_challenge("<p>captcha</p>", 403)
    assert not looks_like_challenge('<title>Story</title><p>"Just a moment," she said.</p>', 200)


def test_story_phrases_and_characters_next_to_genres():
    html = fixture("ffn_story.html").replace(
        "</body>", "<p>You must be logged in. Story not found.</p></body>"
    )
    assert ffn_parsers.parse_story_page(html, 2001)["work"]["title"]
    from bs4 import BeautifulSoup

    node = BeautifulSoup(
        "<div>Rated: T - English - Romance/Humor - Harry P., Hermione G. - Words: 5</div>",
        "html.parser",
    ).div
    meta = ffn_parsers._parse_meta_node(node)
    assert meta["genres"] == ["Romance", "Humor"]
    assert meta["characters"] == ["Harry P.", "Hermione G."]
