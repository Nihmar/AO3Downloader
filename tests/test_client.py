from __future__ import annotations

import json
import threading
import time
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import pytest

from ao3downloader.ao3 import (
    AO3AuthError,
    AO3Client,
    AO3RateLimited,
    AO3Unavailable,
    DownloadError,
    LoginRequiredError,
)
from ao3downloader.ao3.client import RateLimiter
from ao3downloader.config import Settings

FIXTURES = Path(__file__).parent / "fixtures"


def fixture(name: str) -> str:
    return (FIXTURES / name).read_text(encoding="utf-8")


class MockAO3:
    """Tiny threaded HTTP server standing in for archiveofourown.org."""

    def __init__(self) -> None:
        self.requests: list[dict] = []
        self.handler = lambda req: (404, {}, "not found")
        outer = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *args):  # noqa: D401 - silence test server logs
                return

            def _handle(self):
                split = urlsplit(self.path)
                length = int(self.headers.get("Content-Length") or 0)
                body = self.rfile.read(length) if length else b""
                req = {
                    "method": self.command,
                    "path": split.path,
                    "query": parse_qs(split.query),
                    "headers": {k.lower(): v for k, v in self.headers.items()},
                    "body": body,
                }
                outer.requests.append(req)
                status, headers, payload = outer.handler(req)
                if isinstance(payload, str):
                    payload = payload.encode()
                self.send_response(status)
                for key, value in headers.items():
                    self.send_header(key, value)
                if not any(k.lower() == "content-length" for k in headers):
                    self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                if payload:
                    self.wfile.write(payload)

            do_GET = _handle
            do_POST = _handle

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.base_url = f"http://127.0.0.1:{self.server.server_address[1]}"
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def close(self) -> None:
        self.server.shutdown()
        self.server.server_close()


@contextmanager
def ao3_server(handler):
    server = MockAO3()
    server.handler = handler
    try:
        yield server
    finally:
        server.close()


def make_client(tmp_path: Path, base_url: str, **overrides) -> AO3Client:
    settings = Settings(
        data_dir=tmp_path,
        ao3_base_url=base_url,
        min_interval=0,
        timeout=5,
        retries=overrides.pop("retries", 0),
        **overrides,
    )
    return AO3Client(settings)


def test_search_and_fetch_work_and_autocomplete(tmp_path):
    def handler(req):
        if req["path"] == "/works/search":
            return 200, {"Content-Type": "text/html"}, fixture("search_results.html")
        if req["path"] == "/works/1001":
            return 200, {"Content-Type": "text/html"}, fixture("work_page.html")
        if req["path"] == "/autocomplete/fandom":
            return (
                200,
                {"Content-Type": "application/json"},
                json.dumps([{"id": "Example Fandom", "name": "Example Fandom"}]),
            )
        return 404, {}, "not found"

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        result = client.search({"fandom_names": ["Example Fandom"], "complete": "T"})
        assert result["total"] == 42
        assert result["pages"] == 3
        assert [w["id"] for w in result["works"]] == [1001, 1002]
        assert "work_search%5Bfandom_names%5D=Example+Fandom" in result["search_url"]

        work = client.fetch_work(1001)
        assert work["work"]["title"] == "The First Work"
        assert work["formats"] == ["html", "epub", "pdf"]
        assert work["format_urls"]["html"].startswith(f"{srv.base_url}/downloads/1001/")

        assert client.autocomplete("fandom", "Example") == ["Example Fandom"]
        # Cached on second call.
        assert client.autocomplete("fandom", "Example") == ["Example Fandom"]
        paths = [r["path"] for r in srv.requests]
        assert paths.count("/autocomplete/fandom") == 1
        auto_req = next(r for r in srv.requests if r["path"] == "/autocomplete/fandom")
        assert auto_req["query"]["term"] == ["Example"]
        assert auto_req["headers"]["x-requested-with"] == "XMLHttpRequest"
        assert "/works/search" in auto_req["headers"]["referer"]
        client.close()


def test_login_with_credentials(tmp_path):
    post_body = {}

    def handler(req):
        if req["path"] == "/users/login" and req["method"] == "GET":
            return (
                200,
                {"Content-Type": "text/html"},
                '<form><input type="hidden" name="authenticity_token" value="tok123" /></form>',
            )
        if req["path"] == "/users/login" and req["method"] == "POST":
            post_body["body"] = req["body"].decode()
            return (
                302,
                {
                    "Location": "/users/tester",
                    "Set-Cookie": "_otwarchive_session=session-value; Path=/; HttpOnly",
                },
                "",
            )
        return 404, {}, "not found"

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        assert client.login("tester", "secret") == "tester"
        assert "authenticity_token=tok123" in post_body["body"]
        assert "user%5Blogin%5D=tester" in post_body["body"]
        assert "user%5Bpassword%5D=secret" in post_body["body"]
        assert client.http.cookies.get("_otwarchive_session") == "session-value"
        cookies = client.cookies_for_storage()
        assert any(c["name"] == "_otwarchive_session" for c in cookies)
        client.close()


def test_login_rejected(tmp_path):
    def handler(req):
        if req["method"] == "GET":
            return (
                200,
                {"Content-Type": "text/html"},
                '<input name="authenticity_token" value="tok" />',
            )
        return (
            200,
            {"Content-Type": "text/html"},
            '<div class="error">Invalid username or password</div>',
        )

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        with pytest.raises(AO3AuthError, match="Invalid username or password"):
            client.login("tester", "wrong")
        client.close()


def test_cookie_import_and_persistence(tmp_path):
    def handler(req):
        if req["path"] == "/":
            cookie = req["headers"].get("cookie", "")
            if "_otwarchive_session=abc" in cookie:
                return (
                    200,
                    {"Content-Type": "text/html"},
                    '<nav id="greeting"><a href="/users/tester">Hi, tester!</a></nav>',
                )
            return 200, {"Content-Type": "text/html"}, '<div id="login">Log In</div>'
        return 404, {}, "not found"

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        assert client.login_with_cookie("Cookie: _otwarchive_session=abc; other=1") == "tester"
        assert client.username == "tester"
        stored = client.cookies_for_storage()
        assert {c["name"] for c in stored} >= {"_otwarchive_session", "other"}

        client2 = make_client(tmp_path, srv.base_url)
        client2.load_cookies(stored)
        assert client2.verify_session() == "tester"
        client.close()
        client2.close()


def test_autocomplete_does_not_wait_behind_slow_download_limiter(tmp_path):
    def handler(req):
        if req["path"] == "/autocomplete/fandom":
            return (
                200,
                {"Content-Type": "application/json"},
                json.dumps([{"id": "Example Fandom", "name": "Example Fandom"}]),
            )
        return 404, {}, "not found"

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        client.limiter.min_interval = 100.0  # downloads/search are effectively paused
        started = time.monotonic()
        assert client.autocomplete("fandom", "Example") == ["Example Fandom"]
        assert client.autocomplete("fandom", "Other") == ["Example Fandom"]
        elapsed = time.monotonic() - started
        assert elapsed < 2.0, elapsed
        client.close()


def test_rate_limiter_fast_lane_for_interactive_requests():
    limiter = RateLimiter(0.2)
    limiter.wait("high")  # occupy the current slot
    order: list[str] = []

    def worker(label: str, priority: str) -> None:
        limiter.wait(priority)
        order.append(label)

    low = threading.Thread(target=worker, args=("low", "low"))
    low.start()
    time.sleep(0.05)
    high = threading.Thread(target=worker, args=("high", "high"))
    high.start()
    low.join(timeout=3)
    high.join(timeout=3)
    assert order == ["high", "low"], order


def test_search_results_are_cached_briefly(tmp_path):
    search_calls = {"count": 0}

    def handler(req):
        if req["path"] == "/works/search":
            search_calls["count"] += 1
            return 200, {"Content-Type": "text/html"}, fixture("search_results.html")
        return 404, {}, "not found"

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        first = client.search({"query": "test"})
        assert first["cached"] is False
        second = client.search({"query": "test"})
        assert second["cached"] is True
        assert second["total"] == first["total"] == 42
        assert search_calls["count"] == 1
        # Changing filters/page or logging out bypasses/clears the cache.
        third = client.search({"query": "test", "page": 2})
        assert third["cached"] is False
        assert search_calls["count"] == 2
        client.clear_session()
        fourth = client.search({"query": "test"})
        assert fourth["cached"] is False
        assert search_calls["count"] == 3
        client.close()


def test_archive_cookie_domain_handling(tmp_path):
    client = make_client(tmp_path, "https://archiveofourown.org")
    client.load_cookies(
        [{"name": "_otwarchive_session", "value": "abc", "domain": "archiveofourown.org"}]
    )
    jar = list(client.http.cookies.jar)
    assert len(jar) == 1
    assert jar[0].domain == ".archiveofourown.org"
    stored = client.cookies_for_storage()
    assert stored[0]["name"] == "_otwarchive_session"
    assert stored[0]["domain"] == ".archiveofourown.org"
    client.close()


def test_download_binary_success(tmp_path):
    payload = b"EPUB-BINARY-" * 100
    seen_headers = {}

    def handler(req):
        seen_headers.update(req["headers"])
        return 200, {"Content-Type": "application/epub+zip"}, payload

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        dest = tmp_path / "out" / "work.epub"
        size = client.download_to_path(
            f"{srv.base_url}/downloads/1001/work.epub",
            dest,
            "epub",
            referer=f"{srv.base_url}/works/1001",
        )
        assert size == len(payload)
        assert dest.read_bytes() == payload
        assert not dest.with_name(dest.name + ".part").exists()
        assert seen_headers["referer"].endswith("/works/1001")
        client.close()


def test_download_html_success_and_fallback(tmp_path):
    html = "<!DOCTYPE html><html><body><h1>Official HTML</h1></body></html>"

    def handler(req):
        return 200, {"Content-Type": "text/html; charset=utf-8"}, html

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        dest = tmp_path / "work.html"
        assert client.download_to_path(f"{srv.base_url}/downloads/1/x.html", dest, "html") == len(
            html.encode()
        )
        assert dest.read_text() == html

        fallback = tmp_path / "fallback.html"
        size = client.download_html_fallback(1001, fallback)
        assert size == len(html.encode())
        assert fallback.read_text() == html
        client.close()


def test_download_html_for_non_html_format_rejected(tmp_path):
    def handler(req):
        return 200, {"Content-Type": "text/html"}, "<html>Not a PDF</html>"

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        with pytest.raises(DownloadError, match="HTML page instead of a PDF"):
            client.download_to_path(f"{srv.base_url}/downloads/1/x.pdf", tmp_path / "x.pdf", "pdf")
        assert not (tmp_path / "x.pdf").exists()
        client.close()


def test_download_login_page_detected(tmp_path):
    body = (
        "<html><head><title>Log In</title></head><body>"
        "This work is only available to registered users of the Archive.</body></html>"
    )

    def handler(req):
        return 200, {"Content-Type": "text/html"}, body

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url)
        with pytest.raises(LoginRequiredError):
            client.download_to_path(
                f"{srv.base_url}/downloads/1/x.html", tmp_path / "x.html", "html"
            )
        client.close()


def test_rate_limit_and_server_errors(tmp_path):
    def handler(req):
        return 429, {"Content-Type": "text/plain"}, "bot overloaded"

    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url, retries=0)
        with pytest.raises(AO3RateLimited):
            client.search({"query": "test"})
        client.close()

    def handler503(req):
        return 503, {"Content-Type": "text/html"}, "Page Responding Too Slowly"

    with ao3_server(handler503) as srv:
        client = make_client(tmp_path, srv.base_url, retries=0)
        with pytest.raises(AO3Unavailable, match="HTTP 503"):
            client.search({"query": "test"})
        client.close()


def test_retries_on_503_then_succeeds(tmp_path, monkeypatch):
    calls = {"n": 0}

    def handler(req):
        calls["n"] += 1
        if calls["n"] == 1:
            return 503, {"Content-Type": "text/html"}, "slow"
        return 200, {"Content-Type": "text/html"}, fixture("search_results.html")

    sleeps = []
    monkeypatch.setattr(
        "ao3downloader.ao3.client.time.sleep", lambda seconds: sleeps.append(seconds)
    )
    with ao3_server(handler) as srv:
        client = make_client(tmp_path, srv.base_url, retries=1)
        result = client.search({"query": "test"})
        assert result["total"] == 42
        assert len(sleeps) == 1 and sleeps[0] == 5.0
        client.close()
