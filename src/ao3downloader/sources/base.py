from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Protocol, runtime_checkable

from ..ao3.client import RateLimiter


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
