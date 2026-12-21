"""Wattpad public API client with its own session, limiter, and cache."""

from __future__ import annotations

import json
import logging
import re
import threading
import time
from datetime import datetime
from pathlib import Path
from urllib.parse import urljoin, urlsplit

from bs4 import BeautifulSoup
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
from ..base import SourceCapabilities
from .book import build_assembled_html
from .errors import WattpadBlockedError, WattpadError
from .filters import (
    WATTPAD_BASE_URL,
    WATTPAD_FORMATS,
    WATTPAD_PAGE_SIZE,
    build_search_url,
    category_names,
    normalize_filters,
    parse_url,
)

logger = logging.getLogger(__name__)

_NETWORK_ERRORS = (curl_requests.errors.RequestsError, curl_requests.errors.CurlError)

_SEARCH_FIELDS = (
    "stories(id,title,description,user(name,fullname),cover,url,tags,categories,"
    "language,completed,mature,createDate,modifyDate,readCount,voteCount,commentCount,"
    "length,numParts),total,nextUrl"
)
_STORY_FIELDS = (
    "id,title,description,user(name,fullname),cover,url,tags,categories,language,"
    "completed,mature,createDate,modifyDate,readCount,voteCount,commentCount,length,"
    "numParts,parts(id,title,url,pages)"
)

_LANGUAGE_CODES = {
    "english": "en",
    "spanish": "es",
    "french": "fr",
    "german": "de",
    "italian": "it",
    "portuguese": "pt",
    "russian": "ru",
    "japanese": "ja",
    "korean": "ko",
    "chinese": "zh",
    "indonesian": "id",
    "filipino": "fil",
    "tagalog": "fil",
    "dutch": "nl",
    "arabic": "ar",
    "turkish": "tr",
    "polish": "pl",
    "hindi": "hi",
    "vietnamese": "vi",
    "thai": "th",
    "swedish": "sv",
    "norwegian": "no",
    "danish": "da",
    "finnish": "fi",
    "greek": "el",
    "hebrew": "he",
    "romanian": "ro",
    "ukrainian": "uk",
}


def _plain_text(value: object) -> str:
    raw = str(value or "")
    if not raw:
        return ""
    if "<" in raw or "&" in raw:
        raw = BeautifulSoup(raw, "html.parser").get_text(" ")
    return re.sub(r"\s+", " ", raw).strip()


def _date_only(value: object) -> str | None:
    text = str(value or "").strip()
    if not text:
        return None
    try:
        return datetime.fromisoformat(text.replace("Z", "+00:00")).date().isoformat()
    except ValueError:
        return text[:10] if len(text) >= 10 else text


def _epoch(value: object) -> int | None:
    text = str(value or "").strip()
    if not text:
        return None
    try:
        return int(datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp())
    except ValueError:
        return None


class WattpadClient:
    """Synchronous Wattpad public API client.

    Uses its own curl_cffi session and rate limiter, with retries/backoff and
    challenge detection. Only public story data is accessed; it never logs in
    or attempts to bypass access controls or anti-bot challenges.
    """

    source = "wattpad"
    name = "Wattpad"
    capabilities = SourceCapabilities(
        search=True,
        bulk=True,
        autocomplete=False,
        auth=False,
        formats=tuple(WATTPAD_FORMATS),
        chapter_progress=True,
    )

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.base_url = (getattr(settings, "wattpad_base_url", None) or WATTPAD_BASE_URL).rstrip(
            "/"
        )
        parsed = urlsplit(self.base_url)
        self.host = (parsed.hostname or "www.wattpad.com").lower()
        self.base_headers = {
            "User-Agent": settings.user_agent,
            "Accept": "application/json,text/html;q=0.9,*/*;q=0.8",
            "Accept-Language": "en-US,en;q=0.9",
        }
        self.http = curl_requests.Session(impersonate="chrome")
        self.autocomplete_http = curl_requests.Session(impersonate="chrome")
        self.limiter = RateLimiter(settings.wattpad_min_interval)
        self.autocomplete_limiter = RateLimiter(0.25)
        self._cache_lock = threading.Lock()
        self._search_cache: dict[str, tuple[float, dict]] = {}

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

    @staticmethod
    def _looks_like_challenge(html: str, status: int | None = None) -> bool:
        head = (html or "")[:12000].lower()
        if "just a moment" in head or "checking your browser" in head:
            return True
        if "cf-chl" in head or "cf-error-details" in head:
            return True
        if "attention required! | cloudflare" in head:
            return True
        if status in {403} and ("cloudflare" in head or "captcha" in head):
            return True
        return False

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
        attempts = max(0, self.settings.wattpad_retries) + 1
        last_error: Exception | None = None
        for attempt in range(attempts):
            self.limiter.wait(priority)
            try:
                response = self.http.request(
                    method,
                    url,
                    params=params,
                    headers=self._headers(headers),
                    timeout=self.settings.wattpad_timeout,
                    allow_redirects=allow_redirects,
                )
            except _NETWORK_ERRORS as exc:
                last_error = exc
                if attempt < attempts - 1:
                    time.sleep(self._retry_delay(attempt))
                    continue
                raise AO3Unavailable(
                    "Wattpad did not respond in time. The site may be busy or rate-limiting "
                    "this connection; try again shortly."
                ) from exc

            if response.status_code == 429:
                if attempt < attempts - 1:
                    retry_after = response.headers.get("Retry-After")
                    response.close()
                    time.sleep(self._retry_delay(attempt, 429, retry_after))
                    continue
                response.close()
                raise AO3RateLimited(
                    "Wattpad is rate-limiting requests (HTTP 429). Wait before retrying."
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
                    f"Wattpad is temporarily unavailable (HTTP {code}). Try again later."
                )
            return response
        raise AO3Unavailable("Could not reach Wattpad.") from last_error

    def _api_json(
        self,
        path: str,
        *,
        params: dict | list | None = None,
        priority: str = "high",
    ) -> dict | list:
        url = urljoin(self.base_url + "/", path.lstrip("/"))
        response = self._request("GET", url, params=params, priority=priority)
        try:
            text = response.text
            status = response.status_code
        finally:
            response.close()
        if self._looks_like_challenge(text, status):
            raise WattpadBlockedError(
                "Wattpad presented an anti-bot/browser challenge. The app does not bypass "
                "challenges; try again later or reduce request rate."
            )
        if status == 403:
            raise WattpadBlockedError("Wattpad denied access to that page (HTTP 403).")
        if status == 404:
            raise WorkNotFoundError("The requested Wattpad story was not found (HTTP 404).")
        try:
            data = json.loads(text)
        except ValueError as exc:
            if status >= 400:
                raise WattpadError(f"Wattpad returned HTTP {status}.") from exc
            raise WattpadError("Wattpad returned an invalid response.") from exc
        if status >= 400:
            error_type = data.get("error_type") if isinstance(data, dict) else None
            message = data.get("message") if isinstance(data, dict) else None
            if status == 400 and error_type == "NotFound":
                raise WorkNotFoundError(message or "The requested Wattpad story was not found.")
            raise WattpadError(message or f"Wattpad returned HTTP {status}.")
        if isinstance(data, dict) and data.get("result") == "ERROR":
            raise WattpadError(str(data.get("message") or "Wattpad request failed."))
        return data

    def _fetch_chapter_text(self, part_id: int | str, *, priority: str = "low") -> str:
        url = urljoin(self.base_url + "/", "apiv2/storytext")
        response = self._request(
            "GET",
            url,
            params={"id": str(part_id)},
            headers={"Accept": "text/html,text/plain,*/*;q=0.8"},
            priority=priority,
        )
        try:
            text = response.text
            status = response.status_code
        finally:
            response.close()
        if status == 404:
            raise WorkNotFoundError("A Wattpad chapter could not be found (HTTP 404).")
        if status == 403 or self._looks_like_challenge(text, status):
            raise WattpadBlockedError(
                "Wattpad blocked the chapter request or presented an anti-bot challenge. "
                "The app does not bypass challenges; try again later."
            )
        if status >= 400:
            raise WattpadError(f"Wattpad returned HTTP {status} for a chapter.")
        stripped = text.strip()
        if stripped.startswith("{"):
            try:
                payload = json.loads(stripped)
            except ValueError:
                payload = None
            if isinstance(payload, dict) and payload.get("result") == "ERROR":
                message = str(payload.get("message") or "Could not fetch that Wattpad chapter.")
                raise WattpadError(message)
        return text

    # ----------------------------------------------------------------- works
    def _work_from_story(self, story: dict, *, include_parts: bool = False) -> dict:
        story_id = int(story.get("id") or 0)
        user = story.get("user") if isinstance(story.get("user"), dict) else {}
        author = str(user.get("fullname") or user.get("name") or "").strip()
        category_ids = [str(item) for item in (story.get("categories") or []) if str(item) != "0"]
        categories = category_names(category_ids)
        tags = [str(item).strip() for item in (story.get("tags") or []) if str(item).strip()]
        language = story.get("language") if isinstance(story.get("language"), dict) else {}
        language_name = str(language.get("name") or "").strip() or None
        language_code = _LANGUAGE_CODES.get((language_name or "").lower(), "en")
        parts = [part for part in (story.get("parts") or []) if isinstance(part, dict)]
        total_parts = (
            len(parts) if include_parts and parts else int(story.get("numParts") or len(parts) or 0)
        )
        cover = str(story.get("cover") or story.get("coverUrl") or "").strip()
        description = _plain_text(story.get("description"))
        url = str(story.get("url") or "").strip() or f"{self.base_url}/story/{story_id}"
        modified = _epoch(story.get("modifyDate"))
        source_meta = {
            "categories": categories,
            "category_ids": category_ids,
            "tags": tags,
            "cover": cover,
            "mature": bool(story.get("mature")),
            "completed": bool(story.get("completed")),
            "reads": story.get("readCount"),
            "votes": story.get("voteCount"),
            "comments": story.get("commentCount"),
            "parts_count": total_parts,
        }
        work = {
            "source": "wattpad",
            "id": story_id,
            "title": str(story.get("title") or f"Work {story_id}"),
            "authors": [author] if author else [],
            "fandoms": categories,
            "rating": "Mature" if story.get("mature") else None,
            "archive_warnings": [],
            "categories": [],
            "characters": [],
            "relationships": [],
            "additional_tags": tags,
            "language": language_name,
            "language_code": language_code,
            "word_count": int(story["length"])
            if isinstance(story.get("length"), (int, float))
            else None,
            "chapters_current": total_parts,
            "chapters_total": total_parts,
            "complete": bool(story.get("completed"))
            if story.get("completed") is not None
            else None,
            "summary": description or None,
            "kudos": story.get("voteCount"),
            "hits": story.get("readCount"),
            "bookmarks": None,
            "comments": story.get("commentCount"),
            "published_at": _date_only(story.get("createDate")),
            "updated_at": _date_only(story.get("modifyDate")),
            "source_updated_at": modified,
            "ao3_updated_at": None,
            "restricted": bool(story.get("restricted")),
            "url": url,
            "source_meta": source_meta,
        }
        if include_parts:
            work["cover"] = cover
            work["parts"] = [
                {
                    "id": part.get("id"),
                    "title": str(part.get("title") or "").strip(),
                    "url": part.get("url"),
                    "pages": part.get("pages"),
                }
                for part in parts
            ]
        return work

    def search(self, filters: dict | None, *, priority: str = "high") -> dict:
        f = normalize_filters(filters)
        if not f["query"] and not f["category_id"]:
            raise ValueError(
                "Wattpad searches require keywords or a category (for example Romance)."
            )
        cache_key = json.dumps(f, sort_keys=True, ensure_ascii=False)
        now = time.time()
        with self._cache_lock:
            cached = self._search_cache.get(cache_key)
            if cached and now - cached[0] < 60:
                return {**cached[1], "cached": True}
        url = build_search_url(f, base_url=self.base_url)
        response = self._request("GET", url, priority=priority)
        try:
            text = response.text
            status = response.status_code
        finally:
            response.close()
        if self._looks_like_challenge(text, status):
            raise WattpadBlockedError(
                "Wattpad presented an anti-bot/browser challenge. The app does not bypass "
                "challenges; try again later or reduce request rate."
            )
        if status == 403:
            raise WattpadBlockedError("Wattpad denied access to search (HTTP 403).")
        if status == 429:
            raise AO3RateLimited("Wattpad is rate-limiting requests (HTTP 429).")
        if status >= 400:
            raise WattpadError(f"Wattpad search returned HTTP {status}.")
        try:
            data = json.loads(text)
        except ValueError as exc:
            raise WattpadError("Wattpad returned an invalid search response.") from exc
        stories = data.get("stories") if isinstance(data, dict) else []
        if not isinstance(stories, list):
            stories = []
        works = [self._work_from_story(story) for story in stories if isinstance(story, dict)]
        try:
            total = int(data.get("total") or 0) if isinstance(data, dict) else 0
        except (TypeError, ValueError):
            total = 0
        if total <= 0 and works:
            total = len(works)
        pages = (total + WATTPAD_PAGE_SIZE - 1) // WATTPAD_PAGE_SIZE if total else 0
        result = {
            "source": "wattpad",
            "works": works,
            "total": total,
            "page": f["page"],
            "pages": pages,
            "per_page": WATTPAD_PAGE_SIZE,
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
        return []

    def fetch_work(self, work_id: int, *, priority: str = "high") -> dict:
        data = self._api_json(
            f"api/v3/stories/{int(work_id)}",
            params={"fields": _STORY_FIELDS},
            priority=priority,
        )
        if not isinstance(data, dict):
            raise WattpadError("Wattpad returned an invalid story response.")
        work = self._work_from_story(data, include_parts=True)
        parts = work.get("parts") or []
        return {
            "source": "wattpad",
            "work": work,
            "formats": list(WATTPAD_FORMATS),
            "format_urls": {},
            "wattpad_url": work.get("url"),
            "page_url": work.get("url"),
            "parts": parts,
            "chapters": [
                {"index": index, "title": part.get("title") or f"Chapter {index}"}
                for index, part in enumerate(parts, start=1)
            ],
            "chapter_count": len(parts),
            "cover": work.get("cover"),
        }

    def download_work_file_with_progress(
        self,
        fetch: dict,
        fmt: str,
        destination: Path,
        *,
        priority: str = "low",
        progress=None,
    ) -> int:
        if str(fmt).lower() != "html":
            raise ValueError("Only HTML is available for Wattpad stories.")
        work = dict(fetch.get("work") or {})
        parts = list(fetch.get("parts") or [])
        if not parts:
            detailed = self.fetch_work(int(work.get("id") or 0), priority=priority)
            work = detailed["work"]
            parts = detailed.get("parts") or []
        work_id = int(work.get("id") or 0)
        work.setdefault("source", "wattpad")
        total = len(parts)
        chapters: list[dict] = []
        for index, part in enumerate(parts, start=1):
            title = str(part.get("title") or f"Chapter {index}").strip()
            html = self._fetch_chapter_text(part.get("id") or "", priority=priority)
            chapters.append({"title": title, "html": html})
            if progress is not None:
                progress(index, total, title)
        if not chapters:
            raise DownloadError(f"Wattpad story {work_id} has no readable chapters.")
        payload = build_assembled_html(work, chapters)
        data = payload.encode("utf-8")
        try:
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(data)
        except OSError as exc:
            raise DownloadError(f"Could not write the downloaded Wattpad story: {exc}") from exc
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

    def cookies_for_storage(self) -> list[dict[str, str]]:
        return []

    def login(self, username: str, password: str) -> str:
        raise AO3AuthError("Wattpad account login is not supported.")

    def login_with_cookie(self, cookie_header: str) -> str:
        raise AO3AuthError("Wattpad session cookies are not supported.")

    def verify_session(self) -> str | None:
        return None
