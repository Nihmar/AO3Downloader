from __future__ import annotations

import copy
import io
import math
import threading
import time
import zipfile
from pathlib import Path
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from ao3downloader import db
from ao3downloader.app import create_app
from ao3downloader.config import Settings
from ao3downloader.library import epub as epub_lib
from ao3downloader.library import storage, store
from ao3downloader.library.paths import filename_for_format, folder_for_work, safe_join


def make_work(work_id: int = 1001, **overrides) -> dict:
    work = {
        "id": work_id,
        "title": "The First Work" if work_id == 1001 else "Second Work",
        "authors": ["alice"] if work_id == 1001 else ["bob"],
        "fandoms": ["Example Fandom"],
        "rating": "Explicit",
        "archive_warnings": ["No Archive Warnings Apply"],
        "categories": ["M/M"],
        "characters": ["Alice"],
        "relationships": ["A/B"],
        "additional_tags": ["Hurt/Comfort"],
        "language": "English",
        "language_code": "en",
        "word_count": 12345 if work_id == 1001 else 500,
        "chapters_current": 3 if work_id == 1001 else 1,
        "chapters_total": 3 if work_id == 1001 else 5,
        "complete": work_id == 1001,
        "summary": "A summary.",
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


class FakeAO3:
    def __init__(self) -> None:
        self.works = {
            1001: make_work(1001),
            1002: make_work(1002, complete=False, chapters_current=1, chapters_total=5),
        }
        self.formats = {1001: ["html", "epub"], 1002: ["html"]}
        self.ts = {1001: 1700000000, 1002: 1700000100}
        self.search_ids = [1001, 1002]
        self.calls: list[tuple] = []
        self.search_calls: list[dict] = []
        self.search_priorities: list[str] = []
        self.fetch_priorities: list[str] = []

    def install(self, client) -> None:
        def fetch_work(work_id, *, priority="high"):
            self.fetch_priorities.append(priority)
            work = copy.deepcopy(self.works[int(work_id)])
            work["ao3_updated_at"] = self.ts[int(work_id)]
            fmts = self.formats[int(work_id)]
            return {
                "work": work,
                "formats": list(fmts),
                "format_urls": {
                    fmt: f"https://archiveofourown.org/downloads/{work_id}/x.{fmt}" for fmt in fmts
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
            self.search_priorities.append(priority)
            self.search_calls.append(dict(filters))
            page = int(filters.get("page") or 1)
            per_page = 20
            ids = self.search_ids
            start = (page - 1) * per_page
            works = []
            for wid in ids[start : start + per_page]:
                work = copy.deepcopy(self.works[wid])
                work["ao3_updated_at"] = self.ts[wid]
                works.append(work)
            total = len(ids)
            return {
                "works": works,
                "total": total,
                "page": page,
                "pages": math.ceil(total / per_page) if total else 0,
                "per_page": per_page,
                "search_url": "https://archiveofourown.org/works/search?test=1",
                "filters": filters,
            }

        client.fetch_work = fetch_work
        client.download_to_path = download_to_path
        client.download_html_fallback = download_html_fallback
        client.search = search


@pytest.fixture
def env(tmp_path: Path):
    settings = Settings(data_dir=tmp_path, min_interval=0, retries=0, concurrency=2)
    app = create_app(settings)
    fake = FakeAO3()
    fake.install(app.state.client)
    with TestClient(app) as api:
        yield api, app, fake, settings
    app.state.manager.stop()


def wait_job(api: TestClient, job_id: int, timeout: float = 5.0) -> dict:
    return wait_job_status(api, job_id, {"completed", "partial", "failed", "cancelled"}, timeout)


def wait_job_status(api: TestClient, job_id: int, statuses: set[str], timeout: float = 5.0) -> dict:
    deadline = time.time() + timeout
    while time.time() < deadline:
        job = api.get(f"/api/jobs/{job_id}").json()
        if job["status"] in statuses:
            return job
        time.sleep(0.02)
    raise AssertionError(f"Job {job_id} did not reach {sorted(statuses)} in time")


def test_meta_and_static(env):
    api, _app, _fake, settings = env
    meta = api.get("/api/meta").json()
    assert meta["ratings"][0]["name"] == "Not Rated"
    assert "html" in meta["formats"]
    assert meta["bulk_max"] == 200
    assert api.get("/").status_code == 200
    assert api.get("/api/auth/status").json()["authenticated"] is False


def test_download_manage_and_delete(env):
    api, app, fake, settings = env
    response = api.post(
        "/api/downloads",
        json={
            "work_ids": [1001],
            "formats": ["html", "epub"],
            "titles": {"1001": "The First Work"},
        },
    )
    assert response.status_code == 202
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    assert job["total"] == 1 and job["completed"] == 1 and job["failed"] == 0
    item = job["items"][0]
    assert item["status"] == "done"
    assert item["files_created"] == ["html", "epub"]

    work_dir = settings.downloads_dir / "Example Fandom" / "alice" / "The First Work (1001)"
    html_path = work_dir / "The First Work.html"
    epub_path = work_dir / "The First Work.epub"
    # Files are zipped on disk, and clients still get the original content.
    assert sorted(p.name for p in work_dir.iterdir()) == [
        "The First Work.epub.zip",
        "The First Work.html.zip",
    ]
    assert storage.exists(html_path) and storage.exists(epub_path)

    library = api.post("/api/library/search", json={}).json()
    assert library["total"] == 1
    work = library["works"][0]
    assert work["title"] == "The First Work"
    assert work["complete"] is True
    assert work["folder"] == "Example Fandom/alice/The First Work (1001)"
    assert sorted(f["format"] for f in work["files"]) == ["epub", "html"]
    assert work["first_downloaded_at"] is not None

    open_resp = api.get("/api/library/works/1001/files/html")
    assert open_resp.status_code == 200
    assert open_resp.headers["content-type"].startswith("text/html")
    assert "inline" in open_resp.headers["content-disposition"]
    assert open_resp.content.startswith(b"html:")
    download_resp = api.get("/api/library/works/1001/files/epub?download=1")
    assert download_resp.status_code == 200
    assert "attachment" in download_resp.headers["content-disposition"]

    filtered = api.post(
        "/api/library/search",
        json={
            "filters": {"fandom_names": ["Example Fandom"], "format": "epub", "query": "summary"}
        },
    ).json()
    assert filtered["total"] == 1
    assert (
        api.post("/api/library/search", json={"filters": {"rating_id": "11"}}).json()["total"] == 0
    )

    facets = api.get("/api/library/facets").json()
    assert facets["total_works"] == 1
    assert facets["fandoms"][0]["name"] == "Example Fandom"

    delete_epub = api.delete("/api/library/works/1001/files/epub")
    assert delete_epub.status_code == 200
    assert not storage.exists(epub_path)
    work = api.get("/api/library/works/1001").json()
    assert [f["format"] for f in work["files"]] == ["html"]

    assert api.delete("/api/library/works/1001").status_code == 200
    assert not work_dir.exists()
    assert api.post("/api/library/search", json={}).json()["total"] == 0
    assert api.get("/api/library/works/1001").status_code == 404


def test_html_fallback_and_missing_formats(env):
    api, _app, fake, settings = env
    fake.formats[1001] = ["epub"]  # no official HTML -> fallback page download
    response = api.post("/api/downloads", json={"work_ids": [1001], "formats": ["html"]})
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    assert job["items"][0]["files_created"] == ["html"]
    assert any(call[0] == "fallback" for call in fake.calls)
    assert (
        storage.read(
            settings.downloads_dir
            / "Example Fandom"
            / "alice"
            / "The First Work (1001)"
            / "The First Work.html"
        )
        == b"<html>fallback 1001</html>"
    )

    # 1002 only has html. Requesting html + epub should succeed with a warning.
    response = api.post("/api/downloads", json={"work_ids": [1002], "formats": ["html", "epub"]})
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    item = job["items"][0]
    assert item["status"] == "done"
    assert item["files_created"] == ["html"]
    assert "EPUB is not available" in (item["error"] or "")

    # Requesting only an unavailable format fails the item and job.
    response = api.post("/api/downloads", json={"work_ids": [1002], "formats": ["epub"]})
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "failed"
    assert job["items"][0]["status"] == "failed"
    assert "EPUB is not available" in job["items"][0]["error"]


def wait_bulk_children(api: TestClient, collector_job: dict) -> list[dict]:
    jobs = api.get("/api/jobs", params={"limit": 100}).json()["jobs"]
    children = [
        job
        for job in jobs
        if (job.get("payload") or {}).get("collector_job_id") == collector_job["id"]
    ]
    children.sort(key=lambda job: job["id"])
    return [wait_job(api, job["id"]) for job in children]


def test_bulk_collects_ids_then_queues_downloads(env):
    api, _app, fake, _settings = env
    response = api.post(
        "/api/downloads/bulk",
        json={"filters": {"fandom_names": ["Example Fandom"]}, "formats": ["html"], "limit": 10},
    )
    assert response.status_code == 202
    collector = wait_job(api, response.json()["id"])
    assert collector["status"] == "completed"
    assert collector["total"] == 2 and collector["completed"] == 2
    assert collector["items"] == []
    assert "Collected 2 work ID(s); queued 1 download job(s)." in collector["message"]
    assert fake.search_calls[0]["fandom_names"] == ["Example Fandom"]

    children = wait_bulk_children(api, collector)
    assert len(children) == 1
    child = children[0]
    assert child["kind"] == "download"
    assert child["status"] == "completed"
    assert sorted(item["work_id"] for item in child["items"]) == [1001, 1002]
    assert child["payload"]["source"] == "bulk"
    assert child["payload"]["collector_job_id"] == collector["id"]
    assert child["payload"]["results_start"] == 1
    assert child["payload"]["results_end"] == 2
    # Only the collector searched AO3; download jobs used work IDs directly.
    assert len(fake.search_calls) == 1
    assert fake.search_priorities == ["low"]
    assert fake.fetch_priorities == ["low", "low"]

    # Second bulk request with limit 1 only collects one ID.
    response = api.post(
        "/api/downloads/bulk",
        json={"filters": {}, "formats": ["html"], "limit": 1},
    )
    collector2 = wait_job(api, response.json()["id"])
    assert collector2["total"] == 1
    children2 = wait_bulk_children(api, collector2)
    assert len(children2) == 1
    assert [item["work_id"] for item in children2[0]["items"]] == [1001]
    assert len(fake.search_calls) == 2
    assert fake.search_priorities == ["low", "low"]


def test_bulk_skip_existing_skips_ready_works(env):
    api, _app, fake, _settings = env
    initial = api.post("/api/downloads", json={"work_ids": [1001], "formats": ["html"]})
    assert wait_job(api, initial.json()["id"])["status"] == "completed"

    response = api.post(
        "/api/downloads/bulk",
        json={"filters": {}, "formats": ["html"], "limit": 10, "skip_existing": True},
    )
    collector = wait_job(api, response.json()["id"])
    assert collector["status"] == "completed"
    assert collector["total"] == 1 and collector["completed"] == 1
    assert collector["payload"]["skip_existing"] is True
    assert "Skipped 1 already in library." in collector["message"]
    children = wait_bulk_children(api, collector)
    assert len(children) == 1
    assert [item["work_id"] for item in children[0]["items"]] == [1002]
    assert children[0]["payload"]["results_start"] == 2
    assert children[0]["payload"]["results_end"] == 2

    response = api.post(
        "/api/downloads/bulk",
        json={"filters": {}, "formats": ["html"], "limit": 10, "skip_existing": True},
    )
    all_skipped = wait_job(api, response.json()["id"])
    assert all_skipped["status"] == "completed"
    assert all_skipped["total"] == 0 and all_skipped["completed"] == 0
    assert all_skipped["message"] == "No new works to download; 2 already in library."
    assert wait_bulk_children(api, all_skipped) == []

    # A work missing one of the requested formats is not skipped.
    response = api.post(
        "/api/downloads/bulk",
        json={
            "filters": {},
            "formats": ["html", "epub"],
            "limit": 10,
            "skip_existing": True,
        },
    )
    partial = wait_job(api, response.json()["id"])
    assert partial["status"] == "completed"
    assert partial["total"] == 2
    children = wait_bulk_children(api, partial)
    assert len(children) == 1
    assert sorted(item["work_id"] for item in children[0]["items"]) == [1001, 1002]
    assert len(fake.fetch_priorities) >= 1
    assert all(priority == "low" for priority in fake.fetch_priorities)


def test_bulk_collector_splits_download_jobs_by_ids(env):
    api, app, fake, _settings = env
    app.state.settings.bulk_max = 1
    app.state.settings.bulk_collect_max = 10
    response = api.post(
        "/api/downloads/bulk",
        json={"filters": {}, "formats": ["html"], "limit": 2},
    )
    collector = wait_job(api, response.json()["id"])
    assert collector["status"] == "completed"
    assert collector["total"] == 2
    assert "queued 2 download job(s)" in collector["message"]
    assert len(fake.search_calls) == 1
    children = wait_bulk_children(api, collector)
    assert len(children) == 2
    assert sorted(child["items"][0]["work_id"] for child in children) == [1001, 1002]
    assert [child["payload"]["results_start"] for child in children] == [1, 2]
    assert [child["payload"]["chunk_index"] for child in children] == [1, 2]
    library = api.post("/api/library/search", json={}).json()
    assert library["total"] == 2


def test_bulk_download_offset(env):
    api, _app, fake, _settings = env
    # Offset 1 skips the first result on the page and collects the second.
    response = api.post(
        "/api/downloads/bulk",
        json={"filters": {}, "formats": ["html"], "limit": 1, "offset": 1},
    )
    assert response.status_code == 202
    collector = wait_job(api, response.json()["id"])
    assert collector["status"] == "completed"
    assert collector["payload"]["offset"] == 1
    children = wait_bulk_children(api, collector)
    assert len(children) == 1
    assert [item["work_id"] for item in children[0]["items"]] == [1002]

    # Offset 20 starts gathering from search page 2.
    response = api.post(
        "/api/downloads/bulk",
        json={"filters": {}, "formats": ["html"], "limit": 1, "offset": 20},
    )
    collector = wait_job(api, response.json()["id"])
    assert collector["status"] == "completed"
    assert collector["total"] == 0
    assert collector["message"] == "No search results found."
    assert fake.search_calls[-1]["page"] == 2
    assert wait_bulk_children(api, collector) == []

    assert (
        api.post(
            "/api/downloads/bulk",
            json={"filters": {}, "formats": ["html"], "limit": 1, "offset": -1},
        ).status_code
        == 400
    )


def test_parallel_jobs_run_concurrently(env):
    api, app, _fake, _settings = env
    app.state.settings.concurrency = 1
    barrier = threading.Barrier(2)

    def download_to_path(url, destination, fmt, referer=None):
        barrier.wait(timeout=3)
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(b"parallel")
        return len(b"parallel")

    app.state.client.download_to_path = download_to_path
    responses = [
        api.post("/api/downloads", json={"work_ids": [1001], "formats": ["html"]}),
        api.post("/api/downloads", json={"work_ids": [1002], "formats": ["html"]}),
    ]
    assert all(response.status_code == 202 for response in responses)
    jobs = [wait_job(api, response.json()["id"]) for response in responses]
    # Each job needs the other to reach the barrier, which only works if job
    # workers process both jobs at the same time.
    assert all(job["status"] == "completed" for job in jobs), jobs


def test_bulk_collection_overlaps_downloads(env):
    api, app, fake, _settings = env
    app.state.settings.bulk_max = 1
    app.state.settings.bulk_collect_max = 10
    download_started = threading.Event()

    def download_to_path(url, destination, fmt, referer=None):
        download_started.set()
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(b"ok")
        return 2

    app.state.client.download_to_path = download_to_path

    def fake_search(filters, *, priority="high"):
        assert priority == "low"
        page = int(filters.get("page") or 1)
        if page == 1:
            works = [copy.deepcopy(fake.works[1001])]
            works[0]["ao3_updated_at"] = fake.ts[1001]
            pages = 2
        elif page == 2:
            # The collector must still be running for this assertion to pass;
            # a download job has to start while page 2 is being fetched.
            if not download_started.wait(timeout=3):
                raise AssertionError("download job did not overlap with ID collection")
            works = [copy.deepcopy(fake.works[1002])]
            works[0]["ao3_updated_at"] = fake.ts[1002]
            pages = 2
        else:
            return {
                "works": [],
                "total": 2,
                "page": page,
                "pages": 2,
                "per_page": 20,
                "search_url": "https://archiveofourown.org/works/search?test=1",
                "filters": filters,
            }
        return {
            "works": works,
            "total": 2,
            "page": page,
            "pages": pages,
            "per_page": 20,
            "search_url": "https://archiveofourown.org/works/search?test=1",
            "filters": filters,
        }

    app.state.client.search = fake_search
    response = api.post(
        "/api/downloads/bulk",
        json={"filters": {}, "formats": ["html"], "limit": 2},
    )
    collector = wait_job(api, response.json()["id"])
    assert collector["status"] == "completed", collector
    children = wait_bulk_children(api, collector)
    assert len(children) == 2
    assert all(child["status"] == "completed" for child in children)
    assert sorted(child["items"][0]["work_id"] for child in children) == [1001, 1002]


def test_update_skipped_changed_and_forced(env):
    api, _app, fake, _settings = env
    response = api.post("/api/downloads", json={"work_ids": [1001], "formats": ["html", "epub"]})
    wait_job(api, response.json()["id"])
    initial_calls = len(fake.calls)

    response = api.post("/api/library/update", json={"work_ids": [1001]})
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    assert job["items"][0]["status"] == "skipped"
    assert len(fake.calls) == initial_calls

    fake.ts[1001] = 1700009999
    response = api.post("/api/library/update", json={"work_ids": [1001]})
    job = wait_job(api, response.json()["id"])
    assert job["items"][0]["status"] == "done"
    assert sorted(job["items"][0]["files_created"]) == ["epub", "html"]
    assert len(fake.calls) == initial_calls + 2

    response = api.post("/api/library/update", json={"work_ids": [1001], "force": True})
    job = wait_job(api, response.json()["id"])
    assert job["items"][0]["status"] == "done"
    assert len(fake.calls) == initial_calls + 4

    work = api.get("/api/library/works/1001").json()
    assert work["ao3_updated_at"] == 1700009999


def test_job_detail_items_pagination(env):
    api, _app, _fake, _settings = env
    response = api.post(
        "/api/downloads",
        json={"work_ids": [1001, 1002], "formats": ["html"]},
    )
    job = wait_job(api, response.json()["id"])
    all_items = api.get(f"/api/jobs/{job['id']}").json()
    assert all_items["items_total"] == 2
    assert [item["work_id"] for item in all_items["items"]] == [1001, 1002]
    page = api.get(f"/api/jobs/{job['id']}", params={"item_limit": 1, "item_offset": 1}).json()
    assert page["items_total"] == 2
    assert [item["work_id"] for item in page["items"]] == [1002]
    assert api.get(f"/api/jobs/{job['id']}", params={"item_limit": 0}).status_code == 422


def test_jobs_list_supports_more_than_100_with_pagination(env):
    api, _app, _fake, _settings = env
    assert api.post("/api/jobs/pause").json()["paused"] is True
    for _ in range(105):
        response = api.post("/api/downloads", json={"work_ids": [1001]})
        assert response.status_code == 202
        assert response.json()["status"] == "paused"

    first = api.get("/api/jobs", params={"limit": 100}).json()
    assert first["total"] == 105
    assert len(first["jobs"]) == 100
    second = api.get("/api/jobs", params={"limit": 100, "offset": 100}).json()
    assert second["total"] == 105
    assert len(second["jobs"]) == 5
    all_page = api.get("/api/jobs", params={"limit": 500}).json()
    assert all_page["total"] == 105
    assert len(all_page["jobs"]) == 105
    api.post("/api/jobs/resume")


def test_cancel_all_jobs_cancels_paused_and_running_jobs(env, monkeypatch):
    api, app, _fake, _settings = env
    # Queued/paused jobs are cancelled immediately.
    assert api.post("/api/jobs/pause").json()["paused"] is True
    for _ in range(3):
        assert api.post("/api/downloads", json={"work_ids": [1001]}).json()["status"] == "paused"
    result = api.post("/api/jobs/cancel")
    assert result.status_code == 200
    assert result.json() == {"cancelled": 3}
    listing = api.get("/api/jobs", params={"limit": 500}).json()
    assert [job["status"] for job in listing["jobs"]] == ["cancelled"] * 3
    for job in listing["jobs"]:
        detail = api.get(f"/api/jobs/{job['id']}").json()
        assert detail["items"][0]["status"] == "cancelled"
    assert api.post("/api/jobs/cancel").json() == {"cancelled": 0}
    api.post("/api/jobs/resume")

    # A running job is flagged and ends as cancelled after its current work.
    started = threading.Event()
    release = threading.Event()
    original_download = app.state.client.download_to_path
    blocked = {"once": False}

    def slow_download(url, destination, fmt, referer=None):
        if not blocked["once"] and fmt == "html":
            blocked["once"] = True
            started.set()
            assert release.wait(timeout=10)
        return original_download(url, destination, fmt, referer=referer)

    monkeypatch.setattr(app.state.client, "download_to_path", slow_download)
    download = api.post(
        "/api/downloads",
        json={"work_ids": [1001], "formats": ["html"]},
    ).json()
    assert started.wait(timeout=5)
    result = api.post("/api/jobs/cancel")
    assert result.status_code == 200
    assert result.json()["cancelled"] == 1
    release.set()
    finished = wait_job_status(api, download["id"], {"cancelled"}, timeout=5)
    assert finished["status"] == "cancelled"

    # The queue still works for new jobs after cancelling everything.
    download2 = api.post(
        "/api/downloads",
        json={"work_ids": [1001], "formats": ["html"]},
    ).json()
    assert wait_job(api, download2["id"])["status"] == "completed"


def test_jobs_cancel_and_clear(env):
    api, _app, _fake, _settings = env
    response = api.post("/api/downloads", json={"work_ids": [1001]})
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    # Cancelling a finished job is a no-op.
    cancelled = api.post(f"/api/jobs/{job['id']}/cancel").json()
    assert cancelled["status"] == "completed"
    jobs = api.get("/api/jobs").json()["jobs"]
    assert len(jobs) == 1
    # The list endpoint returns summaries; item details come from /api/jobs/{id}.
    assert "items" not in jobs[0]
    detail = api.get(f"/api/jobs/{job['id']}").json()
    assert len(detail["items"]) == 1
    deleted = api.delete("/api/jobs").json()
    assert deleted["deleted"] == 1
    assert api.get("/api/jobs").json()["jobs"] == []
    assert api.get("/api/jobs/99999").status_code == 404


def test_queue_pause_resume_all_and_single_job(env):
    api, _app, fake, _settings = env
    assert api.get("/api/jobs").json()["paused"] is False
    assert api.post("/api/jobs/pause").json()["paused"] is True

    first = api.post("/api/downloads", json={"work_ids": [1001]}).json()
    second = api.post("/api/downloads", json={"work_ids": [1002]}).json()
    assert first["status"] == "paused" and second["status"] == "paused"
    time.sleep(0.15)
    assert fake.calls == []
    listing = api.get("/api/jobs").json()
    assert listing["paused"] is True
    assert {job["status"] for job in listing["jobs"]} == {"paused"}

    # Resume one job while the queue stays paused for everything else.
    resumed = api.post(f"/api/jobs/{first['id']}/resume").json()
    assert resumed["status"] in {"queued", "running"}
    assert wait_job(api, first["id"])["status"] == "completed"
    assert api.get(f"/api/jobs/{second['id']}").json()["status"] == "paused"
    calls_after_first = len(fake.calls)

    # New jobs submitted while the queue is paused also wait.
    third = api.post("/api/downloads", json={"work_ids": [1001]}).json()
    assert third["status"] == "paused"
    assert len(fake.calls) == calls_after_first

    assert api.post("/api/jobs/resume").json()["paused"] is False
    assert wait_job(api, second["id"])["status"] == "completed"
    assert wait_job(api, third["id"])["status"] == "completed"
    assert len(fake.calls) == calls_after_first + 2
    assert api.get("/api/jobs").json()["paused"] is False


def test_pause_running_job_at_safe_point_and_resume(env):
    api, app, _fake, _settings = env
    app.state.settings.concurrency = 1
    started = threading.Event()
    release = threading.Event()
    calls: list[str] = []

    def download_to_path(url, destination, fmt, referer=None):
        destination.parent.mkdir(parents=True, exist_ok=True)
        calls.append(destination.name)
        if len(calls) == 1:
            started.set()
            assert release.wait(timeout=5)
        destination.write_bytes(b"html")
        return 4

    app.state.client.download_to_path = download_to_path
    job = api.post("/api/downloads", json={"work_ids": [1001, 1002], "formats": ["html"]}).json()
    assert started.wait(timeout=5)
    paused = api.post(f"/api/jobs/{job['id']}/pause").json()
    assert paused["status"] == "running" and paused["pause_requested"] is True
    release.set()

    paused_job = wait_job_status(api, job["id"], {"paused"})
    assert paused_job["total"] == 2 and paused_job["completed"] == 1
    assert [item["status"] for item in paused_job["items"]] == ["done", "queued"]
    assert len(calls) == 1

    resumed = api.post(f"/api/jobs/{job['id']}/resume").json()
    assert resumed["status"] in {"queued", "running"}
    done = wait_job(api, job["id"])
    assert done["status"] == "completed"
    assert [item["status"] for item in done["items"]] == ["done", "done"]
    assert len(calls) == 2


def test_move_queued_jobs_changes_queue_and_execution_order(env):
    api, app, fake, _settings = env
    app.state.settings.concurrency = 1
    app.state.manager.set_job_workers(1)
    _wait_threads(app.state.manager, 1)

    api.post("/api/jobs/pause")
    first = api.post("/api/downloads", json={"work_ids": [1001]}).json()
    second = api.post("/api/downloads", json={"work_ids": [1001]}).json()
    third = api.post("/api/downloads", json={"work_ids": [1002]}).json()
    assert [job["id"] for job in api.get("/api/jobs").json()["jobs"]] == [
        first["id"],
        second["id"],
        third["id"],
    ]

    assert api.post(f"/api/jobs/{third['id']}/move", json={"direction": "up"}).status_code == 200
    assert api.post(f"/api/jobs/{third['id']}/move", json={"direction": "up"}).status_code == 200
    assert [job["id"] for job in api.get("/api/jobs").json()["jobs"]] == [
        third["id"],
        first["id"],
        second["id"],
    ]
    # Boundary moves are harmless no-ops; invalid directions are rejected.
    assert api.post(f"/api/jobs/{third['id']}/move", json={"direction": "up"}).status_code == 200
    assert api.post(f"/api/jobs/{second['id']}/move", json={"direction": "down"}).status_code == 200
    assert (
        api.post(f"/api/jobs/{third['id']}/move", json={"direction": "sideways"}).status_code == 422
    )
    assert [job["id"] for job in api.get("/api/jobs").json()["jobs"]] == [
        third["id"],
        first["id"],
        second["id"],
    ]

    api.post("/api/jobs/resume")
    for job in (first, second, third):
        assert wait_job(api, job["id"])["status"] == "completed"
    downloads = [call[2] for call in fake.calls if call[0] == "download"]
    assert len(downloads) == 3
    assert "Second Work (1002)" in downloads[0]
    assert all("First Work (1001)" in path for path in downloads[1:])


def test_bulk_collector_can_pause_and_resume_without_duplicates(env):
    api, app, fake, _settings = env
    app.state.settings.bulk_max = 1
    app.state.settings.bulk_collect_max = 10
    page2_started = threading.Event()
    release_page2 = threading.Event()
    blocked_once = {"value": False}

    def search(filters, *, priority="high"):
        assert priority == "low"
        page = int(filters.get("page") or 1)
        if page == 1:
            works = [copy.deepcopy(fake.works[1001])]
        elif page == 2:
            if not blocked_once["value"]:
                blocked_once["value"] = True
                page2_started.set()
                assert release_page2.wait(timeout=5)
            works = [copy.deepcopy(fake.works[1002])]
        else:
            works = []
        for work in works:
            work["ao3_updated_at"] = fake.ts[work["id"]]
        return {
            "works": works,
            "total": 2,
            "page": page,
            "pages": 2,
            "per_page": 20,
            "search_url": "https://archiveofourown.org/works/search?test=1",
            "filters": filters,
        }

    app.state.client.search = search
    response = api.post(
        "/api/downloads/bulk",
        json={"filters": {}, "formats": ["html"], "limit": 2},
    )
    collector_id = response.json()["id"]
    assert page2_started.wait(timeout=5)
    paused = api.post(f"/api/jobs/{collector_id}/pause").json()
    assert paused["status"] == "running" and paused["pause_requested"] is True
    release_page2.set()

    paused_job = wait_job_status(api, collector_id, {"paused"})
    assert paused_job["total"] == 2 and paused_job["completed"] == 1
    state = paused_job["payload"]["bulk_state"]
    assert state["page"] == 2
    assert len(state["collected"]) == 1
    assert len(state["queued_job_ids"]) == 1

    assert api.post(f"/api/jobs/{collector_id}/resume").json()["status"] in {"queued", "running"}
    done = wait_job(api, collector_id)
    assert done["status"] == "completed"
    assert done["total"] == 2 and done["completed"] == 2
    assert "Collected 2 work ID(s); queued 2 download job(s)." in done["message"]
    assert "bulk_state" not in done["payload"]
    children = wait_bulk_children(api, done)
    assert len(children) == 2
    assert sorted(child["items"][0]["work_id"] for child in children) == [1001, 1002]


def test_queue_pause_persists_across_restart(tmp_path: Path):
    settings = Settings(data_dir=tmp_path, min_interval=0, retries=0, job_workers=1, concurrency=1)
    app = create_app(settings)
    fake = FakeAO3()
    fake.install(app.state.client)
    with TestClient(app) as api:
        assert api.post("/api/jobs/pause").json()["paused"] is True
        job = api.post("/api/downloads", json={"work_ids": [1001]}).json()
        assert job["status"] == "paused"
        time.sleep(0.1)
        assert fake.calls == []
    app.state.manager.stop()

    app2 = create_app(settings)
    fake2 = FakeAO3()
    fake2.install(app2.state.client)
    try:
        with TestClient(app2) as api2:
            listing = api2.get("/api/jobs").json()
            assert listing["paused"] is True
            assert listing["jobs"][0]["status"] == "paused"
            time.sleep(0.1)
            assert fake2.calls == []
            api2.post("/api/jobs/resume")
            done = wait_job(api2, job["id"])
            assert done["status"] == "completed"
    finally:
        app2.state.manager.stop()


def test_presets_and_url_parsing(env):
    api, _app, _fake, _settings = env
    created = api.post(
        "/api/presets",
        json={"name": "Comfort fics", "filters": {"query": "fluff", "complete": "T"}},
    )
    assert created.status_code == 200
    preset = created.json()
    assert preset["filters"]["query"] == "fluff"
    assert api.post("/api/presets", json={"name": "Comfort fics", "filters": {}}).status_code == 409
    assert len(api.get("/api/presets").json()["presets"]) == 1
    assert api.delete(f"/api/presets/{preset['id']}").status_code == 200
    assert api.delete(f"/api/presets/{preset['id']}").status_code == 404

    parsed = api.post(
        "/api/search/parse-url",
        json={"url": "https://archiveofourown.org/works?work_search%5Bquery%5D=test"},
    )
    assert parsed.status_code == 200
    assert parsed.json()["query"] == "test"
    work_parsed = api.post(
        "/api/search/parse-url", json={"url": "https://archiveofourown.org/works/555"}
    )
    assert work_parsed.json() == {"kind": "work", "work_id": 555}
    assert api.post("/api/search/parse-url", json={"url": "https://example.com"}).status_code == 400


def test_reader_image_proxy_allowlist_and_cache(env, monkeypatch):
    api, app, _fake, settings = env
    seed_html_work(settings, 1001)
    fetched: list[str] = []

    def fake_fetch(self, url: str):
        fetched.append(url)
        return b"\x89PNG\r\n\x1a\nfake", "png"

    monkeypatch.setattr(epub_lib.EpubImageFetcher, "fetch", fake_fetch)
    src = "https://example.org/pixel.png"
    response = api.get(
        "/api/library/works/1001/reader/image",
        params={"src": src},
    )
    assert response.status_code == 200
    assert response.headers["content-type"].startswith("image/png")
    assert response.content.startswith(b"\x89PNG")
    assert fetched == [src]

    # Served from cache on a second request without refetching.
    again = api.get("/api/library/works/1001/reader/image", params={"src": src})
    assert again.status_code == 200
    assert fetched == [src]

    # URLs not referenced by the work's reader HTML are refused.
    denied = api.get(
        "/api/library/works/1001/reader/image",
        params={"src": "https://evil.example/tracker.png"},
    )
    assert denied.status_code == 404
    assert fetched == [src]
    assert api.get("/api/library/works/99999/reader/image", params={"src": src}).status_code == 404


def test_auth_cookie_persistence(tmp_path: Path):
    settings = Settings(data_dir=tmp_path, min_interval=0, retries=0)
    app = create_app(settings)
    client = app.state.client
    client.verify_session = lambda: "tester"
    with TestClient(app) as api:
        response = api.post("/api/auth/cookie", json={"cookie": "_otwarchive_session=abc; other=1"})
        assert response.status_code == 200
        status = api.get("/api/auth/status").json()
        assert status["authenticated"] is True
        assert status["username"] == "tester"
        assert status["cookie_count"] >= 1

        # A new app instance restores the stored session.
        app2 = create_app(settings)
        with TestClient(app2) as api2:
            status2 = api2.get("/api/auth/status").json()
            assert status2["authenticated"] is True
            assert status2["username"] == "tester"
            logout = api2.post("/api/auth/logout").json()
            assert logout["authenticated"] is False
            assert api2.get("/api/auth/status").json()["authenticated"] is False
        app2.state.manager.stop()
        logout1 = api.post("/api/auth/logout").json()
        assert logout1["authenticated"] is False
    app.state.manager.stop()


def _wait_threads(manager, expected: int, timeout: float = 2.0) -> None:
    deadline = time.time() + timeout
    while time.time() < deadline:
        alive = [t for t in manager._threads if t.is_alive()]
        if len(alive) == expected:
            return
        time.sleep(0.02)
    alive = [t for t in manager._threads if t.is_alive()]
    raise AssertionError(f"Expected {expected} live job workers, got {len(alive)}")


def test_runtime_settings_update_persist_reset_and_validation(tmp_path: Path, monkeypatch):
    for var in (
        "AO3_MIN_INTERVAL",
        "AO3_TIMEOUT",
        "AO3_RETRIES",
        "AO3_CONCURRENCY",
        "AO3_JOB_WORKERS",
        "AO3_BULK_LIMIT",
        "AO3_BULK_MAX",
        "AO3_BULK_COLLECT_MAX",
        "AO3_USER_AGENT",
    ):
        monkeypatch.delenv(var, raising=False)

    settings = Settings(data_dir=tmp_path)
    app = create_app(settings)
    with TestClient(app) as api:
        meta = api.get("/api/meta").json()
        assert meta["job_workers"] == 2 and meta["concurrency"] == 2
        assert meta["host"] == "0.0.0.0" and meta["port"] == 8000
        assert "user_agent" in meta

        response = api.put(
            "/api/settings",
            json={
                "job_workers": 3,
                "concurrency": 4,
                "min_interval": 1.5,
                "timeout": 25,
                "retries": 1,
                "bulk_limit": 10,
                "bulk_max": 5,
                "bulk_collect_max": 50,
                "user_agent": "TestAgent/1.0",
            },
        )
        assert response.status_code == 200, response.text
        updated = response.json()
        assert updated["job_workers"] == 3 and updated["concurrency"] == 4
        assert updated["min_interval"] == 1.5 and updated["timeout"] == 25
        assert updated["retries"] == 1 and updated["user_agent"] == "TestAgent/1.0"
        assert updated["bulk_limit"] == 10 and updated["bulk_max"] == 5
        assert updated["bulk_collect_max"] == 50
        assert settings.concurrency == 4 and settings.bulk_max == 5
        assert app.state.client.base_headers["User-Agent"] == "TestAgent/1.0"
        assert app.state.client.limiter.min_interval == 1.5
        _wait_threads(app.state.manager, 3)

        runtime = api.get("/api/settings").json()["runtime"]
        assert runtime["job_workers"] == 3 and runtime["bulk_collect_max"] == 50
        read_only = api.get("/api/settings").json()["read_only"]
        assert read_only["data_dir"] == str(tmp_path)

        # Validation errors do not mutate settings.
        for bad in (
            {"bulk_max": 100, "bulk_collect_max": 50},
            {"job_workers": 0},
            {"concurrency": 999},
            {"min_interval": -1},
            {"min_interval": 0},
            {"retries": 11},
            {"user_agent": "   "},
            {"bulk_limit": 60, "bulk_collect_max": 50},
        ):
            assert api.put("/api/settings", json=bad).status_code == 400, bad
        assert settings.job_workers == 3 and settings.bulk_collect_max == 50

        # Shrinking the worker pool works without a restart.
        response = api.put("/api/settings", json={"job_workers": 1})
        assert response.status_code == 200
        _wait_threads(app.state.manager, 1)

        # A new app instance loads the persisted runtime overrides.
        app2 = create_app(Settings(data_dir=tmp_path))
        with TestClient(app2) as api2:
            meta2 = api2.get("/api/meta").json()
            assert meta2["job_workers"] == 1 and meta2["concurrency"] == 4
            assert meta2["min_interval"] == 1.5 and meta2["timeout"] == 25
            assert meta2["bulk_max"] == 5 and meta2["bulk_collect_max"] == 50
            assert meta2["user_agent"] == "TestAgent/1.0"
            assert app2.state.client.base_headers["User-Agent"] == "TestAgent/1.0"
            assert app2.state.client.limiter.min_interval == 1.5
            _wait_threads(app2.state.manager, 1)

            reset = api2.post("/api/settings/reset")
            assert reset.status_code == 200
            defaults = reset.json()
            assert defaults["job_workers"] == 2 and defaults["concurrency"] == 2
            assert defaults["min_interval"] == 5.0 and defaults["timeout"] == 40.0
            assert defaults["retries"] == 2 and defaults["bulk_limit"] == 50
            assert defaults["bulk_max"] == 200 and defaults["bulk_collect_max"] == 10000
            assert defaults["user_agent"] != "TestAgent/1.0"
            _wait_threads(app2.state.manager, 2)
            with db.connect(tmp_path / "library.db") as conn:
                assert store.get_setting(conn, "runtime_settings") is None
        app2.state.manager.stop()
    app.state.manager.stop()


def test_db_recovers_pending_jobs_on_restart(tmp_path: Path):
    db_path = tmp_path / "library.db"
    db.init_db(db_path)
    now = db.utcnow()
    with db.connect(db_path) as conn:
        cur = conn.execute(
            "INSERT INTO jobs (kind, status, total, completed, failed, payload, created_at, updated_at) "
            "VALUES ('download', 'running', 2, 1, 0, ?, ?, ?)",
            (db.json_dumps({"formats": ["html"]}), now, now),
        )
        download_id = cur.lastrowid
        conn.execute(
            "INSERT INTO job_items (job_id, work_id, title, formats, status, files_created, updated_at) "
            "VALUES (?, ?, ?, ?, 'done', ?, ?)",
            (
                download_id,
                1001,
                "The First Work",
                db.json_dumps(["html"]),
                db.json_dumps(["html"]),
                now,
            ),
        )
        conn.execute(
            "INSERT INTO job_items (job_id, work_id, title, formats, status, updated_at) "
            "VALUES (?, ?, ?, ?, 'running', ?)",
            (download_id, 1002, "Second Work", db.json_dumps(["html"]), now),
        )
        cur2 = conn.execute(
            "INSERT INTO jobs (kind, status, total, completed, failed, payload, created_at, updated_at) "
            "VALUES ('bulk', 'queued', 0, 0, 0, ?, ?, ?)",
            (
                db.json_dumps({"filters": {}, "formats": ["html"], "limit": 5, "offset": 0}),
                now,
                now,
            ),
        )
        bulk_id = cur2.lastrowid
        cur3 = conn.execute(
            "INSERT INTO jobs (kind, status, total, completed, failed, payload, cancel_requested, "
            "created_at, updated_at) VALUES ('download', 'queued', 1, 0, 0, ?, 1, ?, ?)",
            (db.json_dumps({"formats": ["html"]}), now, now),
        )
        cancelled_id = cur3.lastrowid
        conn.execute(
            "INSERT INTO job_items (job_id, work_id, formats, status, updated_at) "
            "VALUES (?, ?, ?, 'queued', ?)",
            (cancelled_id, 1001, db.json_dumps(["html"]), now),
        )

    # A restart runs schema init again: work should be preserved, not failed.
    db.init_db(db_path)
    with db.connect(db_path) as conn:
        job = conn.execute("SELECT * FROM jobs WHERE id = ?", (download_id,)).fetchone()
        assert job["status"] == "queued"
        assert job["total"] == 2 and job["completed"] == 1 and job["failed"] == 0
        statuses = [
            row["status"]
            for row in conn.execute(
                "SELECT status FROM job_items WHERE job_id = ? ORDER BY id", (download_id,)
            )
        ]
        assert statuses == ["done", "queued"]
        bulk = conn.execute("SELECT * FROM jobs WHERE id = ?", (bulk_id,)).fetchone()
        assert bulk["status"] == "queued" and bulk["message"].startswith("Collecting")
        cancelled = conn.execute("SELECT * FROM jobs WHERE id = ?", (cancelled_id,)).fetchone()
        assert cancelled["status"] == "cancelled"
        item = conn.execute(
            "SELECT status FROM job_items WHERE job_id = ?", (cancelled_id,)
        ).fetchone()
        assert item["status"] == "cancelled"


def test_manager_requeues_pending_jobs_and_only_runs_unfinished_items(tmp_path: Path):
    from ao3downloader.jobs import DownloadManager, get_job

    settings = Settings(data_dir=tmp_path, min_interval=0, retries=0, job_workers=1, concurrency=1)
    settings.ensure_dirs()
    db.init_db(settings.db_path)
    now = db.utcnow()
    with db.connect(settings.db_path) as conn:
        cur = conn.execute(
            "INSERT INTO jobs (kind, status, total, completed, failed, payload, created_at, updated_at) "
            "VALUES ('download', 'running', 2, 1, 0, ?, ?, ?)",
            (db.json_dumps({"formats": ["html"]}), now, now),
        )
        job_id = cur.lastrowid
        conn.execute(
            "INSERT INTO job_items (job_id, work_id, title, formats, status, files_created, updated_at) "
            "VALUES (?, 1001, 'The First Work', ?, 'done', ?, ?)",
            (job_id, db.json_dumps(["html"]), db.json_dumps(["html"]), now),
        )
        conn.execute(
            "INSERT INTO job_items (job_id, work_id, title, formats, status, updated_at) "
            "VALUES (?, 1002, 'Second Work', ?, 'running', ?)",
            (job_id, db.json_dumps(["html"]), now),
        )
    db.init_db(settings.db_path)

    fake = FakeAO3()
    client = SimpleNamespace(base_url="https://archiveofourown.org")
    fake.install(client)
    manager = DownloadManager(settings, client)
    try:
        deadline = time.time() + 5
        job = None
        while time.time() < deadline:
            job = get_job(settings.db_path, job_id)
            if job and job["status"] == "completed":
                break
            time.sleep(0.02)
        assert job and job["status"] == "completed", job
        assert job["total"] == 2 and job["completed"] == 2 and job["failed"] == 0
        assert [item["status"] for item in job["items"]] == ["done", "done"]
        # The previously done item was not downloaded again; only work 1002 ran.
        downloads = [call for call in fake.calls if call[0] == "download"]
        assert len(downloads) == 1
        assert "Second Work (1002)" in downloads[0][2]
    finally:
        manager.stop()


FIXTURES = Path(__file__).parent / "fixtures"


def seed_html_work(settings: Settings, work_id: int = 1001, title: str | None = None) -> dict:
    work = make_work(
        work_id,
        title=title or ("The First Work" if work_id == 1001 else "Second Work"),
    )
    folder = folder_for_work(work)
    relative = f"{folder}/{filename_for_format(work['title'], work_id, 'html')}"
    path = safe_join(settings.downloads_dir, relative)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text((FIXTURES / "ao3_download.html").read_text(encoding="utf-8"), encoding="utf-8")
    with db.connect(settings.db_path) as conn:
        store.upsert_work(conn, work, folder=folder)
        store.record_file(conn, work_id, "html", relative, path.stat().st_size, origin="ao3")
    return work


def test_reader_endpoint_and_progress_persistence(env):
    api, _app, _fake, settings = env
    seed_html_work(settings, 1001)
    response = api.get("/api/library/works/1001/reader")
    assert response.status_code == 200
    data = response.json()
    assert data["title"] == "Test Work"
    assert data["authors"] == ["Author One", "Author Two"]
    assert [chapter["title"] for chapter in data["chapters"]] == [
        "Chapter 1: Start",
        "Chapter 2: Finish",
    ]
    assert "Short summary." in data["intro_html"]
    assert "First chapter note." in data["chapters"][0]["html"]
    assert "alert(" not in data["chapters"][0]["html"]
    assert data["progress"] is None

    saved = api.post(
        "/api/library/works/1001/progress",
        json={"chapter_index": 1, "scroll_percent": 42.5, "chapter_title": "Chapter 2: Finish"},
    )
    assert saved.status_code == 200
    assert saved.json()["chapter_index"] == 1
    assert saved.json()["scroll_percent"] == 42.5
    assert saved.json()["chapter_title"] == "Chapter 2: Finish"

    again = api.get("/api/library/works/1001/reader").json()
    assert again["progress"]["chapter_index"] == 1
    assert again["progress"]["scroll_percent"] == 42.5

    library = api.post("/api/library/search", json={}).json()
    work = library["works"][0]
    assert work["progress"]["chapter_index"] == 1
    assert work["progress"]["scroll_percent"] == 42.5

    # Saving is clamped and progress disappears with the work.
    clamped = api.post(
        "/api/library/works/1001/progress",
        json={"chapter_index": -5, "scroll_percent": 999},
    ).json()
    assert clamped["chapter_index"] == 0 and clamped["scroll_percent"] == 100.0

    assert api.get("/api/library/works/1002/reader").status_code == 404
    assert (
        api.post("/api/library/works/99999/progress", json={"chapter_index": 0}).status_code == 404
    )
    assert api.delete("/api/library/works/1001").status_code == 200
    with db.connect(settings.db_path) as conn:
        assert store.get_progress(conn, 1001) is None


def test_convert_single_work_to_epub(env, monkeypatch):
    api, _app, _fake, settings = env
    monkeypatch.setattr(epub_lib.EpubImageFetcher, "fetch", lambda self, url: None)
    seed_html_work(settings, 1001)
    response = api.post("/api/library/works/1001/convert-epub")
    assert response.status_code == 200, response.text
    data = response.json()
    assert data["converted"] is True
    files = {file["format"]: file for file in data["work"]["files"]}
    assert files["epub"]["origin"] == "converted"
    assert files["html"]["origin"] == "ao3"
    path = safe_join(settings.downloads_dir, files["epub"]["relative_path"])
    zip_bytes = storage.read(path)
    assert len(zip_bytes) > 500
    assert zip_bytes[:2] == b"PK"
    served = api.get("/api/library/works/1001/files/epub")
    assert served.status_code == 200
    assert served.headers["content-type"].startswith("application/epub+zip")
    assert served.content == zip_bytes

    # A converted EPUB may be rebuilt.
    again = api.post("/api/library/works/1001/convert-epub")
    assert again.status_code == 200

    # An official AO3 EPUB is never overwritten.
    seed_html_work(settings, 1002)
    with db.connect(settings.db_path) as conn:
        store.record_file(conn, 1002, "epub", "somewhere/official.epub", 10, origin="ao3")
    conflict = api.post("/api/library/works/1002/convert-epub")
    assert conflict.status_code == 409
    assert "ao3" in conflict.json()["detail"].lower()

    # No HTML file -> 400.
    api.post("/api/library/search", json={})  # no-op sanity
    with db.connect(settings.db_path) as conn:
        store.upsert_work(conn, make_work(1003, title="No HTML"))
    missing = api.post("/api/library/works/1003/convert-epub")
    assert missing.status_code == 400
    assert "No HTML" in missing.json()["detail"]


def test_convert_selection_and_whole_library_jobs(env, monkeypatch):
    api, _app, _fake, settings = env
    monkeypatch.setattr(epub_lib.EpubImageFetcher, "fetch", lambda self, url: None)
    seed_html_work(settings, 1001)
    seed_html_work(settings, 1002)
    with db.connect(settings.db_path) as conn:
        store.upsert_work(conn, make_work(1003, title="No HTML Work"))

    response = api.post("/api/library/convert-epub", json={"work_ids": [1001]})
    assert response.status_code == 202, response.text
    job = wait_job(api, response.json()["id"])
    assert job["kind"] == "convert"
    assert job["status"] == "completed"
    assert job["items"][0]["status"] == "done"
    assert job["items"][0]["files_created"] == ["epub"]
    work = api.get("/api/library/works/1001").json()
    assert any(f["format"] == "epub" and f["origin"] == "converted" for f in work["files"])

    # Whole-library conversion only targets works with HTML and no EPUB yet.
    response = api.post("/api/library/convert-epub", json={"all": True})
    assert response.status_code == 202, response.text
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    assert job["total"] == 1
    assert job["items"][0]["work_id"] == 1002
    work2 = api.get("/api/library/works/1002").json()
    assert any(f["format"] == "epub" and f["origin"] == "converted" for f in work2["files"])
    no_html = api.get("/api/library/works/1003").json()
    assert [f["format"] for f in no_html["files"]] == []

    nothing = api.post("/api/library/convert-epub", json={"all": True})
    assert nothing.status_code == 400
    assert "No works" in nothing.json()["detail"]

    empty = api.post("/api/library/convert-epub", json={"work_ids": []})
    assert empty.status_code == 400


def test_convert_force_reconvert_rebuilds_converted_epub_only(env, monkeypatch):
    api, _app, _fake, settings = env
    monkeypatch.setattr(epub_lib.EpubImageFetcher, "fetch", lambda self, url: None)
    seed_html_work(settings, 1001)
    seed_html_work(settings, 1002)
    seed_html_work(settings, 1003)
    with db.connect(settings.db_path) as conn:
        store.record_file(conn, 1003, "epub", "somewhere/official.epub", 10, origin="ao3")

    # First conversion creates EPUBs for 1001 and 1002, leaving official 1003 alone.
    response = api.post("/api/library/convert-epub", json={"all": True})
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    assert sorted(item["work_id"] for item in job["items"]) == [1001, 1002]

    with db.connect(settings.db_path) as conn:
        epub_file = next(
            f
            for f in store.get_work(conn, source="ao3", work_id=1001)["files"]
            if f["format"] == "epub"
        )
    epub_path = safe_join(settings.downloads_dir, epub_file["relative_path"])
    storage.write(epub_path, b"stale converted epub")

    # Without force, an existing converted EPUB is skipped.
    response = api.post(
        "/api/library/convert-epub", json={"items": [{"source": "ao3", "id": 1001}]}
    )
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    assert job["items"][0]["status"] == "skipped"
    assert storage.read(epub_path) == b"stale converted epub"

    # Force rebuilds it from HTML.
    response = api.post(
        "/api/library/convert-epub",
        json={"items": [{"source": "ao3", "id": 1001}], "force": True},
    )
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    assert job["items"][0]["status"] == "done"
    assert storage.read(epub_path)[:2] == b"PK"
    assert len(storage.read(epub_path)) > 500

    # Force whole-library rebuild targets converted EPUBs but not official ones.
    response = api.post("/api/library/convert-epub", json={"all": True, "force": True})
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    assert sorted(item["work_id"] for item in job["items"]) == [1001, 1002]

    # Single-work force never overwrites an official EPUB either.
    conflict = api.post("/api/library/works/1003/convert-epub", params={"force": "true"})
    assert conflict.status_code == 409
    assert "ao3" in conflict.json()["detail"].lower()


def test_convert_job_runs_independently_from_download_workers_and_pause(env, monkeypatch):
    api, app, _fake, settings = env
    monkeypatch.setattr(epub_lib.EpubImageFetcher, "fetch", lambda self, url: None)
    seed_html_work(settings, 1001)
    seed_html_work(settings, 1002)
    app.state.manager.set_job_workers(1)

    started = threading.Event()
    release = threading.Event()
    original_download = app.state.client.download_to_path

    def slow_download(url, destination, fmt, referer=None):
        if "/1001/" in str(url) and fmt == "html":
            started.set()
            assert release.wait(timeout=10)
        return original_download(url, destination, fmt, referer=referer)

    monkeypatch.setattr(app.state.client, "download_to_path", slow_download)

    download = api.post(
        "/api/downloads",
        json={"work_ids": [1001], "formats": ["html"]},
    ).json()
    assert started.wait(timeout=5)

    # The single download worker is busy, yet conversion gets its own local
    # worker and completes in parallel.
    convert = api.post("/api/library/convert-epub", json={"work_ids": [1002]})
    assert convert.status_code == 202
    convert_job = wait_job(api, convert.json()["id"], timeout=5)
    assert convert_job["status"] == "completed"
    assert convert_job["source"] == "local"
    assert convert_job["items"][0]["status"] == "done"

    # A globally paused download queue also does not pause conversion jobs.
    release.set()
    assert wait_job(api, download["id"])["status"] == "completed"
    assert api.post("/api/jobs/pause").json()["paused"] is True
    paused_download = api.post(
        "/api/downloads",
        json={"work_ids": [1001], "formats": ["html"]},
    ).json()
    assert paused_download["status"] == "paused"
    convert2 = api.post(
        "/api/library/convert-epub",
        json={"items": [{"source": "ao3", "id": 1002}], "force": True},
    )
    assert convert2.status_code == 202
    convert_job2 = wait_job(api, convert2.json()["id"], timeout=5)
    assert convert_job2["status"] == "completed"
    assert convert_job2["items"][0]["status"] == "done"
    assert api.get(f"/api/jobs/{paused_download['id']}").json()["status"] == "paused"
    api.post("/api/jobs/resume")
    assert wait_job(api, paused_download["id"])["status"] == "completed"


def test_convert_job_skips_work_without_html(env, monkeypatch):
    api, _app, _fake, settings = env
    monkeypatch.setattr(epub_lib.EpubImageFetcher, "fetch", lambda self, url: None)
    seed_html_work(settings, 1001)
    with db.connect(settings.db_path) as conn:
        store.upsert_work(conn, make_work(1002, title="No HTML Work"))
    response = api.post("/api/library/convert-epub", json={"work_ids": [1001, 1002]})
    job = wait_job(api, response.json()["id"])
    assert job["status"] == "completed"
    statuses = {item["work_id"]: item["status"] for item in job["items"]}
    assert statuses == {1001: "done", 1002: "skipped"}
    skipped = next(item for item in job["items"] if item["work_id"] == 1002)
    assert "No HTML" in (skipped["error"] or "")


def test_library_export_selected_works_zip(env, monkeypatch):
    api, _app, _fake, settings = env
    monkeypatch.setattr(epub_lib.EpubImageFetcher, "fetch", lambda self, url: None)
    seed_html_work(settings, 1001)
    seed_html_work(settings, 1002)
    converted = api.post("/api/library/works/1001/convert-epub")
    assert converted.status_code == 200, converted.text

    response = api.post(
        "/api/library/export",
        json={
            "items": [
                {"source": "ao3", "id": 1001},
                {"source": "ao3", "id": 1002},
            ],
            "format": "html",
        },
    )
    assert response.status_code == 200, response.text
    assert response.headers["content-type"].startswith("application/zip")
    assert "ao3downloader-html.zip" in response.headers["content-disposition"]
    assert response.headers["x-exported-works"] == "2"
    assert response.headers["x-skipped-works"] == "0"
    with db.connect(settings.db_path) as conn:
        paths = {}
        for work_id in (1001, 1002):
            work = store.get_work(conn, source="ao3", work_id=work_id)
            paths[work_id] = next(
                file["relative_path"] for file in work["files"] if file["format"] == "html"
            )
    with zipfile.ZipFile(io.BytesIO(response.content)) as archive:
        assert sorted(archive.namelist()) == sorted(paths.values())
        for relative in paths.values():
            expected = safe_join(settings.downloads_dir, relative).read_bytes()
            assert archive.read(relative) == expected
    assert list((settings.data_dir / "tmp").glob("export-*.zip")) == []

    flat_response = api.post(
        "/api/library/export",
        json={
            "items": [
                {"source": "ao3", "id": 1001},
                {"source": "ao3", "id": 1002},
            ],
            "format": "html",
            "flat": True,
        },
    )
    assert flat_response.status_code == 200, flat_response.text
    with zipfile.ZipFile(io.BytesIO(flat_response.content)) as archive:
        flat_names = sorted(archive.namelist())
        assert flat_names == ["Second Work (1002).html", "The First Work (1001).html"]
        assert all("/" not in name for name in flat_names)
        assert (
            archive.read("The First Work (1001).html")
            == safe_join(settings.downloads_dir, paths[1001]).read_bytes()
        )

    epub_response = api.post(
        "/api/library/export",
        json={
            "items": [
                {"source": "ao3", "id": 1001},
                {"source": "ao3", "id": 1002},
            ],
            "format": "epub",
        },
    )
    assert epub_response.status_code == 200, epub_response.text
    assert epub_response.headers["x-exported-works"] == "1"
    assert epub_response.headers["x-skipped-works"] == "1"
    with db.connect(settings.db_path) as conn:
        work = store.get_work(conn, source="ao3", work_id=1001)
        epub_path = next(
            file["relative_path"] for file in work["files"] if file["format"] == "epub"
        )
    with zipfile.ZipFile(io.BytesIO(epub_response.content)) as archive:
        assert archive.namelist() == [epub_path]

    missing = api.post(
        "/api/library/export",
        json={"items": [{"source": "ao3", "id": 1001}], "format": "mobi"},
    )
    assert missing.status_code == 400
    assert "MOBI" in missing.json()["detail"]
    empty = api.post("/api/library/export", json={"items": [], "format": "html"})
    assert empty.status_code == 400
    assert "No works selected" in empty.json()["detail"]


def test_library_export_many_works_uses_temp_zip_on_disk(env):
    api, _app, _fake, settings = env
    items = []
    with db.connect(settings.db_path) as conn:
        for index in range(60):
            work_id = 2001 + index
            work = make_work(work_id, title=f"Bulk Work {work_id}")
            folder = folder_for_work(work)
            relative = f"{folder}/{filename_for_format(work['title'], work_id, 'html')}"
            path = safe_join(settings.downloads_dir, relative)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f"<p>Work {work_id}</p>", encoding="utf-8")
            store.upsert_work(conn, work, folder=folder)
            store.record_file(conn, work_id, "html", relative, path.stat().st_size, origin="ao3")
            items.append({"source": "ao3", "id": work_id})
    response = api.post("/api/library/export", json={"items": items, "format": "html"})
    assert response.status_code == 200, response.text
    assert response.headers["x-exported-works"] == "60"
    with zipfile.ZipFile(io.BytesIO(response.content)) as archive:
        assert len(archive.namelist()) == 60
    assert list((settings.data_dir / "tmp").glob("export-*.zip")) == []


def test_missing_file_on_disk_returns_404(env):
    api, _app, _fake, settings = env
    response = api.post("/api/downloads", json={"work_ids": [1001], "formats": ["html"]})
    wait_job(api, response.json()["id"])
    path = (
        settings.downloads_dir
        / "Example Fandom"
        / "alice"
        / "The First Work (1001)"
        / "The First Work.html"
    )
    storage.delete(path)
    assert api.get("/api/library/works/1001/files/html").status_code == 404
    assert api.get("/api/library/works/1001/reader").status_code == 404


def test_update_rebuilds_converted_epub(env, monkeypatch):
    api, _app, _fake, settings = env
    seed_html_work(settings)
    monkeypatch.setattr(epub_lib.EpubImageFetcher, "fetch", lambda self, url: None)
    assert api.post("/api/library/works/1001/convert-epub").status_code == 200
    html = (FIXTURES / "ao3_download.html").read_text(encoding="utf-8")

    def download(url, destination, fmt, referer=None):
        destination.write_text(html.replace("Second line", "Changed line"), encoding="utf-8")
        return 1

    _app.state.client.download_to_path = download
    job = api.post("/api/downloads", json={"work_ids": [1001], "formats": ["html"]}).json()
    assert wait_job(api, job["id"])["status"] == "completed"
    data = api.get("/api/library/works/1001/files/epub?download=1").content
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        text = "".join(
            archive.read(name).decode() for name in archive.namelist() if name.endswith(".xhtml")
        )
    assert "Changed line" in text


def test_bulk_collector_restart_does_not_requeue_flushed_chunks(tmp_path: Path):
    from ao3downloader.jobs import DownloadManager, get_job, list_jobs

    settings = Settings(
        data_dir=tmp_path, min_interval=0, retries=0, job_workers=1, bulk_max=20, bulk_limit=40
    )
    settings.ensure_dirs()
    db.init_db(settings.db_path)
    fake = FakeAO3()
    for wid in range(1, 41):
        fake.works[wid] = make_work(wid)
        fake.formats[wid], fake.ts[wid] = ["html"], 1
    fake.search_ids = list(range(1, 41))
    client = SimpleNamespace(base_url="https://archiveofourown.org")
    fake.install(client)
    inner_search = client.search
    second_page = threading.Event()

    def interrupted_search(filters, *, priority="high"):
        if int(filters.get("page") or 1) == 2:
            manager._stop.set()  # the server shuts down while page 2 loads
            second_page.set()
        return inner_search(filters, priority=priority)

    client.search = interrupted_search
    manager = DownloadManager(settings, client)
    job = manager.submit_bulk({}, ["html"], 40)
    assert second_page.wait(5)
    manager.stop()
    for thread in manager._threads:
        thread.join(5)
    stopped = get_job(settings.db_path, job["id"])
    assert stopped["status"] == "queued"
    assert len(stopped["payload"]["bulk_state"]["collected"]) == 20
    assert all("bulk_state" not in j["payload"] for j in list_jobs(settings.db_path))

    db.init_db(settings.db_path)
    client.search = inner_search
    manager = DownloadManager(settings, client)
    try:
        deadline = time.time() + 10
        while time.time() < deadline:
            jobs = list_jobs(settings.db_path, include_items=True)
            if all(j["status"] == "completed" for j in jobs):
                break
            time.sleep(0.02)
        queued = [i["work_id"] for j in jobs if j["kind"] == "download" for i in j["items"]]
        assert sorted(queued) == list(range(1, 41))
    finally:
        manager.stop()


def test_malformed_input_is_a_client_error(env):
    api, *_ = env
    assert api.post("/api/search/parse-url", json={"url": "https://[bad"}).status_code == 400
    assert api.get(f"/api/library/works/{10**30}").status_code == 400


def test_env_settings_are_clamped_to_editable_bounds(monkeypatch):
    monkeypatch.setenv("AO3_RETRIES", "99")
    monkeypatch.setenv("AO3_BULK_COLLECT_MAX", "300")
    monkeypatch.setenv("AO3_BULK_LIMIT", "5000")
    settings = Settings.from_env()
    assert (settings.retries, settings.bulk_limit) == (10, 300)


def test_epub_image_fetcher_refuses_private_hosts():
    fetcher = epub_lib.EpubImageFetcher("test")
    try:
        for url in ("http://127.0.0.1:1/x.png", "http://192.168.1.1/x.png", "http://[::1]/x.png"):
            assert fetcher.fetch(url) is None
            assert not epub_lib._is_public_host(url)
    finally:
        fetcher.close()


def test_retry_job_requeues_only_failed_works(env):
    api, _app, fake, _settings = env
    fake.formats[1002] = []
    job = api.post("/api/downloads", json={"work_ids": [1001, 1002], "formats": ["epub"]}).json()
    assert wait_job(api, job["id"])["status"] == "partial"
    downloads = len(fake.calls)

    fake.formats[1002] = ["epub"]
    assert api.post(f"/api/jobs/{job['id']}/retry").status_code == 200
    job = wait_job(api, job["id"])
    assert job["status"] == "completed"
    assert job["completed"] == 2 and job["failed"] == 0 and job["error"] is None
    assert len(fake.calls) == downloads + 1  # the finished work is not downloaded again

    assert api.post(f"/api/jobs/{job['id']}/retry").status_code == 409
    assert api.post("/api/jobs/9999/retry").status_code == 404


def test_reading_status_filter_sort_and_reset(env):
    api, _app, fake, settings = env
    fake.works[1003] = make_work(1003, title="Third Work", complete=False, chapters_current=2)
    fake.formats[1003] = ["html"]
    fake.ts[1003] = 1700000200
    job = api.post("/api/downloads", json={"work_ids": [1001, 1002, 1003]}).json()
    wait_job(api, job["id"])

    def ids(**filters):
        result = api.post("/api/library/search", json={"filters": filters}).json()
        assert all(
            filters.get("reading_status") in (None, w["reading_status"]) for w in result["works"]
        )
        # "Select all" must match exactly the works the same filters list.
        selected = api.post("/api/library/select", json={"filters": filters}).json()["works"]
        assert {w["id"] for w in selected} == {w["id"] for w in result["works"]}
        assert all(w["title"] and w["files"] == [{"format": "html"}] for w in selected)
        return [work["id"] for work in result["works"]]

    def read(work_id, chapter, percent):
        body = {"chapter_index": chapter, "scroll_percent": percent}
        assert api.post(f"/api/library/works/{work_id}/progress", json=body).status_code == 200

    read(1002, 0, 99)  # last known chapter
    with db.connect(settings.db_path) as conn:
        conn.execute("UPDATE reading_progress SET updated_at = '2025-01-01T00:00:00+00:00'")
    read(1001, 0, 99)  # two more chapters to go
    assert ids(reading_status="unread") == [1003]
    assert ids(reading_status="reading") == [1001]
    assert ids(reading_status="finished") == [1002]
    assert ids(sort_column="last_read") == [1001, 1002, 1003]

    assert api.delete("/api/library/works/ao3/1001/progress").json() == {"deleted": True}
    assert sorted(ids(reading_status="unread")) == [1001, 1003]


def test_update_all_incomplete_and_library_formats_in_search(env):
    api, _app, _fake, _settings = env
    assert api.post("/api/library/update", json={"all_incomplete": True}).status_code == 400
    job = api.post("/api/downloads", json={"work_ids": [1001, 1002]}).json()
    wait_job(api, job["id"])

    job = api.post("/api/library/update", json={"all_incomplete": True}).json()
    assert [item["work_id"] for item in wait_job(api, job["id"])["items"]] == [1002]

    api.delete("/api/library/works/1002")
    works = api.post("/api/search", json={}).json()["works"]
    assert {work["id"]: work["library_formats"] for work in works} == {1001: ["html"], 1002: []}


def test_web_files_are_revalidated_after_an_update(env):
    api = env[0]
    for path in ("/", "/static/app.js", "/static/styles.css"):
        assert api.get(path).headers["cache-control"] == "no-cache"
    etag = api.get("/static/app.js").headers["etag"]
    assert api.get("/static/app.js", headers={"If-None-Match": etag}).status_code == 304
