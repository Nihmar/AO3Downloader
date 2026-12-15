from __future__ import annotations

import logging
import os
import threading
import time
from pathlib import Path

import requests
from bs4 import BeautifulSoup

from ..config import Settings
from .errors import (
    AO3AuthError,
    AO3Error,
    AO3RateLimited,
    AO3Unavailable,
    DownloadError,
    LoginRequiredError,
    WorkNotFoundError,
)
from .filters import build_search_url, normalize_filters
from .parsers import parse_search_page, parse_username, parse_work_page, text_of

logger = logging.getLogger(__name__)


class RateLimiter:
    def __init__(self, min_interval: float) -> None:
        self.min_interval = max(0.0, min_interval)
        self._lock = threading.Lock()
        self._last = 0.0

    def wait(self) -> None:
        if self.min_interval <= 0:
            return
        with self._lock:
            now = time.monotonic()
            delay = self._last + self.min_interval - now
            if delay > 0:
                time.sleep(delay)
            self._last = time.monotonic()


class AO3Client:
    """Synchronous AO3 client used by the web server.

    Uses requests directly (with AO3's official download links and the search
    URL parameters) so that we can support the full work-search filter set,
    cookie login, and streaming downloads. ``ao3-api`` remains available in the
    environment for its utility helpers, but its Search/Work wrappers do not
    cover all AO3 filters or the current download menu markup.
    """

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.base_url = settings.ao3_base_url.rstrip("/")
        self.host = "archiveofourown.org"
        self.session = requests.Session()
        self.session.headers.update(
            {
                "User-Agent": settings.user_agent,
                "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                "Accept-Language": "en-US,en;q=0.5",
            }
        )
        self.limiter = RateLimiter(settings.min_interval)
        self.username: str | None = None
        self._autocomplete_cache: dict[tuple[str, str], tuple[float, list[str]]] = {}
        self._cache_lock = threading.Lock()

    # ------------------------------------------------------------------ HTTP
    def _sleep_before_retry(self, attempt: int, retry_after: str | None = None) -> None:
        delay = min(20.0, 2.0 * (2**attempt))
        if retry_after:
            try:
                delay = min(30.0, max(delay, float(retry_after)))
            except ValueError:
                pass
        time.sleep(delay)

    def _request(
        self,
        method: str,
        url: str,
        *,
        params: dict | list | None = None,
        data: dict | None = None,
        headers: dict | None = None,
        allow_redirects: bool = True,
        stream: bool = False,
    ) -> requests.Response:
        attempts = max(0, self.settings.retries) + 1
        last_error: Exception | None = None
        for attempt in range(attempts):
            self.limiter.wait()
            try:
                response = self.session.request(
                    method,
                    url,
                    params=params,
                    data=data,
                    headers=headers,
                    timeout=self.settings.timeout,
                    allow_redirects=allow_redirects,
                    stream=stream,
                )
            except (requests.Timeout, requests.ConnectionError) as exc:
                last_error = exc
                if attempt < attempts - 1:
                    self._sleep_before_retry(attempt)
                    continue
                raise AO3Unavailable(
                    "AO3 did not respond in time. The site may be busy or rate-limiting this "
                    "connection; try again shortly."
                ) from exc

            if response.status_code == 429:
                if attempt < attempts - 1:
                    retry_after = response.headers.get("Retry-After")
                    response.close()
                    self._sleep_before_retry(attempt, retry_after)
                    continue
                response.close()
                raise AO3RateLimited(
                    "AO3 is rate-limiting requests (HTTP 429). Wait a bit before retrying."
                )
            if response.status_code in {500, 502, 503, 504}:
                if attempt < attempts - 1:
                    response.close()
                    self._sleep_before_retry(attempt, response.headers.get("Retry-After"))
                    continue
                code = response.status_code
                response.close()
                if code == 503:
                    raise AO3Unavailable(
                        "AO3 is responding too slowly or is temporarily unavailable (HTTP 503). "
                        "Try again later."
                    )
                raise AO3Unavailable(f"AO3 returned a server error (HTTP {code}). Try again later.")
            return response
        raise AO3Unavailable("Could not reach AO3.") from last_error

    def _get_html(self, url: str, params: dict | None = None) -> requests.Response:
        response = self._request("GET", url, params=params)
        if response.status_code == 404:
            raise WorkNotFoundError("The requested AO3 page was not found (HTTP 404).")
        if response.status_code == 403:
            raise AO3Error("AO3 denied access to that page (HTTP 403).")
        if response.status_code >= 400:
            raise AO3Error(f"AO3 returned HTTP {response.status_code}.")
        if "Page Responding Too Slowly" in response.text[:5000]:
            raise AO3Unavailable(
                "AO3 is responding too slowly right now. Try again in a little while."
            )
        return response

    # -------------------------------------------------------------- sessions
    def clear_session(self) -> None:
        self.session.cookies.clear()
        self.username = None

    def cookies_for_storage(self) -> list[dict[str, str]]:
        cookies = []
        for cookie in self.session.cookies:
            domain = (cookie.domain or "").lower().lstrip(".")
            if domain and self.host not in domain and "ao3.org" not in domain:
                continue
            cookies.append(
                {
                    "name": cookie.name,
                    "value": cookie.value or "",
                    "domain": cookie.domain or self.host,
                    "path": cookie.path or "/",
                }
            )
        return cookies

    def load_cookies(self, cookies: list[dict] | None) -> None:
        if not cookies:
            return
        for cookie in cookies:
            name = cookie.get("name")
            if not name:
                continue
            domain = (cookie.get("domain") or self.host).lstrip(".")
            self.session.cookies.set(
                name,
                cookie.get("value") or "",
                domain=domain,
                path=cookie.get("path") or "/",
            )

    def verify_session(self) -> str | None:
        """Ask AO3's homepage whether the current cookies are logged in."""
        response = self._get_html(f"{self.base_url}/")
        username = parse_username(response.text)
        self.username = username
        return username

    def login(self, username: str, password: str) -> str:
        """Log in to AO3 with a username/email and password."""
        username = username.strip()
        if not username or not password:
            raise AO3AuthError("Username and password are required.")
        self.clear_session()
        login_url = f"{self.base_url}/users/login"
        page = self._get_html(login_url)
        soup = BeautifulSoup(page.text, "lxml")
        token_input = soup.select_one("input[name='authenticity_token']")
        if token_input is None or not token_input.get("value"):
            raise AO3AuthError("Could not read AO3's login form (authenticity token missing).")
        token = token_input["value"]
        response = self._request(
            "POST",
            login_url,
            data={
                "user[login]": username,
                "user[password]": password,
                "authenticity_token": token,
                "commit": "Log In",
            },
            headers={"Referer": login_url},
            allow_redirects=False,
        )
        if response.status_code in {301, 302, 303, 307, 308}:
            if response.headers.get("Location", "").endswith("/users/login"):
                raise AO3AuthError("AO3 rejected the username or password.")
            self.username = username
            return username
        if response.status_code == 200:
            soup = BeautifulSoup(response.text, "lxml")
            error = soup.select_one("#errorExplanation, .flash.error, .alert.error, .error")
            message = text_of(error) if error else "AO3 rejected the username or password."
            raise AO3AuthError(message)
        raise AO3AuthError(f"Unexpected response from AO3 login (HTTP {response.status_code}).")

    def login_with_cookie(self, cookie_header: str) -> str:
        """Import a browser Cookie header (name=value; ...) and verify it."""
        raw = cookie_header.strip()
        if raw.lower().startswith("cookie:"):
            raw = raw.split(":", 1)[1].strip()
        if not raw:
            raise AO3AuthError("Paste the Cookie header value from a logged-in AO3 session.")
        parsed: list[dict[str, str]] = []
        for part in raw.split(";"):
            part = part.strip()
            if "=" not in part:
                continue
            name, value = part.split("=", 1)
            name = name.strip()
            if name:
                parsed.append({"name": name, "value": value.strip()})
        if not parsed:
            raise AO3AuthError("Could not parse that cookie value.")
        self.clear_session()
        self.load_cookies(parsed)
        username = self.verify_session()
        if not username:
            self.clear_session()
            raise AO3AuthError(
                "That cookie is not logged in or has expired. Copy the Cookie header while "
                "logged in to AO3."
            )
        self.username = username
        return username

    def fetch_username(self) -> str | None:
        if not self.session.cookies:
            return None
        return self.verify_session()

    # ---------------------------------------------------------------- search
    def search(self, filters: dict | None) -> dict:
        f = normalize_filters(filters)
        url = build_search_url(f, base_url=self.base_url)
        response = self._get_html(url)
        works, total = parse_search_page(response.text, base_url=self.base_url)
        pages = (total + 19) // 20 if total else 0
        return {
            "works": works,
            "total": total,
            "page": f["page"],
            "pages": pages,
            "per_page": 20,
            "search_url": url,
            "filters": f,
        }

    def autocomplete(self, kind: str, term: str) -> list[str]:
        kind = kind.strip().lower()
        allowed = {"fandom", "character", "relationship", "freeform", "tag"}
        if kind not in allowed:
            raise AO3Error(f"Unknown autocomplete type: {kind}")
        term = term.strip()
        if not term:
            return []
        cache_key = (kind, term.lower())
        now = time.time()
        with self._cache_lock:
            cached = self._autocomplete_cache.get(cache_key)
            if cached and now - cached[0] < 3600:
                return cached[1]
        params = {"term": term}
        if kind == "tag":
            params["type"] = "all"
        response = self._request(
            "GET",
            f"{self.base_url}/autocomplete/{kind}",
            params=params,
            headers={"Accept": "application/json"},
        )
        if response.status_code != 200:
            raise AO3Error(f"AO3 autocomplete failed (HTTP {response.status_code}).")
        try:
            payload = response.json()
        except ValueError as exc:
            raise AO3Error("AO3 returned an invalid autocomplete response.") from exc
        results: list[str] = []
        if isinstance(payload, list):
            for item in payload:
                if isinstance(item, dict):
                    name = item.get("name") or item.get("id")
                else:
                    name = item
                if isinstance(name, str) and name and name not in results:
                    results.append(name)
        with self._cache_lock:
            if len(self._autocomplete_cache) > 500:
                self._autocomplete_cache.clear()
            self._autocomplete_cache[cache_key] = (now, results)
        return results

    # ----------------------------------------------------------------- works
    def fetch_work(self, work_id: int) -> dict:
        url = f"{self.base_url}/works/{work_id}?view_adult=true"
        response = self._get_html(url)
        if "/users/login" in response.url:
            raise LoginRequiredError("This work is restricted to logged-in AO3 users.")
        work, formats = parse_work_page(response.text, work_id, base_url=self.base_url)
        return {
            "work": work,
            "formats": list(formats.keys()),
            "format_urls": formats,
            "ao3_url": f"{self.base_url}/works/{work_id}",
            "page_url": url,
        }

    # ------------------------------------------------------------- downloads
    def download_to_path(
        self,
        url: str,
        destination: Path,
        fmt: str,
        referer: str | None = None,
    ) -> int:
        """Stream a file from AO3 to ``destination``. Returns bytes written."""
        destination.parent.mkdir(parents=True, exist_ok=True)
        part_path = destination.with_name(destination.name + ".part")
        attempts = max(0, self.settings.retries) + 1
        headers = {"Referer": referer or f"{self.base_url}/"}
        for attempt in range(attempts):
            self.limiter.wait()
            try:
                response = self.session.get(
                    url,
                    stream=True,
                    timeout=self.settings.timeout,
                    headers=headers,
                )
            except (requests.Timeout, requests.ConnectionError) as exc:
                if attempt < attempts - 1:
                    self._sleep_before_retry(attempt)
                    continue
                raise DownloadError(
                    "AO3 did not respond while downloading the file. Try again later."
                ) from exc

            if response.status_code == 429 or response.status_code in {500, 502, 503, 504}:
                code = response.status_code
                retry_after = response.headers.get("Retry-After")
                response.close()
                if attempt < attempts - 1:
                    self._sleep_before_retry(attempt, retry_after)
                    continue
                if code == 429:
                    raise AO3RateLimited("AO3 rate-limited the download (HTTP 429).")
                raise AO3Unavailable(f"AO3 download failed with HTTP {code}.")
            if response.status_code in {401, 403}:
                response.close()
                raise LoginRequiredError("AO3 requires a logged-in session to download this work.")
            if response.status_code == 404:
                response.close()
                raise DownloadError("AO3 returned 404 for this download link.")
            if response.status_code >= 400:
                code = response.status_code
                response.close()
                raise DownloadError(f"AO3 download failed with HTTP {code}.")

            if "/users/login" in response.url:
                response.close()
                raise LoginRequiredError("Your AO3 session is not logged in.")

            content_type = (response.headers.get("Content-Type") or "").lower()
            is_html = "text/html" in content_type or "application/xhtml" in content_type
            if is_html:
                # Peek at the beginning to detect login/error pages returned with 200.
                iterator = response.iter_content(chunk_size=65536)
                first_chunk = b""
                try:
                    for chunk in iterator:
                        if chunk:
                            first_chunk = chunk
                            break
                except (requests.Timeout, requests.ConnectionError) as exc:
                    response.close()
                    if attempt < attempts - 1:
                        self._sleep_before_retry(attempt)
                        continue
                    raise DownloadError("The download was interrupted.") from exc
                preview = first_chunk[:6000].decode("utf-8", errors="ignore").lower()
                if "this work is only available to registered users" in preview or (
                    "users/login" in preview and "<title>" in preview and "log in" in preview
                ):
                    response.close()
                    raise LoginRequiredError(
                        "This work is restricted to logged-in AO3 users. Log in to AO3 first."
                    )
                if fmt != "html":
                    response.close()
                    raise DownloadError(
                        f"AO3 returned an HTML page instead of a {fmt.upper()} file. "
                        "The work may be restricted or unavailable in that format."
                    )
                chunks = _chain_first(first_chunk, iterator)
            else:
                chunks = response.iter_content(chunk_size=65536)

            size = 0
            try:
                with open(part_path, "wb") as handle:
                    for chunk in chunks:
                        if chunk:
                            handle.write(chunk)
                            size += len(chunk)
            except (requests.Timeout, requests.ConnectionError, requests.RequestException) as exc:
                response.close()
                try:
                    part_path.unlink(missing_ok=True)
                except OSError:
                    pass
                if attempt < attempts - 1:
                    self._sleep_before_retry(attempt)
                    continue
                raise DownloadError("The download was interrupted.") from exc
            response.close()
            if size == 0:
                part_path.unlink(missing_ok=True)
                if attempt < attempts - 1:
                    self._sleep_before_retry(attempt)
                    continue
                raise DownloadError("AO3 returned an empty file.")
            os.replace(part_path, destination)
            return size
        raise DownloadError("Could not download the file from AO3.")

    def download_html_fallback(self, work_id: int, destination: Path) -> int:
        url = f"{self.base_url}/works/{work_id}?view_adult=true&view_full_work=true"
        return self.download_to_path(
            url, destination, "html", referer=f"{self.base_url}/works/{work_id}"
        )


def _chain_first(first: bytes, iterator):
    if first:
        yield first
    yield from iterator
