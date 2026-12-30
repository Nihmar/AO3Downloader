from __future__ import annotations

import io
import json
import threading
import zipfile
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import pytest

from ao3downloader.ao3.errors import InvalidURL, WorkNotFoundError
from ao3downloader.config import Settings
from ao3downloader.library import storage
from ao3downloader.library.epub import build_epub_bytes
from ao3downloader.sources.wattpad import (
    WattpadClient,
    build_assembled_html,
    parse_wattpad_html,
)
from ao3downloader.sources.wattpad import filters as wattpad_filters

FIXTURES = Path(__file__).parent / "fixtures"


def fixture(name: str) -> str:
    return (FIXTURES / name).read_text(encoding="utf-8")


class MockWattpad:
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
def wattpad_server(handler):
    server = MockWattpad()
    server.handler = handler
    try:
        yield server
    finally:
        server.close()


def make_client(tmp_path: Path, base_url: str) -> WattpadClient:
    settings = Settings(
        data_dir=tmp_path,
        wattpad_enabled=True,
        wattpad_base_url=base_url,
        wattpad_min_interval=0,
        wattpad_timeout=5,
        wattpad_retries=0,
        timeout=5,
        retries=0,
    )
    return WattpadClient(settings)


def test_wattpad_filters_urls_and_parse_url():
    normalized = wattpad_filters.normalize_filters(
        {"query": "harry", "category": "Romance", "page": 2}
    )
    assert normalized == {
        "source": "wattpad",
        "query": "harry",
        "category_id": "4",
        "page": 2,
    }
    url = wattpad_filters.build_search_url(normalized)
    assert "/api/v3/stories?" in url
    assert "query=harry" in url
    assert "category=4" in url
    assert "offset=20" in url
    assert "limit=20" in url
    assert wattpad_filters.category_names([4, 6, 0]) == ["Romance", "Fanfiction"]

    parsed = wattpad_filters.parse_url("https://www.wattpad.com/story/9001-wattpad-test-story")
    assert parsed == {"kind": "work", "source": "wattpad", "work_id": 9001}
    search = wattpad_filters.parse_url("https://www.wattpad.com/search/harry")
    assert search["kind"] == "search"
    assert search["query"] == "harry"
    with pytest.raises(InvalidURL):
        wattpad_filters.parse_url("https://www.wattpad.com/7001-chapter-one")
    with pytest.raises(InvalidURL):
        wattpad_filters.parse_url("https://example.org/story/9001")


def test_wattpad_client_search_fetch_download_and_errors(tmp_path):
    def handler(req):
        if req["path"] == "/api/v3/stories":
            if req["query"].get("query") != ["harry"]:
                return 400, {"Content-Type": "application/json"}, json.dumps({"error": "bad"})
            return 200, {"Content-Type": "application/json"}, fixture("wattpad_search.json")
        if req["path"] == "/api/v3/stories/9001":
            return 200, {"Content-Type": "application/json"}, fixture("wattpad_story.json")
        if req["path"] == "/apiv2/storytext":
            part_id = req["query"].get("id", [""])[0]
            if part_id == "7001":
                return 200, {"Content-Type": "text/html"}, fixture("wattpad_chapter1.html")
            if part_id == "7002":
                return 200, {"Content-Type": "text/html"}, fixture("wattpad_chapter2.html")
            return 404, {}, "not found"
        if req["path"] == "/api/v3/stories/404":
            return (
                400,
                {"Content-Type": "application/json"},
                json.dumps({"error_type": "NotFound", "message": "Story not found"}),
            )
        return 404, {}, "not found"

    with wattpad_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        with pytest.raises(ValueError, match="require keywords or a category"):
            client.search({})
        result = client.search({"query": "harry"})
        assert result["source"] == "wattpad"
        assert result["total"] == 1
        assert result["per_page"] == 20
        work = result["works"][0]
        assert work["id"] == 9001
        assert work["title"] == "Wattpad Test Story"
        assert work["authors"] == ["Writer A"]
        assert work["fandoms"] == ["Fanfiction"]
        assert work["additional_tags"] == ["harrypotter", "fluff"]
        assert work["word_count"] == 1234
        assert work["chapters_total"] == 2
        assert work["complete"] is True

        fetch = client.fetch_work(9001)
        assert fetch["source"] == "wattpad"
        assert fetch["formats"] == ["html"]
        assert fetch["chapter_count"] == 2
        assert fetch["wattpad_url"].startswith("https://www.wattpad.com/story/9001")
        assert fetch["cover"] == "https://img.wattpad.com/cover/9001.jpg"
        assert [part["id"] for part in fetch["parts"]] == [7001, 7002]

        destination = tmp_path / "story.html"
        progress_events = []
        size = client.download_work_file_with_progress(
            fetch,
            "html",
            destination,
            progress=lambda done, total, title: progress_events.append((done, total, title)),
        )
        assert size == destination.stat().st_size
        assert progress_events == [(1, 2, "Chapter One"), (2, 2, "Chapter Two")]
        stored = destination.read_text(encoding="utf-8")
        assert "First chapter text" in stored and "Second chapter text" in stored
        assert "https://img.wattpad.com/cover/9001.jpg" in stored
        assert "https://img.wattpad.com/inline-one.jpg" in stored
        assert "https://img.wattpad.com/inline-two.jpg" in stored
        with pytest.raises(ValueError, match="Only HTML"):
            client.download_work_file(fetch, "epub", tmp_path / "story.epub")
        with pytest.raises(WorkNotFoundError):
            client.fetch_work(404)
        assert client.autocomplete("fandom", "harry") == []
        client.close()


def test_wattpad_book_parsing_and_epub_includes_images(tmp_path):
    work = {
        "source": "wattpad",
        "id": 9001,
        "title": "Wattpad Test Story",
        "authors": ["Writer A"],
        "fandoms": ["Fanfiction"],
        "additional_tags": ["harrypotter", "fluff"],
        "language": "English",
        "language_code": "en",
        "word_count": 1234,
        "chapters_current": 2,
        "chapters_total": 2,
        "complete": True,
        "summary": "A short summary.",
        "cover": "https://img.wattpad.com/cover/9001.jpg",
        "published_at": "2025-01-02",
        "updated_at": "2025-01-05",
        "url": "https://www.wattpad.com/story/9001-wattpad-test-story",
        "source_meta": {"categories": ["Fanfiction"], "tags": ["harrypotter"]},
    }
    chapters = [
        {"title": "Chapter One", "html": fixture("wattpad_chapter1.html")},
        {"title": "Chapter Two", "html": fixture("wattpad_chapter2.html")},
    ]
    assembled = build_assembled_html(work, chapters)
    book = parse_wattpad_html(assembled, work_id=9001)
    assert book.profile == "wattpad"
    assert book.title == "Wattpad Test Story"
    assert book.authors == ["Writer A"]
    assert book.fandoms == ["Fanfiction"]
    assert book.additional_tags == ["harrypotter", "fluff"]
    assert book.summary == "A short summary."
    assert "https://img.wattpad.com/cover/9001.jpg" in book.intro_html
    assert len(book.chapters) == 2
    assert [chapter.title for chapter in book.chapters] == ["Chapter One", "Chapter Two"]
    assert "https://img.wattpad.com/inline-one.jpg" in book.chapters[0].html
    assert "https://img.wattpad.com/inline-two.jpg" in book.chapters[1].html

    fetched: list[str] = []

    def fetch(url: str):
        fetched.append(url)
        return (b"\x89PNG\r\n\x1a\npng", "png")

    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=fetch)
    assert set(fetched) == {
        "https://img.wattpad.com/cover/9001.jpg",
        "https://img.wattpad.com/inline-one.jpg",
        "https://img.wattpad.com/inline-two.jpg",
    }
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        names = archive.namelist()
        assert any(name.startswith("OEBPS/images/") for name in names)
        title = archive.read("OEBPS/text/note-1.xhtml").decode("utf-8")
        first = archive.read("OEBPS/text/note-2.xhtml").decode("utf-8")
        assert "../images/" in title
        assert "../images/" in first


def test_wattpad_app_search_download_library_reader_and_epub(tmp_path, monkeypatch):
    import time

    from fastapi.testclient import TestClient

    from ao3downloader import db
    from ao3downloader.app import create_app
    from ao3downloader.library import epub as epub_lib
    from ao3downloader.library import store

    def handler(req):
        if req["path"] == "/api/v3/stories":
            return 200, {"Content-Type": "application/json"}, fixture("wattpad_search.json")
        if req["path"] == "/api/v3/stories/9001":
            return 200, {"Content-Type": "application/json"}, fixture("wattpad_story.json")
        if req["path"] == "/apiv2/storytext":
            part_id = req["query"].get("id", [""])[0]
            if part_id == "7001":
                return 200, {"Content-Type": "text/html"}, fixture("wattpad_chapter1.html")
            if part_id == "7002":
                return 200, {"Content-Type": "text/html"}, fixture("wattpad_chapter2.html")
        return 404, {}, "not found"

    monkeypatch.setattr(
        epub_lib.EpubImageFetcher,
        "fetch",
        lambda self, url: (b"\x89PNG\r\n\x1a\n" + url.encode(), "png"),
    )
    with wattpad_server(handler) as srv:
        settings = Settings(
            data_dir=tmp_path,
            min_interval=0,
            retries=0,
            ffn_enabled=False,
            wattpad_enabled=True,
            wattpad_base_url=srv.base_url,
            wattpad_min_interval=0,
            wattpad_retries=0,
            concurrency=1,
            job_workers=1,
            wattpad_concurrency=1,
            wattpad_job_workers=1,
        )
        app = create_app(settings)
        with TestClient(app) as api:
            meta = api.get("/api/meta").json()
            sources = {entry["id"]: entry for entry in meta["sources"]}
            assert sources["wattpad"]["enabled"] is True
            assert sources["wattpad"]["capabilities"]["chapter_progress"] is True

            parsed = api.post(
                "/api/search/parse-url",
                json={"url": "https://www.wattpad.com/story/9001-wattpad-test-story"},
            ).json()
            assert parsed == {"kind": "work", "source": "wattpad", "work_id": 9001}

            search = api.post(
                "/api/search",
                json={"source": "wattpad", "filters": {"query": "harry"}},
            )
            assert search.status_code == 200, search.text
            found = search.json()
            assert found["source"] == "wattpad"
            assert found["total"] == 1
            assert found["works"][0]["fandoms"] == ["Fanfiction"]

            work = api.get("/api/sources/wattpad/work/9001").json()
            assert work["source"] == "wattpad"
            assert work["chapter_count"] == 2
            assert work["wattpad_url"].startswith("https://www.wattpad.com/story/9001")

            response = api.post(
                "/api/downloads",
                json={"source": "wattpad", "work_ids": [9001], "formats": ["html"]},
            )
            assert response.status_code == 202, response.text
            job_id = response.json()["id"]
            deadline = time.time() + 5
            while time.time() < deadline:
                job = api.get(f"/api/jobs/{job_id}").json()
                if job["status"] in {"completed", "partial", "failed"}:
                    break
                time.sleep(0.02)
            assert job["status"] == "completed", job
            assert job["source"] == "wattpad"
            assert job["items"][0]["status"] == "done"
            assert job["items"][0]["message"] == "Chapter 2/2: Chapter Two"
            html_path = (
                settings.downloads_dir
                / "Wattpad"
                / "Fanfiction"
                / "Writer A"
                / "Wattpad Test Story (9001)"
                / "Wattpad Test Story.html"
            )
            stored = storage.read(html_path).decode("utf-8")
            assert "https://img.wattpad.com/inline-one.jpg" in stored
            assert "https://img.wattpad.com/cover/9001.jpg" in stored

            library = api.post(
                "/api/library/search",
                json={"source": "wattpad", "filters": {"fandom_names": ["Fanfiction"]}},
            ).json()
            assert library["total"] == 1
            pub = library["works"][0]
            assert pub["source"] == "wattpad"
            assert pub["files"][0]["open_url"] == "/api/library/works/wattpad/9001/files/html"

            reader = api.get("/api/library/works/wattpad/9001/reader").json()
            assert reader["title"] == "Wattpad Test Story"
            assert len(reader["chapters"]) == 2
            assert "https://img.wattpad.com/cover/9001.jpg" in reader["intro_html"]
            assert "https://img.wattpad.com/inline-one.jpg" in reader["chapters"][0]["html"]
            assert "https://img.wattpad.com/inline-two.jpg" in reader["chapters"][1]["html"]

            convert = api.post(
                "/api/library/convert-epub",
                json={"source": "wattpad", "work_ids": [9001]},
            )
            assert convert.status_code == 202, convert.text
            convert_id = convert.json()["id"]
            deadline = time.time() + 5
            while time.time() < deadline:
                convert_job = api.get(f"/api/jobs/{convert_id}").json()
                if convert_job["status"] in {"completed", "partial", "failed"}:
                    break
                time.sleep(0.02)
            assert convert_job["status"] == "completed", convert_job
            with db.connect(settings.db_path) as conn:
                saved = store.get_work(conn, source="wattpad", work_id=9001)
            epub_file = next(file for file in saved["files"] if file["format"] == "epub")
            epub_path = settings.downloads_dir / epub_file["relative_path"]
            with zipfile.ZipFile(io.BytesIO(storage.read(epub_path))) as archive:
                names = archive.namelist()
                image_names = [name for name in names if name.startswith("OEBPS/images/")]
                assert len(image_names) == 3
                first = archive.read("OEBPS/text/note-2.xhtml").decode("utf-8")
                assert "../images/" in first
        app.state.manager.stop()
        app.state.registry.close()
