"""Zipped storage of HTML and EPUB files.

The database keeps the plain path (``Title.html``); on disk the file is
``Title.html.zip`` holding that one file. When both exist the plain one is newer
(a fresh download, or a zip step that was interrupted) and wins.
"""

from __future__ import annotations

import io
import os
import zipfile
from pathlib import Path

ZIPPED_SUFFIXES = {".html", ".epub"}
_IMAGE_SUFFIXES = {".png", ".jpg", ".jpeg", ".gif", ".webp"}
# Mostly images: bzip2 gains nothing on them and takes seconds to read back.
_LARGE_EPUB = 4 * 1024 * 1024


def _zip_path(path: Path) -> Path:
    return path.with_name(path.name + ".zip")


def exists(path: Path) -> bool:
    return path.is_file() or _zip_path(path).is_file()


def read(path: Path) -> bytes:
    """Return the original file content; raises ``FileNotFoundError`` when missing."""
    try:
        return path.read_bytes()
    except FileNotFoundError:
        pass
    with zipfile.ZipFile(_zip_path(path)) as archive:
        info = archive.infolist()[0]
        data = archive.read(info)
    if path.suffix == ".epub" and info.compress_type != zipfile.ZIP_STORED:
        # Hand out a normal EPUB: this one has no compression of its own.
        return _repack_epub(data, zipfile.ZIP_DEFLATED)
    return data


def write(path: Path, data: bytes) -> None:
    """Store ``data`` zipped, replacing any previous copy of the file."""
    original = data
    methods = [zipfile.ZIP_BZIP2]  # beats LZMA on single HTML pages, and is faster
    if path.suffix == ".epub":
        # Dropping the EPUB's own weak compression lets the outer one do better.
        data = _repack_epub(data, zipfile.ZIP_STORED)
        if len(data) > _LARGE_EPUB:
            methods = [zipfile.ZIP_LZMA]
        else:
            methods.append(zipfile.ZIP_LZMA)
    packed = min((_pack(path.name, data, method) for method in methods), key=len)
    if len(packed) > len(original) * 0.99:
        # Nothing to gain (EPUBs full of photos): keep it quick to open.
        data = original
        packed = _pack(path.name, data, zipfile.ZIP_STORED)
    with zipfile.ZipFile(io.BytesIO(packed)) as archive:
        if archive.read(path.name) != data:
            raise OSError(f"Could not verify the zipped copy of {path.name}")
    target = _zip_path(path)
    temp = target.with_name(target.name + ".tmp")
    try:
        with open(temp, "wb") as handle:
            handle.write(packed)
            handle.flush()
            os.fsync(handle.fileno())  # the plain original is deleted right after
        os.replace(temp, target)
    except OSError:
        temp.unlink(missing_ok=True)
        raise
    path.unlink(missing_ok=True)


def compress(path: Path) -> bool:
    """Zip a plain file in place; returns False when there is nothing to do."""
    if path.suffix not in ZIPPED_SUFFIXES or not path.is_file():
        return False
    write(path, path.read_bytes())
    return True


def delete(path: Path) -> None:
    path.unlink(missing_ok=True)
    _zip_path(path).unlink(missing_ok=True)


def _pack(name: str, data: bytes, method: int) -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", method, compresslevel=9) as archive:
        archive.writestr(name, data)
    return buf.getvalue()


def _repack_epub(data: bytes, method: int) -> bytes:
    """Rewrite an EPUB's entries with ``method``, keeping order, names and content."""
    buf = io.BytesIO()
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as old, zipfile.ZipFile(buf, "w") as new:
            for info in old.infolist():
                stored = (
                    info.filename == "mimetype"
                    or Path(info.filename).suffix.lower() in _IMAGE_SUFFIXES
                )
                entry = zipfile.ZipInfo(info.filename, info.date_time)
                entry.external_attr = info.external_attr
                new.writestr(
                    entry,
                    old.read(info),
                    compress_type=zipfile.ZIP_STORED if stored else method,
                    compresslevel=9,
                )
    except (zipfile.BadZipFile, NotImplementedError, RuntimeError):
        return data  # not a readable EPUB: keep its bytes as they are
    return buf.getvalue()
