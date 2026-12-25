"""FanFiction.Net HTTP client with its own session, limiter, and cache."""

from __future__ import annotations

import json
import logging
import os
import re
import threading
import time
from collections import Counter
from pathlib import Path
from urllib.parse import urljoin, urlsplit

from curl_cffi import requests as curl_requests

from ...ao3.client import RateLimiter
from ...ao3.errors import (
    AO3AuthError,
    AO3RateLimited,
    AO3Unavailable,
    DownloadError,
    WorkNotFoundError,
)
from ...config import Settings
from ..base import SourceCapabilities, looks_like_challenge
from .book import build_assembled_html
from .errors import FFNBlockedError, FFNError
from .filters import (
    FFN_BASE_URL,
    FFN_FORMATS,
    build_category_url,
    build_search_url,
    category_id_from_html,
    normalize_filters,
    parse_url,
)
from .parsers import (
    collapse,
    parse_category_catalog,
    parse_chapter_page,
    parse_search_page,
    parse_story_page,
)

logger = logging.getLogger(__name__)

_NETWORK_ERRORS = (curl_requests.errors.RequestsError, curl_requests.errors.CurlError)


class FFNClient:
    """Synchronous FanFiction.Net client.

    Uses its own curl_cffi session and rate limiter. It never attempts to solve
    CAPTCHAs, bypass Cloudflare challenges, or evade access controls: when FFN
    serves a challenge or login/age gate, a clear typed error is raised.
    """

    source = "ffn"
    name = "FanFiction.Net"
    capabilities = SourceCapabilities(
        search=True,
        bulk=True,
        autocomplete=True,
        auth=False,
        formats=tuple(FFN_FORMATS),
        chapter_progress=True,
    )

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.base_url = (getattr(settings, "ffn_base_url", None) or FFN_BASE_URL).rstrip("/")
        parsed = urlsplit(self.base_url)
        self.host = (parsed.hostname or "www.fanfiction.net").lower()
        self.base_headers = {
            "User-Agent": settings.user_agent,
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "en-US,en;q=0.9",
        }
        self.http = curl_requests.Session(impersonate="chrome")
        # Keep the attribute for interface parity, even though FFN has no
        # AO3-style tag autocomplete endpoint.
        self.autocomplete_http = curl_requests.Session(impersonate="chrome")
        self.limiter = RateLimiter(settings.ffn_min_interval)
        self.autocomplete_limiter = RateLimiter(0.25)
        self._cache_lock = threading.Lock()
        self._catalog_lock = threading.Lock()
        self._search_cache: dict[str, tuple[float, dict]] = {}
        self._category_cache: dict[str, tuple[float, str]] = {}
        self._categories_cache: tuple[float, list[dict], dict[str, int]] | None = None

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
        headers: dict | None = None,
        priority: str = "low",
        allow_redirects: bool = True,
    ) -> curl_requests.Response:
        attempts = max(0, self.settings.ffn_retries) + 1
        last_error: Exception | None = None
        for attempt in range(attempts):
            self.limiter.wait(priority)
            try:
                response = self.http.request(
                    method,
                    url,
                    params=params,
                    headers=self._headers(headers),
                    timeout=self.settings.ffn_timeout,
                    allow_redirects=allow_redirects,
                )
            except _NETWORK_ERRORS as exc:
                last_error = exc
                if attempt < attempts - 1:
                    time.sleep(self._retry_delay(attempt))
                    continue
                raise AO3Unavailable(
                    "FanFiction.Net did not respond in time. The site may be busy or "
                    "rate-limiting this connection; try again shortly."
                ) from exc

            if response.status_code == 429:
                if attempt < attempts - 1:
                    retry_after = response.headers.get("Retry-After")
                    response.close()
                    time.sleep(self._retry_delay(attempt, 429, retry_after))
                    continue
                response.close()
                raise AO3RateLimited(
                    "FanFiction.Net is rate-limiting requests (HTTP 429). Wait before retrying."
                )
            if response.status_code in {500, 502, 503, 504}:
                code = response.status_code
                if attempt < attempts - 1:
                    retry_after = response.headers.get("Retry-After")
                    response.close()
                    time.sleep(self._retry_delay(attempt, code, retry_after))
                    continue
                response.close()
                raise AO3Unavailable(
                    f"FanFiction.Net is temporarily unavailable (HTTP {code}). Try again later."
                )
            return response
        raise AO3Unavailable("Could not reach FanFiction.Net.") from last_error

    _looks_like_challenge = staticmethod(looks_like_challenge)

    def _get_html(
        self,
        url: str,
        *,
        priority: str = "low",
        referer: str | None = None,
    ) -> curl_requests.Response:
        headers = {"Referer": referer} if referer else None
        response = self._request("GET", url, headers=headers, priority=priority)
        if response.status_code == 404:
            response.close()
            raise WorkNotFoundError("The requested FanFiction.Net page was not found (HTTP 404).")
        if response.status_code == 403:
            text = response.text[:12000]
            response.close()
            if self._looks_like_challenge(text, 403):
                raise FFNBlockedError(
                    "FanFiction.Net blocked the request or presented an anti-bot challenge. "
                    "The app does not bypass challenges; try again later or reduce request rate."
                )
            raise FFNBlockedError("FanFiction.Net denied access to that page (HTTP 403).")
        if response.status_code >= 400:
            code = response.status_code
            response.close()
            raise FFNError(f"FanFiction.Net returned HTTP {code}.")
        text = response.text
        if self._looks_like_challenge(text, response.status_code):
            response.close()
            raise FFNBlockedError(
                "FanFiction.Net presented an anti-bot/browser challenge. The app does not "
                "bypass challenges; wait and try again later."
            )
        return response

    # ---------------------------------------------------------------- search
    def _resolve_category_id(self, category_path: str, *, priority: str) -> str:
        now = time.time()
        with self._cache_lock:
            cached = self._category_cache.get(category_path)
            if cached and now - cached[0] < 3600:
                return cached[1]
        url = urljoin(self.base_url + "/", category_path.lstrip("/"))
        response = self._get_html(url, priority=priority)
        try:
            html = response.text
        finally:
            response.close()
        category_id = category_id_from_html(html)
        if not category_id:
            raise FFNError(f"Could not resolve FanFiction.Net category ID for {category_path}.")
        with self._cache_lock:
            self._category_cache[category_path] = (time.time(), category_id)
        return category_id

    @staticmethod
    def _fold(value: object) -> str:
        text = re.sub(r"[-_]+", " ", str(value or ""))
        return collapse(text).casefold()

    @staticmethod
    def _fandom_label(item: dict, counts: dict[str, int]) -> str:
        name = str(item.get("name") or "").strip()
        section = str(item.get("section") or "").strip()
        if section and counts.get(name.casefold(), 1) > 1:
            return f"{name} ({section})"
        return name

    @classmethod
    def _find_fandom(
        cls, catalog: list[dict], counts: dict[str, int], value: object
    ) -> dict | None:
        needle = cls._fold(value)
        if not needle:
            return None
        raw = str(value or "").strip()
        for item in catalog:
            if str(item.get("id") or "") == raw:
                return item
            if cls._fold(item.get("name")) == needle:
                return item
        for item in catalog:
            if cls._fold(cls._fandom_label(item, counts)) == needle:
                return item
        match = re.match(r"^(.*?)\s*\(([^()]+)\)\s*$", str(value or "").strip())
        if match:
            base = cls._fold(match.group(1))
            section = cls._fold(match.group(2))
            for item in catalog:
                if (
                    cls._fold(item.get("name")) == base
                    and cls._fold(item.get("section")) == section
                ):
                    return item
        return None

    def _category_catalog(self, *, priority: str = "high") -> tuple[list[dict], dict[str, int]]:
        # One fetch at a time: every autocomplete keystroke would start its own.
        with self._catalog_lock:
            return self._category_catalog_locked(priority)

    def _category_catalog_locked(self, priority: str) -> tuple[list[dict], dict[str, int]]:
        now = time.time()
        with self._cache_lock:
            cached = self._categories_cache
            if cached and now - cached[0] < 6 * 3600:
                return cached[1], cached[2]
        url = urljoin(self.base_url + "/", "search/?popup=1")
        response = self._get_html(url, priority=priority)
        try:
            html = response.text
        finally:
            response.close()
        catalog = parse_category_catalog(html)
        if not catalog:
            raise FFNError("Could not load the FanFiction.Net fandom/category list.")
        counts = Counter(item["name"].casefold() for item in catalog)
        with self._cache_lock:
            self._categories_cache = (time.time(), catalog, dict(counts))
        return catalog, dict(counts)

    def _resolve_fandom_names(self, f: dict, *, priority: str = "high") -> None:
        if f.get("category_id") or not f.get("fandom_names"):
            return
        catalog, counts = self._category_catalog(priority=priority)
        for value in f["fandom_names"]:
            item = self._find_fandom(catalog, counts, value)
            if item is not None:
                f["category_id"] = str(item["id"])
                return
        requested = ", ".join(str(value) for value in f["fandom_names"])
        raise ValueError(f"Unknown FanFiction.Net fandom: {requested}.")

    def search(self, filters: dict | None, *, priority: str = "high") -> dict:
        f = normalize_filters(filters)
        cache_key = json.dumps(f, sort_keys=True, ensure_ascii=False)
        now = time.time()
        with self._cache_lock:
            cached = self._search_cache.get(cache_key)
            if cached and now - cached[0] < 60:
                return {**cached[1], "cached": True}

        category_path = f.get("category_path") or ""
        # Only searches need the numeric ID; plain category pages use the path.
        if category_path and f["query"] and not f.get("category_id"):
            f["category_id"] = self._resolve_category_id(category_path, priority=priority)
        if not category_path:
            self._resolve_fandom_names(f, priority=priority)

        if f["query"] or (f.get("category_id") and not category_path):
            url = build_search_url(f, base_url=self.base_url)
            response = self._get_html(url, priority=priority)
            try:
                html = response.text
            finally:
                response.close()
            works, total = parse_search_page(
                html, base_url=self.base_url, category_path=category_path or None
            )
            per_page = 50
        elif category_path:
            url = build_category_url(f, base_url=self.base_url)
            response = self._get_html(url, priority=priority)
            try:
                html = response.text
            finally:
                response.close()
            works, total = parse_search_page(
                html, base_url=self.base_url, category_path=category_path
            )
            f["category_id"] = f.get("category_id") or category_id_from_html(html) or ""
            per_page = 25
        else:
            raise ValueError(
                "FanFiction.Net searches require keywords, a fandom, or a category URL "
                "(e.g. /book/Harry-Potter/)."
            )
        for work in works:
            work["source"] = "ffn"
        pages = (total + per_page - 1) // per_page if total else 0
        result = {
            "source": "ffn",
            "works": works,
            "total": total,
            "page": f["page"],
            "pages": pages,
            "per_page": per_page,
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
        normalized_kind = str(kind or "").strip().lower()
        if normalized_kind not in {"fandom", "fandom_names", "category", "categories"}:
            return []
        needle = self._fold(term)
        if not needle:
            return []
        catalog, counts = self._category_catalog(priority="high")
        starts: list[str] = []
        contains: list[str] = []
        for item in catalog:
            label = self._fandom_label(item, counts)
            folded_label = self._fold(label)
            folded_name = self._fold(item.get("name"))
            if needle not in folded_label and needle not in folded_name:
                continue
            target = (
                starts
                if (folded_label.startswith(needle) or folded_name.startswith(needle))
                else contains
            )
            target.append(label)
        results: list[str] = []
        seen: set[str] = set()
        for label in [*starts, *contains]:
            key = label.casefold()
            if key in seen:
                continue
            seen.add(key)
            results.append(label)
            if len(results) >= 20:
                break
        return results

    # ----------------------------------------------------------------- works
    def fetch_work(self, work_id: int, *, priority: str = "high") -> dict:
        work_id = int(work_id)
        url = f"{self.base_url}/s/{work_id}/1/"
        response = self._get_html(url, priority=priority)
        try:
            html = response.text
            final_url = str(response.url)
        finally:
            response.close()
        parsed = parse_story_page(html, work_id, base_url=self.base_url, page_url=final_url)
        work = parsed["work"]
        work["source"] = "ffn"
        return {
            "source": "ffn",
            "work": work,
            "formats": ["html"],
            "format_urls": {},
            "ffn_url": work.get("url") or url,
            "page_url": parsed.get("page_url") or final_url,
            "slug": parsed.get("slug"),
            "chapters": parsed.get("chapters") or [],
            "first_chapter": parsed.get("first_chapter"),
            "chapter_count": len(parsed.get("chapters") or []),
        }

    # ------------------------------------------------------------- downloads
    def download_work_file_with_progress(
        self,
        fetch: dict,
        fmt: str,
        destination: Path,
        *,
        priority: str = "low",
        progress=None,
    ) -> int:
        fmt = str(fmt).strip().lower()
        if fmt != "html":
            raise DownloadError(f"{fmt.upper()} is not available for FanFiction.Net works.")
        work = fetch.get("work") or {}
        work_id = int(work.get("id") or fetch.get("work_id"))
        chapters = fetch.get("chapters") or [
            {"index": 1, "title": work.get("title") or f"Work {work_id}"}
        ]
        slug = fetch.get("slug") or (work.get("source_meta") or {}).get("slug")
        first_chapter = fetch.get("first_chapter")
        chapter_payloads: list[dict] = []
        total = len(chapters)
        for position, row in enumerate(chapters, start=1):
            index = int(row.get("index") or position)
            title = row.get("title") or f"Chapter {index}"
            if index == 1 and first_chapter:
                chapter_html = first_chapter.get("html") or ""
                title = first_chapter.get("title") or title
            else:
                if slug:
                    chapter_url = f"{self.base_url}/s/{work_id}/{index}/{slug}"
                else:
                    chapter_url = f"{self.base_url}/s/{work_id}/{index}/"
                response = self._get_html(
                    chapter_url,
                    priority=priority,
                    referer=fetch.get("page_url") or f"{self.base_url}/s/{work_id}/1/",
                )
                try:
                    chapter_html_text = response.text
                finally:
                    response.close()
                parsed = parse_chapter_page(
                    chapter_html_text,
                    work_id,
                    base_url=self.base_url,
                    chapter_index=index,
                    default_title=title,
                )
                chapter_html = parsed.get("html") or ""
                title = parsed.get("title") or title
            chapter_payloads.append({"title": title, "html": chapter_html})
            if progress is not None:
                try:
                    progress(position, total, title)
                except Exception:  # pragma: no cover - progress is best-effort
                    pass
        data = build_assembled_html(work, chapter_payloads).encode("utf-8")
        destination.parent.mkdir(parents=True, exist_ok=True)
        part_path = destination.with_name(destination.name + ".part")
        try:
            part_path.write_bytes(data)
            os.replace(part_path, destination)
        except OSError as exc:
            part_path.unlink(missing_ok=True)
            raise DownloadError(f"Could not write the downloaded FFN story: {exc}") from exc
        return len(data)

    def download_work_file(
        self, fetch: dict, fmt: str, destination: Path, *, priority: str = "low"
    ) -> int:
        return self.download_work_file_with_progress(
            fetch, fmt, destination, priority=priority, progress=None
        )

    def parse_url(self, url: str) -> dict:
        return parse_url(url, base_url=self.base_url)

    def clear_session(self) -> None:
        try:
            self.http.cookies.clear()
        except Exception:
            pass
        with self._cache_lock:
            self._search_cache.clear()
            self._category_cache.clear()

    def cookies_for_storage(self) -> list[dict[str, str]]:
        return []

    def login(self, username: str, password: str) -> str:
        raise AO3AuthError("FanFiction.Net account login is not supported.")

    def login_with_cookie(self, cookie_header: str) -> str:
        raise AO3AuthError("FanFiction.Net session cookies are not supported.")

    def verify_session(self) -> str | None:
        return None
