from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path
from typing import Protocol, runtime_checkable

from ..ao3.client import RateLimiter

_CHALLENGE_TITLE = re.compile(
    r"<title[^>]*>\s*(?:just a moment|attention required! \| cloudflare)", re.I
)


def looks_like_challenge(html: str, status: int | None = None) -> bool:
    """Detect an anti-bot page without tripping over the same words in a story."""
    head = (html or "")[:12000]
    if _CHALLENGE_TITLE.search(head):
        return True
    head = head.lower()
    if "cf-chl" in head or "cf-error-details" in head:
        return True
    if "checking your browser before accessing" in head:
        return True
    return status == 403 and ("cloudflare" in head or "captcha" in head)


@dataclass(frozen=True)
class SourceCapabilities:
    search: bool = True
    bulk: bool = True
    autocomplete: bool = True
    auth: bool = True
    formats: tuple[str, ...] = ("html",)
    chapter_progress: bool = False


@runtime_checkable
class SourceClient(Protocol):
    source: str
    name: str
    capabilities: SourceCapabilities
    limiter: RateLimiter
    autocomplete_limiter: RateLimiter
    base_url: str
    base_headers: dict

    def search(self, filters: dict | None, *, priority: str = "high") -> dict: ...
    def fetch_work(self, work_id: int, *, priority: str = "high") -> dict: ...
    def download_work_file(
        self, fetch: dict, fmt: str, destination: Path, *, priority: str = "low"
    ) -> int: ...
    def download_work_file_with_progress(
        self,
        fetch: dict,
        fmt: str,
        destination: Path,
        *,
        priority: str = "low",
        progress=None,
    ) -> int: ...

    def parse_url(self, url: str) -> dict: ...
    def autocomplete(self, kind: str, term: str) -> list[str]: ...
    def close(self) -> None: ...
