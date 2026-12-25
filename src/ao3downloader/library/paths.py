from __future__ import annotations

import re
import unicodedata
from pathlib import Path

ILLEGAL_CHARS = re.compile(r'[\x00-\x1f\x7f<>:"/\\|?*]')
# Reserved device names on Windows, with or without an extension.
WINDOWS_RESERVED = re.compile(r"^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?=\.|$)", re.I)
MAX_COMPONENT = 80
# Filesystems limit a name to 255 bytes; leave room for " (id)" and extensions.
MAX_COMPONENT_BYTES = 200


def sanitize_component(value: str | None, fallback: str, max_length: int = MAX_COMPONENT) -> str:
    text = unicodedata.normalize("NFKC", value or "")
    text = ILLEGAL_CHARS.sub(" ", text)
    text = re.sub(r"\s+", " ", text).strip()
    text = text.strip(". ")
    if not text or text in {".", ".."}:
        text = fallback
    if WINDOWS_RESERVED.match(text):
        text = f"_{text}"
    if len(text) > max_length:
        text = text[:max_length].rstrip(". ")
    encoded = text.encode("utf-8", "ignore")
    if len(encoded) > MAX_COMPONENT_BYTES:
        text = encoded[:MAX_COMPONENT_BYTES].decode("utf-8", "ignore").rstrip(". ")
    return text or fallback


SOURCE_ROOTS = {
    "ffn": "FanFiction.net",
    "wattpad": "Wattpad",
}


def folder_for_work(work: dict, source: str | None = None) -> str:
    """Build the relative folder, keeping AO3's existing layout."""
    source_id = (source or work.get("source") or "ao3").strip().lower()
    fandoms = work.get("fandoms") or []
    authors = work.get("authors") or []
    fandom = sanitize_component(fandoms[0] if fandoms else None, "Unknown Fandom")
    author_raw = ", ".join(authors) if authors else "Anonymous"
    author = sanitize_component(author_raw, "Anonymous")
    title = sanitize_component(work.get("title"), f"Work {work.get('id', 'unknown')}")
    relative = f"{fandom}/{author}/{title} ({work['id']})"
    root = SOURCE_ROOTS.get(source_id)
    return f"{root}/{relative}" if root else relative


def filename_for_format(title: str | None, work_id: int, fmt: str) -> str:
    base = sanitize_component(title, f"work-{work_id}", max_length=100)
    return f"{base}.{fmt}"


def safe_join(base_dir: Path, relative: str) -> Path:
    base_resolved = base_dir.resolve()
    candidate = (base_resolved / relative).resolve()
    if not candidate.is_relative_to(base_resolved):
        raise ValueError("Path escapes the downloads directory")
    return candidate


def relative_to_base(base_dir: Path, path: Path) -> str:
    return path.resolve().relative_to(base_dir.resolve()).as_posix()
