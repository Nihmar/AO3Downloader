"""Bounded server-side proxy/cache for images referenced by reader HTML."""

from __future__ import annotations

import hashlib
import os
import threading
from pathlib import Path
from urllib.parse import urlsplit

from bs4 import BeautifulSoup

from ..ao3.book import Ao3Book

MIME_BY_EXT = {
    "png": "image/png",
    "jpg": "image/jpeg",
    "gif": "image/gif",
    "webp": "image/webp",
}


def collect_image_sources(book: Ao3Book) -> set[str]:
    """Return the image URLs referenced by a parsed reader book."""
    sources: set[str] = set()
    for fragment in [book.intro_html, *(chapter.html for chapter in book.chapters)]:
        if not fragment:
            continue
        soup = BeautifulSoup(fragment, "html.parser")
        for image in soup.find_all("img"):
            src = (image.get("src") or "").strip()
            if src:
                sources.add(src)
    return sources


def _cache_file(cache_dir: Path, src: str, ext: str) -> Path:
    digest = hashlib.sha256(src.encode("utf-8")).hexdigest()
    return cache_dir / f"{digest}.{ext}"


def load_cached_image(cache_dir: Path, src: str) -> tuple[Path, str] | None:
    for ext, mime in MIME_BY_EXT.items():
        path = _cache_file(cache_dir, src, ext)
        if path.is_file() and path.stat().st_size > 0:
            return path, mime
    return None


def fetch_reader_image(cache_dir: Path, src: str, fetcher) -> tuple[Path, str] | None:
    """Fetch and cache an allowed remote http(s) image, bounded by fetcher limits."""
    parts = urlsplit(src)
    if parts.scheme.lower() not in {"http", "https"}:
        return None
    cached = load_cached_image(cache_dir, src)
    if cached is not None:
        return cached
    fetched = fetcher.fetch(src)
    if not fetched:
        return None
    data, ext = fetched
    ext = ext.lower()
    if ext == "jpeg":
        ext = "jpg"
    if ext not in MIME_BY_EXT or not data:
        return None
    cache_dir.mkdir(parents=True, exist_ok=True)
    dest = _cache_file(cache_dir, src, ext)
    temp = dest.with_name(f".{dest.name}.{os.getpid()}-{threading.get_ident()}.tmp")
    try:
        temp.write_bytes(data)
        os.replace(temp, dest)
    finally:
        if temp.exists():
            temp.unlink(missing_ok=True)
    return dest, MIME_BY_EXT[ext]
