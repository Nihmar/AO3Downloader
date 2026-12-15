from __future__ import annotations

from pathlib import Path

import httpx
import pytest

from ao3downloader.ao3 import (
    AO3Client,
    AO3RateLimited,
    AO3Unavailable,
    DownloadError,
    LoginRequiredError,
)
from ao3downloader.config import Settings

FIXTURES = Path(__file__).parent / "fixtures"


def make_client(tmp_path: Path, handler, **overrides) -> AO3Client:
    settings = Settings(
        data_dir=tmp_path,
        min_interval=0,
        timeout=5,
        retries=overrides.pop("retries", 0),
        **overrides,
    )
    client = AO3Client(settings)
    client.http.close()
    client.http = httpx.Client(
        transport=httpx.MockTransport(handler),
        headers=client.http.headers,
        timeout=5,
        follow_redirects=True,
    )
    return client


def fixture(name: str) -> str:
    return (FIXTURES / name).read_text(encoding="utf-8")


def test_search_and_fetch_work_and_autocomplete(tmp_path):
    requests_seen = []

    def handler(request: httpx.Request) -> httpx.Response:
        requests_seen.append(str(request.url))
        if request.url.path == "/works/search":
            return httpx.Response(200, text=fixture("search_results.html"))
        if request.url.path == "/works/1001":
            return httpx.Response(200, text=fixture("work_page.html"))
        if request.url.path == "/autocomplete/fandom":
            return httpx.Response(200, json=[{"id": "Example Fandom", "name": "Example Fandom"}])
        return httpx.Response(404, text="not found")

    client = make_client(tmp_path, handler)
    result = client.search({"fandom_names": ["Example Fandom"], "complete": "T"})
    assert result["total"] == 42
    assert result["pages"] == 3
    assert [w["id"] for w in result["works"]] == [1001, 1002]
    assert "work_search%5Bfandom_names%5D=Example+Fandom" in result["search_url"]

    work = client.fetch_work(1001)
    assert work["work"]["title"] == "The First Work"
    assert work["formats"] == ["html", "epub", "pdf"]
    assert work["format_urls"]["html"].startswith("https://archiveofourown.org/downloads/1001/")

    assert client.autocomplete("fandom", "Example") == ["Example Fandom"]
    # Cached on second call.
    assert client.autocomplete("fandom", "Example") == ["Example Fandom"]
    assert len([u for u in requests_seen if "/autocomplete/" in u]) == 1


def test_autocomplete_headers_are_browser_like(tmp_path):
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen.update(dict(request.headers))
        return httpx.Response(200, json=[])

    client = make_client(tmp_path, handler)
    assert client.autocomplete("character", "Alice") == []
    assert seen["x-requested-with"] == "XMLHttpRequest"
    assert "/works/search" in seen["referer"]


def test_login_with_credentials(tmp_path):
    post_data = {}

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/users/login" and request.method == "GET":
            return httpx.Response(
                200,
                text='<form><input type="hidden" name="authenticity_token" value="tok123" /></form>',
            )
        if request.url.path == "/users/login" and request.method == "POST":
            post_data["body"] = request.content.decode()
            return httpx.Response(
                302,
                headers={
                    "Location": "/users/tester",
                    "Set-Cookie": (
                        "_otwarchive_session=session-value; Path=/; "
                        "Domain=archiveofourown.org; HttpOnly"
                    ),
                },
            )
        return httpx.Response(404)

    client = make_client(tmp_path, handler)
    assert client.login("tester", "secret") == "tester"
    assert "authenticity_token=tok123" in post_data["body"]
    assert "user%5Blogin%5D=tester" in post_data["body"]
    cookies = client.cookies_for_storage()
    assert any(c["name"] == "_otwarchive_session" for c in cookies)
    # Stored cookies should also be sent to AO3's download subdomain.
    req = client.http.build_request("GET", "https://download.archiveofourown.org/file")
    assert "_otwarchive_session=session-value" in req.headers.get("cookie", "")


def test_login_rejected(tmp_path):
    from ao3downloader.ao3 import AO3AuthError

    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, text='<input name="authenticity_token" value="tok" />')
        return httpx.Response(200, text='<div class="error">Invalid username or password</div>')

    client = make_client(tmp_path, handler)
    with pytest.raises(AO3AuthError, match="Invalid username or password"):
        client.login("tester", "wrong")


def test_cookie_import_and_persistence(tmp_path):
    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/":
            assert "_otwarchive_session=abc" in request.headers.get("cookie", "")
            return httpx.Response(
                200, text='<nav id="greeting"><a href="/users/tester">Hi, tester!</a></nav>'
            )
        return httpx.Response(404)

    client = make_client(tmp_path, handler)
    assert client.login_with_cookie("Cookie: _otwarchive_session=abc; other=1") == "tester"
    assert client.username == "tester"
    stored = client.cookies_for_storage()
    assert {c["name"] for c in stored} >= {"_otwarchive_session", "other"}

    client2 = make_client(tmp_path, handler)
    client2.load_cookies(stored)
    req = client2.http.build_request("GET", "https://archiveofourown.org/")
    assert "_otwarchive_session=abc" in req.headers.get("cookie", "")


def test_download_binary_success(tmp_path):
    payload = b"EPUB-BINARY-" * 100

    def handler(request: httpx.Request) -> httpx.Response:
        assert request.headers.get("referer", "").endswith("/works/1001")
        return httpx.Response(
            200,
            headers={"Content-Type": "application/epub+zip"},
            content=payload,
        )

    client = make_client(tmp_path, handler)
    dest = tmp_path / "out" / "work.epub"
    size = client.download_to_path(
        "https://archiveofourown.org/downloads/1001/work.epub",
        dest,
        "epub",
        referer="https://archiveofourown.org/works/1001",
    )
    assert size == len(payload)
    assert dest.read_bytes() == payload
    assert not dest.with_name(dest.name + ".part").exists()


def test_download_html_success_and_fallback(tmp_path):
    html = "<!DOCTYPE html><html><body><h1>Official HTML</h1></body></html>"

    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, headers={"Content-Type": "text/html; charset=utf-8"}, text=html)

    client = make_client(tmp_path, handler)
    dest = tmp_path / "work.html"
    assert client.download_to_path(
        "https://archiveofourown.org/downloads/1/x.html", dest, "html"
    ) == len(html.encode())
    assert dest.read_text() == html

    fallback = tmp_path / "fallback.html"
    size = client.download_html_fallback(1001, fallback)
    assert size == len(html.encode())
    assert fallback.read_text() == html


def test_download_html_for_non_html_format_rejected(tmp_path):
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200, headers={"Content-Type": "text/html"}, text="<html>Not a PDF</html>"
        )

    client = make_client(tmp_path, handler)
    with pytest.raises(DownloadError, match="HTML page instead of a PDF"):
        client.download_to_path(
            "https://archiveofourown.org/downloads/1/x.pdf", tmp_path / "x.pdf", "pdf"
        )
    assert not (tmp_path / "x.pdf").exists()


def test_download_login_page_detected(tmp_path):
    body = "<html><head><title>Log In</title></head><body>This work is only available to registered users of the Archive.</body></html>"

    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, headers={"Content-Type": "text/html"}, text=body)

    client = make_client(tmp_path, handler)
    with pytest.raises(LoginRequiredError):
        client.download_to_path(
            "https://archiveofourown.org/downloads/1/x.html", tmp_path / "x.html", "html"
        )


def test_rate_limit_and_server_errors(tmp_path):
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(429, text="bot overloaded")

    client = make_client(tmp_path, handler, retries=0)
    with pytest.raises(AO3RateLimited):
        client.search({"query": "test"})

    def handler503(request: httpx.Request) -> httpx.Response:
        return httpx.Response(503, text="Page Responding Too Slowly")

    client503 = make_client(tmp_path, handler503, retries=0)
    with pytest.raises(AO3Unavailable, match="HTTP 503"):
        client503.search({"query": "test"})


def test_retries_on_503_then_succeeds(tmp_path, monkeypatch):
    calls = {"n": 0}

    def handler(request: httpx.Request) -> httpx.Response:
        calls["n"] += 1
        if calls["n"] == 1:
            return httpx.Response(503, text="slow")
        return httpx.Response(200, text=fixture("search_results.html"))

    sleeps = []
    monkeypatch.setattr(
        "ao3downloader.ao3.client.time.sleep", lambda seconds: sleeps.append(seconds)
    )
    client = make_client(tmp_path, handler, retries=1)
    result = client.search({"query": "test"})
    assert result["total"] == 42
    assert len(sleeps) == 1 and sleeps[0] == 5.0
