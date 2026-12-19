from __future__ import annotations

from pathlib import Path

from ..ao3 import AO3Client, DownloadError, parse_search_url
from ..ao3.filters import FORMATS
from .base import SourceCapabilities


class AO3SourceClient(AO3Client):
    """AO3 client exposed through the multi-source adapter interface."""

    source = "ao3"
    name = "Archive of Our Own"
    capabilities = SourceCapabilities(
        search=True,
        bulk=True,
        autocomplete=True,
        auth=True,
        formats=tuple(FORMATS),
        chapter_progress=False,
    )

    def parse_url(self, url: str) -> dict:
        # Keep the legacy AO3 response shape for backwards compatibility.
        return parse_search_url(url)

    def download_work_file(
        self, fetch: dict, fmt: str, destination: Path, *, priority: str = "low"
    ) -> int:
        work_id = int(fetch["work"]["id"])
        urls = fetch.get("format_urls") or {}
        if fmt in urls:
            return self.download_to_path(
                urls[fmt],
                destination,
                fmt,
                referer=f"{self.base_url}/works/{work_id}",
            )
        if fmt == "html":
            return self.download_html_fallback(work_id, destination)
        raise DownloadError(f"{fmt.upper()} is not available for this work.")

    def download_work_file_with_progress(
        self,
        fetch: dict,
        fmt: str,
        destination: Path,
        *,
        priority: str = "low",
        progress=None,
    ) -> int:
        if progress:
            progress(0, None, "Downloading file…")
        size = self.download_work_file(fetch, fmt, destination, priority=priority)
        if progress:
            progress(1, 1, "Downloaded")
        return size
