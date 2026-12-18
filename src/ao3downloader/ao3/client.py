from __future__ import annotations

import ipaddress
import json
import logging
import os
import threading
import time
from pathlib import Path
from urllib.parse import urlsplit

from bs4 import BeautifulSoup
from curl_cffi import requests as curl_requests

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

_NETWORK_ERRORS = (curl_requests.errors.RequestsError, curl_requests.errors.CurlError)


class RateLimiter:
    """Global spacing limiter with a fast lane for interactive requests.

    Background downloads wait in the low-priority lane; user-triggered searches
    and work lookups use ``priority="high"`` so they only wait for the next
    available spacing slot instead of queueing behind queued downloads. The
    global minimum interval is still respected for every request.
    """

    def __init__(self, min_interval: float) -> None:
        self.min_interval = max(0.0, float(min_interval))
        self._cond = threading.Condition()
        self._next_allowed = 0.0
        self._high_waiting = 0

    def set_interval(self, min_interval: float) -> None:
        with self._cond:
            self.min_interval = max(0.0, float(min_interval))
            self._cond.notify_all()

    def wait(self, priority: str = "low") -> None:
        high = priority == "high"
        with self._cond:
            if high:
                self._high_waiting += 1
                # Wake low-priority waiters so they yield the next slot.
                self._cond.notify_all()
            try:
                while True:
                    if not high and self._high_waiting > 0 and self.min_interval > 0:
                        self._cond.wait(timeout=0.25)
                        continue
                    now = time.monotonic()
                    wait_for = self._next_allowed - now
                    if wait_for > 0 and self.min_interval > 0:
                        self._cond.wait(timeout=wait_for)
                        continue
                    self._next_allowed = now + self.min_interval
                    self._cond.notify_all()
                    return
            finally:
                if high:
                    self._high_waiting -= 1
                self._cond.notify_all()


class AO3Client:
    """Synchronous AO3 client used by the web server.

    Uses curl_cffi for HTTP/2/TLS compatibility with AO3's web frontend and
    BeautifulSoup for parsing. Requests identify the app in the User-Agent,
    share a conservative global rate limiter with retry/backoff, and never
    attempt to bypass authentication, access controls, or explicit blocks.
    AO3 access is isolated here so users can audit it easily.
    """

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.base_url = settings.ao3_base_url.rstrip("/")
        parsed = urlsplit(self.base_url)
        self.host = (parsed.hostname or "archiveofourown.org").lower()
        self.base_headers = {
            "User-Agent": settings.user_agent,
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "en-US,en;q=0.9",
        }
        # Standard browser HTTP/2 + TLS profile for compatibility with AO3's
        # frontend; requests still carry the identifying User-Agent configured
        # in settings and obey the rate limiter/backoff.
        self.http = curl_requests.Session(impersonate="chrome")
        # Autocomplete is a small interactive endpoint; give it its own session
        # and limiter so it never queues behind slow download requests.
        self.autocomplete_http = curl_requests.Session(impersonate="chrome")
        self.limiter = RateLimiter(settings.min_interval)
        self.autocomplete_limiter = RateLimiter(0.25)
        self.username: str | None = None
        self._autocomplete_cache: dict[tuple[str, str], tuple[float, list[str]]] = {}
        self._search_cache: dict[str, tuple[float, dict]] = {}
        self._cache_lock = threading.Lock()

    def close(self) -> None:
        for http in (self.http, self.autocomplete_http):
            try:
                http.close()
            except Exception:  # pragma: no cover
                pass

    def _headers(self, extra: dict | None = None) -> dict:
        headers = dict(self.base_headers)
        if extra:
            headers.update(extra)
        return headers

    # ------------------------------------------------------------------ HTTP
    def _retry_delay(
        self, attempt: int, status_code: int | None = None, retry_after: str | None = None
    ) -> float:
        if status_code == 429:
            delay = 15.0 * (attempt + 1)
        else:
            delay = 5.0 * (2**attempt)
        if retry_after:
            try:
                delay = max(delay, float(retry_after))
            except ValueError:
                pass
        return min(60.0, delay)

    def _request(
        self,
        method: str,
        url: str,
        *,
        params: dict | list | None = None,
        data: dict | None = None,
        headers: dict | None = None,
        allow_redirects: bool = True,
        priority: str = "low",
    ) -> curl_requests.Response:
        attempts = max(0, self.settings.retries) + 1
        last_error: Exception | None = None
        for attempt in range(attempts):
            self.limiter.wait(priority)
            try:
                response = self.http.request(
                    method,
                    url,
                    params=params,
                    data=data,
                    headers=self._headers(headers),
                    timeout=self.settings.timeout,
                    allow_redirects=allow_redirects,
                )
            except _NETWORK_ERRORS as exc:
                last_error = exc
                if attempt < attempts - 1:
                    time.sleep(self._retry_delay(attempt))
                    continue
                raise AO3Unavailable(
                    "AO3 did not respond in time. The site may be busy or rate-limiting this "
                    "connection; try again shortly."
                ) from exc

            if response.status_code == 429:
                if attempt < attempts - 1:
                    retry_after = response.headers.get("Retry-After")
                    response.close()
                    time.sleep(self._retry_delay(attempt, 429, retry_after))
                    continue
                response.close()
                raise AO3RateLimited(
                    "AO3 is rate-limiting requests (HTTP 429). Wait before retrying; AO3 may "
                    "restrict automated traffic on busy or shared connections."
                )
            if response.status_code in {500, 502, 503, 504}:
                code = response.status_code
                if attempt < attempts - 1:
                    retry_after = response.headers.get("Retry-After")
                    response.close()
                    time.sleep(self._retry_delay(attempt, code, retry_after))
                    continue
                response.close()
                if code == 503:
                    raise AO3Unavailable(
                        "AO3 is responding too slowly or is temporarily unavailable (HTTP 503). "
                        "Try again later."
                    )
                raise AO3Unavailable(f"AO3 returned a server error (HTTP {code}). Try again later.")
            return response
        raise AO3Unavailable("Could not reach AO3.") from last_error

    def _get_html(
        self, url: str, params: dict | None = None, priority: str = "low"
    ) -> curl_requests.Response:
        response = self._request("GET", url, params=params, priority=priority)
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
        self.http.cookies.clear()
        self.username = None
        with self._cache_lock:
            self._search_cache.clear()

    def cookies_for_storage(self) -> list[dict[str, str]]:
        cookies = []
        for cookie in self.http.cookies.jar:
            domain = (cookie.domain or "").lower().lstrip(".")
            if (
                domain
                and self.host not in domain
                and not domain.endswith(self.host)
                and "ao3.org" not in domain
            ):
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

    def _cookie_domain(self) -> str:
        try:
            ipaddress.ip_address(self.host)
            return self.host
        except ValueError:
            pass
        if self.host == "localhost" or "." not in self.host:
            return self.host
        return f".{self.host}"

    def load_cookies(self, cookies: list[dict] | None) -> None:
        if not cookies:
            return
        for cookie in cookies:
            name = cookie.get("name")
            if not name:
                continue
            domain = (cookie.get("domain") or self.host).lstrip(".")
            if self.host in domain or domain.endswith(self.host):
                domain = self._cookie_domain()
            self.http.cookies.set(
                name,
                cookie.get("value") or "",
                domain=domain,
                path=cookie.get("path") or "/",
            )

    def verify_session(self) -> str | None:
        """Ask AO3's homepage whether the current cookies are logged in."""
        response = self._get_html(f"{self.base_url}/", priority="high")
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
        page = self._get_html(login_url, priority="high")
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
            priority="high",
        )
        if response.status_code in {301, 302, 303, 307, 308}:
            if response.headers.get("location", "").endswith("/users/login"):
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
        if not self.cookies_for_storage():
            return None
        return self.verify_session()

    # ---------------------------------------------------------------- search
    def search(self, filters: dict | None, *, priority: str = "high") -> dict:
        f = normalize_filters(filters)
        cache_key = json.dumps(f, sort_keys=True, ensure_ascii=False)
        now = time.time()
        with self._cache_lock:
            cached = self._search_cache.get(cache_key)
            if cached and now - cached[0] < 60:
                return {**cached[1], "cached": True}
        url = build_search_url(f, base_url=self.base_url)
        response = self._get_html(url, priority=priority)
        works, total = parse_search_page(response.text, base_url=self.base_url)
        pages = (total + 19) // 20 if total else 0
        result = {
            "works": works,
            "total": total,
            "page": f["page"],
            "pages": pages,
            "per_page": 20,
            "search_url": url,
            "filters": f,
            "cached": False,
        }
        with self._cache_lock:
            if len(self._search_cache) >= 50:
                oldest = next(iter(self._search_cache))
                self._search_cache.pop(oldest, None)
            self._search_cache[cache_key] = (time.time(), result)
        return result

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
        headers = self._headers(
            {
                "Accept": "application/json, text/javascript, */*; q=0.01",
                "X-Requested-With": "XMLHttpRequest",
                "Referer": f"{self.base_url}/works/search",
            }
        )
        timeout = min(12.0, float(self.settings.timeout))
        last_status: int | None = None
        payload = None
        for attempt in range(2):
            self.autocomplete_limiter.wait()
            try:
                response = self.autocomplete_http.get(
                    f"{self.base_url}/autocomplete/{kind}",
                    params=params,
                    headers=headers,
                    timeout=timeout,
                )
            except _NETWORK_ERRORS as exc:
                if attempt == 0:
                    time.sleep(0.4)
                    continue
                raise AO3Error("AO3 autocomplete did not respond in time.") from exc
            last_status = response.status_code
            if response.status_code == 200:
                try:
                    payload = response.json()
                except ValueError as exc:
                    raise AO3Error("AO3 returned an invalid autocomplete response.") from exc
                break
            if response.status_code in {429, 500, 502, 503, 504} and attempt == 0:
                time.sleep(0.6)
                continue
            break
        if payload is None:
            raise AO3Error(f"AO3 autocomplete failed (HTTP {last_status}).")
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
    def fetch_work(self, work_id: int, *, priority: str = "high") -> dict:
        url = f"{self.base_url}/works/{work_id}?view_adult=true"
        response = self._get_html(url, priority=priority)
        if "/users/login" in str(response.url):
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
        headers = self._headers({"Referer": referer or f"{self.base_url}/"})

        for attempt in range(attempts):
            self.limiter.wait()
            response = None
            try:
                response = self.http.get(
                    url,
                    headers=headers,
                    timeout=self.settings.timeout,
                    stream=True,
                )
                status = response.status_code
                if status in {401, 403}:
                    raise LoginRequiredError(
                        "AO3 requires a logged-in session to download this work."
                    )
                if status == 404:
                    raise DownloadError("AO3 returned 404 for this download link.")
                if status >= 400 and status not in {429, 500, 502, 503, 504}:
                    raise DownloadError(f"AO3 download failed with HTTP {status}.")
                if status in {429, 500, 502, 503, 504}:
                    retry_after = response.headers.get("Retry-After")
                    response.close()
                    response = None
                    if attempt < attempts - 1:
                        time.sleep(self._retry_delay(attempt, status, retry_after))
                        continue
                    if status == 429:
                        raise AO3RateLimited("AO3 rate-limited the download (HTTP 429).")
                    raise AO3Unavailable(f"AO3 download failed with HTTP {status}.")
                if "/users/login" in str(response.url):
                    raise LoginRequiredError("Your AO3 session is not logged in.")

                content_type = (response.headers.get("Content-Type") or "").lower()
                is_html = "text/html" in content_type or "application/xhtml" in content_type
                if is_html:
                    iterator = response.iter_content()
                    first_chunk = b""
                    for chunk in iterator:
                        if chunk:
                            first_chunk = chunk
                            break
                    preview = first_chunk[:6000].decode("utf-8", errors="ignore").lower()
                    if "this work is only available to registered users" in preview or (
                        "users/login" in preview and "<title>" in preview and "log in" in preview
                    ):
                        raise LoginRequiredError(
                            "This work is restricted to logged-in AO3 users. Log in to AO3 first."
                        )
                    if fmt != "html":
                        raise DownloadError(
                            f"AO3 returned an HTML page instead of a {fmt.upper()} file. "
                            "The work may be restricted or unavailable in that format."
                        )
                    chunks = _chain_first(first_chunk, iterator)
                else:
                    chunks = response.iter_content()

                size = 0
                try:
                    with open(part_path, "wb") as handle:
                        for chunk in chunks:
                            if chunk:
                                handle.write(chunk)
                                size += len(chunk)
                except OSError as exc:
                    part_path.unlink(missing_ok=True)
                    raise DownloadError(f"Could not write the downloaded file: {exc}") from exc
                if size == 0:
                    part_path.unlink(missing_ok=True)
                    if attempt < attempts - 1:
                        time.sleep(self._retry_delay(attempt, status))
                        continue
                    raise DownloadError("AO3 returned an empty file.")
                os.replace(part_path, destination)
                return size
            except (LoginRequiredError, DownloadError, AO3RateLimited, AO3Unavailable):
                part_path.unlink(missing_ok=True)
                raise
            except _NETWORK_ERRORS as exc:
                part_path.unlink(missing_ok=True)
                if attempt < attempts - 1:
                    time.sleep(self._retry_delay(attempt))
                    continue
                raise DownloadError(
                    "AO3 did not respond while downloading the file. Try again later."
                ) from exc
            finally:
                if response is not None:
                    response.close()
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
