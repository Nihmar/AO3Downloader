from __future__ import annotations

import copy
import threading
import time
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from ao3downloader.app import create_app
from ao3downloader.config import Settings
from ao3downloader.library import storage
from ao3downloader.sources.ffn import build_assembled_html


def make_ao3_work(work_id: int = 1001, **overrides) -> dict:
    work = {
        "id": work_id,
        "title": "AO3 Work" if work_id == 1001 else "Second AO3 Work",
        "authors": ["alice"],
        "fandoms": ["Example Fandom"],
        "rating": "Explicit",
        "archive_warnings": ["No Archive Warnings Apply"],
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
        "summary": "An AO3 summary.",
        "kudos": 200,
        "hits": 4000,
        "bookmarks": 30,
        "comments": 10,
        "published_at": "2025-12-01",
        "updated_at": "2025-12-15",
        "ao3_updated_at": 1700000000,
        "restricted": False,
        "url": f"https://archiveofourown.org/works/{work_id}",
    }
    work.update(overrides)
    return work


def make_ffn_work(work_id: int = 2001, **overrides) -> dict:
    work = {
        "source": "ffn",
        "id": work_id,
        "title": "FFN Story",
        "authors": ["WriterA"],
        "fandoms": ["Example Fandom"],
        "rating": "T",
        "archive_warnings": [],
        "categories": [],
        "characters": ["Alice B."],
        "relationships": [],
        "additional_tags": [],
        "genres": ["Fantasy"],
        "language": "English",
        "language_code": "en",
        "word_count": 1234,
        "chapters_current": 2,
        "chapters_total": 2,
        "complete": True,
        "summary": "An FFN summary.",
        "kudos": None,
        "hits": None,
        "bookmarks": None,
        "comments": None,
        "published_at": "2023-11-14",
        "updated_at": "2023-11-16",
        "ao3_updated_at": None,
        "source_updated_at": 1700100000,
        "restricted": False,
        "url": f"https://www.fanfiction.net/s/{work_id}/1/Test-Story",
        "source_meta": {
            "rating": "T",
            "language": "English",
            "genres": ["Fantasy"],
            "characters": ["Alice B."],
            "relationships": [],
            "reviews": 5,
            "favorites": 7,
            "follows": 3,
            "updated_ts": 1700100000,
            "published_ts": 1700000000,
            "slug": "Test-Story",
        },
    }
    work.update(overrides)
    return work


class FakeAO3:
    def __init__(self) -> None:
        self.works = {1001: make_ao3_work(1001)}
        self.formats = {1001: ["html"]}
        self.calls: list[tuple] = []
        self.search_calls: list[dict] = []

    def install(self, client) -> None:
        def fetch_work(work_id, *, priority="high"):
            work = copy.deepcopy(self.works[int(work_id)])
            return {
                "work": work,
                "formats": list(self.formats[int(work_id)]),
                "format_urls": {
                    fmt: f"https://archiveofourown.org/downloads/{work_id}/x.{fmt}"
                    for fmt in self.formats[int(work_id)]
                },
                "ao3_url": work["url"],
            }

        def download_to_path(url, destination, fmt, referer=None):
            destination.parent.mkdir(parents=True, exist_ok=True)
            payload = f"{fmt}:{url}".encode()
            destination.write_bytes(payload)
            self.calls.append(("download", fmt, str(destination)))
            return len(payload)

        def download_html_fallback(work_id, destination):
            destination.parent.mkdir(parents=True, exist_ok=True)
            payload = f"<html>fallback {work_id}</html>".encode()
            destination.write_bytes(payload)
            self.calls.append(("fallback", "html", str(destination)))
            return len(payload)

        def search(filters, *, priority="high"):
            self.search_calls.append(dict(filters))
            works = [copy.deepcopy(w) for w in self.works.values()]
            return {
                "works": works,
                "total": len(works),
                "page": int(filters.get("page") or 1),
                "pages": 1 if works else 0,
                "per_page": 20,
                "search_url": "https://archiveofourown.org/works/search?test=1",
                "filters": filters,
            }

        def autocomplete(kind, term):
            return ["Example Fandom"]

        client.fetch_work = fetch_work
        client.download_to_path = download_to_path
        client.download_html_fallback = download_html_fallback
        client.search = search
        client.autocomplete = autocomplete


class FakeFFN:
    def __init__(self) -> None:
        self.works = {2001: make_ffn_work(2001)}
        self.calls: list[tuple] = []
        self.search_calls: list[dict] = []
        self.search_priorities: list[str] = []

    def install(self, client) -> None:
        def fetch_work(work_id, *, priority="high"):
            self.calls.append(("fetch", int(work_id), priority))
            work = copy.deepcopy(self.works[int(work_id)])
            return {
                "source": "ffn",
                "work": work,
                "formats": ["html"],
                "format_urls": {},
                "ffn_url": work["url"],
                "page_url": work["url"],
                "slug": "Test-Story",
                "chapters": [
                    {"index": 1, "title": "Chapter One"},
                    {"index": 2, "title": "Chapter Two"},
                ],
                "first_chapter": {
                    "title": "Chapter One",
                    "html": "<p>First chapter text.</p>",
                },
                "chapter_count": 2,
            }

        def download_work_file(fetch, fmt, destination, *, priority="low"):
            if fmt != "html":
                raise ValueError(f"{fmt} is not available")
            work = fetch["work"]
            html = build_assembled_html(
                work,
                [
                    {"title": "Chapter One", "html": "<p>First chapter text.</p>"},
                    {"title": "Chapter Two", "html": "<p>Second chapter text.</p>"},
                ],
            )
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_text(html, encoding="utf-8")
            self.calls.append(("download", "html", str(destination)))
            return len(html.encode("utf-8"))

        def search(filters, *, priority="high"):
            self.search_calls.append(dict(filters))
            self.search_priorities.append(priority)
            works = [copy.deepcopy(w) for w in self.works.values()]
            return {
                "source": "ffn",
                "works": works,
                "total": len(works),
                "page": int(filters.get("page") or 1),
                "pages": 1 if works else 0,
                "per_page": 50,
                "search_url": "https://www.fanfiction.net/search/?keywords=test",
                "filters": filters,
                "cached": False,
            }

        def parse_url(url):
            from ao3downloader.sources.ffn.filters import parse_url as real_parse_url

            return real_parse_url(url)

        def autocomplete(kind, term):
            return ["Example Fandom"] if kind == "fandom" else []

        def download_work_file_with_progress(
            fetch, fmt, destination, *, priority="low", progress=None
        ):
            if progress:
                progress(1, 2, "Chapter One")
                progress(2, 2, "Chapter Two")
            return download_work_file(fetch, fmt, destination, priority=priority)

        client.fetch_work = fetch_work
        client.download_work_file = download_work_file
        client.download_work_file_with_progress = download_work_file_with_progress
        client.search = search
        client.parse_url = parse_url
        client.autocomplete = autocomplete


@pytest.fixture
def ffn_env(tmp_path: Path):
    settings = Settings(
        data_dir=tmp_path,
        min_interval=0,
        retries=0,
        concurrency=2,
        job_workers=1,
        ffn_enabled=True,
        ffn_min_interval=0,
        ffn_retries=0,
        ffn_concurrency=1,
        ffn_job_workers=1,
    )
    app = create_app(settings)
    fake_ao3 = FakeAO3()
    fake_ao3.install(app.state.client)
    fake_ffn = FakeFFN()
    fake_ffn.install(app.state.clients["ffn"])
    try:
        with TestClient(app) as api:
            yield api, app, fake_ao3, fake_ffn, settings
    finally:
        app.state.manager.stop()


def wait_job(api: TestClient, job_id: int, timeout: float = 5.0) -> dict:
    deadline = time.time() + timeout
    while time.time() < deadline:
        job = api.get(f"/api/jobs/{job_id}").json()
        if job["status"] in {"completed", "partial", "failed", "cancelled"}:
            return job
        time.sleep(0.02)
    raise AssertionError(f"Job {job_id} did not finish in time")


def test_meta_sources_search_parse_work_presets_auth(ffn_env):
    api, _app, _fake_ao3, fake_ffn, _settings = ffn_env
    meta = api.get("/api/meta").json()
    sources = {entry["id"]: entry for entry in meta["sources"]}
    assert set(sources) == {"ao3", "ffn", "wattpad"}
    assert sources["ao3"]["enabled"] is True
    assert sources["ffn"]["enabled"] is True
    assert sources["wattpad"]["enabled"] is True
    assert sources["wattpad"]["formats"] == ["html"]
    assert sources["ffn"]["formats"] == ["html"]
    assert sources["ffn"]["capabilities"]["autocomplete"] is True
    assert sources["ffn"]["capabilities"]["auth"] is False
    assert meta["ffn_enabled"] is True

    response = api.post("/api/search", json={"source": "ffn", "filters": {"query": "test"}})
    assert response.status_code == 200, response.text
    data = response.json()
    assert data["source"] == "ffn"
    assert [w["id"] for w in data["works"]] == [2001]
    assert fake_ffn.search_calls[-1]["query"] == "test"

    flat = api.post("/api/search", json={"source": "ffn", "query": "flat"})
    assert flat.status_code == 200
    assert flat.json()["source"] == "ffn"
    assert fake_ffn.search_calls[-1]["query"] == "flat"

    parsed_ffn = api.post(
        "/api/search/parse-url",
        json={"url": "https://www.fanfiction.net/s/2001/2/Test-Story"},
    ).json()
    assert parsed_ffn["kind"] == "work"
    assert parsed_ffn["source"] == "ffn"
    assert parsed_ffn["work_id"] == 2001
    parsed_ao3 = api.post(
        "/api/search/parse-url",
        json={"url": "https://archiveofourown.org/works/555"},
    )
    assert parsed_ao3.json() == {"kind": "work", "work_id": 555}

    work = api.get("/api/sources/ffn/work/2001").json()
    assert work["source"] == "ffn"
    assert work["formats"] == ["html"]
    assert work["work"]["title"] == "FFN Story"
    assert work["chapter_count"] == 2
    assert work["ffn_url"].startswith("https://www.fanfiction.net/")
    ao3_work = api.get("/api/ao3/work/1001").json()
    assert ao3_work["work"]["id"] == 1001
    assert ao3_work["formats"] == ["html"]
    assert "ao3_url" in ao3_work

    auto = api.get(
        "/api/autocomplete",
        params={"source": "ffn", "kind": "fandom", "term": "test"},
    ).json()
    assert auto == {"results": ["Example Fandom"], "source": "ffn"}
    auto_ao3 = api.get(
        "/api/autocomplete", params={"source": "ao3", "type": "fandom", "q": "exa"}
    ).json()
    assert auto_ao3["results"] == ["Example Fandom"]

    assert (
        api.post(
            "/api/presets",
            json={"name": "Comfort", "filters": {"query": "fluff"}},
        ).status_code
        == 200
    )
    ffn_preset = api.post(
        "/api/presets",
        json={
            "name": "Comfort",
            "source": "ffn",
            "filters": {"query": "test", "rating": "T"},
        },
    )
    assert ffn_preset.status_code == 200, ffn_preset.text
    assert ffn_preset.json()["source"] == "ffn"
    assert ffn_preset.json()["filters"]["query"] == "test"
    assert (
        api.post(
            "/api/presets",
            json={"name": "Comfort", "source": "ffn", "filters": {}},
        ).status_code
        == 409
    )
    ffn_presets = api.get("/api/presets", params={"source": "ffn"}).json()["presets"]
    assert len(ffn_presets) == 1 and ffn_presets[0]["source"] == "ffn"
    assert len(api.get("/api/presets").json()["presets"]) == 2

    status = api.get("/api/auth/ffn/status").json()
    assert status["authenticated"] is False
    assert status["supported"] is False
    assert (
        api.post("/api/auth/ffn/login", json={"username": "u", "password": "p"}).status_code == 400
    )
    assert api.get("/api/auth/status").status_code == 200


def test_ffn_download_library_reader_convert_update_delete_and_bulk(ffn_env):
    api, _app, _fake_ao3, fake_ffn, settings = ffn_env
    response = api.post(
        "/api/downloads",
        json={"source": "ffn", "work_ids": [2001], "formats": ["html"]},
    )
    assert response.status_code == 202, response.text
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    assert job["source"] == "ffn"
    item = job["items"][0]
    assert item["source"] == "ffn"
    assert item["status"] == "done"
    assert item["files_created"] == ["html"]
    assert item["message"] == "Chapter 2/2: Chapter Two"
    expected_folder = "FanFiction.net/Example Fandom/WriterA/FFN Story (2001)"
    html_path = settings.downloads_dir / expected_folder / "FFN Story.html"
    assert storage.exists(html_path)

    library = api.post("/api/library/search", json={"source": "ffn", "filters": {}}).json()
    assert library["total"] == 1
    work = library["works"][0]
    assert work["source"] == "ffn"
    assert work["folder"] == expected_folder
    assert work["source_meta"]["favorites"] == 7
    assert work["files"][0]["origin"] == "ffn"
    assert work["files"][0]["source"] == "ffn"
    assert work["files"][0]["open_url"] == "/api/library/works/ffn/2001/files/html"

    by_genre = api.post(
        "/api/library/search",
        json={"source": "ffn", "filters": {"genre_names": ["Fantasy"]}},
    ).json()
    assert by_genre["total"] == 1
    by_fandom = api.post(
        "/api/library/search",
        json={"source": "ffn", "filters": {"fandom_names": ["Example Fandom"]}},
    ).json()
    assert by_fandom["total"] == 1
    ao3_library = api.post("/api/library/search", json={"source": "ao3", "filters": {}}).json()
    assert ao3_library["total"] == 0
    facets = api.get("/api/library/facets", params={"source": "ffn"}).json()
    assert facets["total_works"] == 1
    assert facets["genres"][0]["name"] == "Fantasy"
    assert facets["sources"] == [{"name": "ffn", "count": 1}]

    assert api.get("/api/library/works/2001").status_code == 404
    got = api.get("/api/library/works/ffn/2001")
    assert got.status_code == 200
    assert got.json()["source"] == "ffn"
    legacy_file = api.get("/api/library/works/2001/files/html")
    assert legacy_file.status_code == 404
    file_resp = api.get("/api/library/works/ffn/2001/files/html")
    assert file_resp.status_code == 200
    assert "First chapter text" in file_resp.text

    reader = api.get("/api/library/works/ffn/2001/reader")
    assert reader.status_code == 200, reader.text
    reader_data = reader.json()
    assert reader_data["title"] == "FFN Story"
    assert [c["title"] for c in reader_data["chapters"]] == [
        "Chapter One",
        "Chapter Two",
    ]
    assert "Second chapter text" in reader_data["chapters"][1]["html"]
    progress = api.post(
        "/api/library/works/ffn/2001/progress",
        json={"chapter_index": 1, "scroll_percent": 33.5, "chapter_title": "Chapter Two"},
    )
    assert progress.status_code == 200
    assert progress.json()["chapter_index"] == 1
    assert (
        api.get("/api/library/works/ffn/2001/reader").json()["progress"]["scroll_percent"] == 33.5
    )

    updated = api.post(
        "/api/library/update",
        json={"source": "ffn", "work_ids": [2001], "force": False},
    )
    assert updated.status_code == 202
    update_job = wait_job(api, updated.json()["id"])
    assert update_job["source"] == "ffn"
    assert update_job["items"][0]["status"] == "skipped"

    converted = api.post("/api/library/works/ffn/2001/convert-epub")
    assert converted.status_code == 200, converted.text
    epub_files = [file for file in converted.json()["work"]["files"] if file["format"] == "epub"]
    assert epub_files and epub_files[0]["origin"] == "converted"
    epub_resp = api.get("/api/library/works/ffn/2001/files/epub")
    assert epub_resp.status_code == 200
    assert epub_resp.headers["content-type"].startswith("application/epub+zip")

    # Bulk collector for FFN: collector + child download job both source-scoped.
    bulk = api.post(
        "/api/downloads/bulk",
        json={
            "source": "ffn",
            "filters": {"query": "test"},
            "formats": ["html"],
            "limit": 1,
        },
    )
    assert bulk.status_code == 202, bulk.text
    collector = wait_job(api, bulk.json()["id"])
    assert collector["status"] == "completed"
    assert collector["source"] == "ffn"
    assert collector["total"] == 1
    assert fake_ffn.search_priorities[-1] == "low"
    jobs = api.get("/api/jobs", params={"limit": 100}).json()["jobs"]
    children = [
        job for job in jobs if (job.get("payload") or {}).get("collector_job_id") == collector["id"]
    ]
    assert len(children) == 1
    child = wait_job(api, children[0]["id"])
    assert child["status"] == "completed"
    assert child["source"] == "ffn"
    assert child["items"][0]["source"] == "ffn"

    assert api.delete("/api/library/works/ffn/2001/files/epub").status_code == 200
    assert api.delete("/api/library/works/ffn/2001").status_code == 200
    assert not (settings.downloads_dir / expected_folder).exists()
    assert api.get("/api/library/works/ffn/2001").status_code == 404


def test_mixed_source_items_and_cross_source_concurrency(tmp_path: Path):
    settings = Settings(
        data_dir=tmp_path,
        min_interval=0,
        retries=0,
        concurrency=1,
        job_workers=1,
        ffn_enabled=True,
        ffn_min_interval=0,
        ffn_retries=0,
        ffn_concurrency=1,
        ffn_job_workers=1,
    )
    app = create_app(settings)
    fake_ao3 = FakeAO3()
    fake_ao3.install(app.state.client)
    fake_ffn = FakeFFN()
    fake_ffn.install(app.state.clients["ffn"])

    started = threading.Event()
    release = threading.Event()
    original_download = app.state.client.download_to_path

    def blocking_ao3_download(url, destination, fmt, referer=None):
        started.set()
        assert release.wait(timeout=5)
        return original_download(url, destination, fmt, referer=referer)

    app.state.client.download_to_path = blocking_ao3_download
    try:
        with TestClient(app) as api:
            response = api.post(
                "/api/downloads",
                json={
                    "items": [
                        {"source": "ao3", "id": 1001, "title": "AO3 Work"},
                        {"source": "ffn", "id": 2001, "title": "FFN Story"},
                    ],
                    "formats": ["html"],
                },
            )
            assert response.status_code == 202, response.text
            payload = response.json()
            assert len(payload["jobs"]) == 2
            by_source = {job["source"]: job for job in payload["jobs"]}
            assert set(by_source) == {"ao3", "ffn"}

            # Even though AO3's download is blocked, the FFN pool completes.
            ffn_job = wait_job(api, by_source["ffn"]["id"], timeout=3)
            assert ffn_job["status"] == "completed"
            assert started.wait(timeout=3)
            ao3_running = api.get(f"/api/jobs/{by_source['ao3']['id']}").json()
            assert ao3_running["status"] in {"running", "queued"}
            release.set()
            ao3_job = wait_job(api, by_source["ao3"]["id"])
            assert ao3_job["status"] == "completed"

            library = api.post("/api/library/search", json={}).json()
            assert library["total"] == 2
            assert {w["source"] for w in library["works"]} == {"ao3", "ffn"}
    finally:
        release.set()
        app.state.manager.stop()


def test_ffn_disabled_and_runtime_settings(tmp_path: Path):
    settings = Settings(data_dir=tmp_path, min_interval=0, retries=0)
    app = create_app(settings)
    with TestClient(app) as api:
        meta = api.get("/api/meta").json()
        sources = {entry["id"]: entry for entry in meta["sources"]}
        assert sources["ffn"]["enabled"] is False
        assert (
            api.post(
                "/api/search", json={"source": "ffn", "filters": {"query": "test"}}
            ).status_code
            == 400
        )
        assert (
            api.post("/api/downloads", json={"source": "ffn", "work_ids": [2001]}).status_code
            == 400
        )
        assert api.get("/api/sources/ffn/work/2001").status_code == 400
        assert api.get("/api/auth/ffn/status").json()["supported"] is False
        assert (
            api.post(
                "/api/search/parse-url",
                json={"url": "https://www.fanfiction.net/s/2001/1/Test-Story"},
            ).json()["work_id"]
            == 2001
        )
    app.state.manager.stop()

    enabled = Settings(
        data_dir=tmp_path,
        min_interval=0,
        retries=0,
        ffn_enabled=True,
        ffn_min_interval=0,
        ffn_retries=0,
    )
    app2 = create_app(enabled)
    try:
        with TestClient(app2) as api:
            response = api.put(
                "/api/settings",
                json={
                    "ffn_min_interval": 2.5,
                    "ffn_timeout": 20,
                    "ffn_retries": 1,
                    "ffn_concurrency": 4,
                    "ffn_job_workers": 3,
                },
            )
            assert response.status_code == 200, response.text
            meta = response.json()
            ffn = next(entry for entry in meta["sources"] if entry["id"] == "ffn")
            assert ffn["min_interval"] == 2.5
            assert ffn["timeout"] == 20
            assert ffn["retries"] == 1
            assert ffn["concurrency"] == 4
            assert ffn["job_workers"] == 3
            assert app2.state.clients["ffn"].limiter.min_interval == 2.5
            assert app2.state.manager._pool_targets["ffn"] == 3
            bad = api.put("/api/settings", json={"ffn_min_interval": 0})
            assert bad.status_code == 400
            # Generic per-source runtime keys are accepted too.
            generic = api.put("/api/settings", json={"source:ffn:min_interval": 1.5})
            assert generic.status_code == 200, generic.text
            assert app2.state.clients["ffn"].limiter.min_interval == 1.5
            reset = api.post("/api/settings/reset")
            assert reset.status_code == 200
            ffn_default = next(entry for entry in reset.json()["sources"] if entry["id"] == "ffn")
            assert ffn_default["min_interval"] == 5.0
    finally:
        app2.state.manager.stop()
