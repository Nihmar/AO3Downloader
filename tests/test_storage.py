from __future__ import annotations

import io
import os
import time
import zipfile
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from ao3downloader import db
from ao3downloader.app import create_app
from ao3downloader.config import Settings
from ao3downloader.library import storage, store

HTML = "<html><body>" + "<p>Però, così è.</p>" * 500 + "</body></html>"
IMAGE = bytes(range(256)) * 8


def epub_bytes() -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as archive:
        archive.writestr("mimetype", "application/epub+zip")
        archive.writestr("OEBPS/a.xhtml", HTML, compress_type=zipfile.ZIP_DEFLATED)
        archive.writestr("OEBPS/a.png", IMAGE)
    return buf.getvalue()


def entries(data: bytes) -> dict[str, bytes]:
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        return {name: archive.read(name) for name in archive.namelist()}


def test_html_round_trip_and_plain_file_wins(tmp_path: Path):
    path = tmp_path / "Title.html"
    path.write_bytes(HTML.encode())
    assert storage.compress(path) is True
    assert [p.name for p in tmp_path.iterdir()] == ["Title.html.zip"]
    assert (tmp_path / "Title.html.zip").stat().st_size < len(HTML) / 5
    assert storage.read(path) == HTML.encode()
    assert storage.compress(path) is False

    path.write_bytes(b"newer")  # a fresh download next to the old zip
    assert storage.read(path) == b"newer"
    storage.compress(path)
    assert storage.read(path) == b"newer"

    storage.delete(path)
    assert not storage.exists(path)
    with pytest.raises(FileNotFoundError):
        storage.read(path)


def test_epub_is_served_as_a_normal_epub(tmp_path: Path):
    path = tmp_path / "Title.epub"
    original = epub_bytes()
    storage.write(path, original)
    served = storage.read(path)
    assert entries(served) == entries(original)
    with zipfile.ZipFile(io.BytesIO(served)) as archive:
        infos = archive.infolist()
    assert infos[0].filename == "mimetype"
    # EPUB readers only support stored and deflated entries.
    assert [i.compress_type for i in infos] == [
        zipfile.ZIP_STORED,
        zipfile.ZIP_DEFLATED,
        zipfile.ZIP_STORED,
    ]

    # Nothing to gain: kept as it is, without paying for decompression.
    photos = io.BytesIO()
    with zipfile.ZipFile(photos, "w") as archive:
        archive.writestr("a.jpg", os.urandom(50_000))
    storage.write(path, photos.getvalue())
    with zipfile.ZipFile(tmp_path / "Title.epub.zip") as archive:
        assert archive.infolist()[0].compress_type == zipfile.ZIP_STORED
    assert storage.read(path) == photos.getvalue()

    storage.write(path, b"not an epub")
    assert storage.read(path) == b"not an epub"


def test_failed_write_keeps_the_original(tmp_path: Path, monkeypatch):
    path = tmp_path / "Title.html"
    path.write_bytes(HTML.encode())

    def full_disk(*_args):
        raise OSError("No space left on device")

    monkeypatch.setattr(storage.os, "replace", full_disk)
    with pytest.raises(OSError):
        storage.compress(path)
    assert [p.name for p in tmp_path.iterdir()] == ["Title.html"]


def test_startup_zips_plain_files_once(tmp_path: Path):
    settings = Settings(data_dir=tmp_path, min_interval=0)
    settings.ensure_dirs()
    db.init_db(settings.db_path)
    folder = settings.downloads_dir / "Fandom" / "alice" / "È bello (7)"
    folder.mkdir(parents=True)
    contents = {"html": HTML.encode(), "epub": epub_bytes(), "pdf": b"%PDF"}
    with db.connect(settings.db_path) as conn:
        store.upsert_work(
            conn,
            {"id": 7, "title": "È bello", "authors": ["alice"], "fandoms": ["Fandom"]},
            folder="Fandom/alice/È bello (7)",
        )
        for fmt, data in contents.items():
            (folder / f"È bello.{fmt}").write_bytes(data)
            relative = f"Fandom/alice/È bello (7)/È bello.{fmt}"
            store.record_file(conn, 7, fmt, relative, len(data), origin="ao3")

    app = create_app(settings)
    with TestClient(app) as api:
        deadline = time.time() + 5
        jobs: list[dict] = []
        while time.time() < deadline and [j["status"] for j in jobs] != ["completed"]:
            time.sleep(0.02)
            jobs = api.get("/api/jobs").json()["jobs"]
        assert [(j["kind"], j["status"], j["total"]) for j in jobs] == [
            ("compress", "completed", 1)
        ]
        assert sorted(p.name for p in folder.iterdir()) == [
            "È bello.epub.zip",
            "È bello.html.zip",
            "È bello.pdf",
        ]

        html = api.get("/api/library/works/7/files/html")
        assert html.content == contents["html"]
        assert html.headers["content-type"].startswith("text/html")
        assert "script-src 'none'" in html.headers["content-security-policy"]
        epub = api.get("/api/library/works/7/files/epub?download=1")
        assert entries(epub.content) == entries(contents["epub"])
        assert epub.headers["content-disposition"].endswith("%C3%88%20bello.epub")
        assert api.get("/api/library/works/7/files/pdf").content == contents["pdf"]

        for fmt in ("html", "epub"):
            export = api.post("/api/library/export", json={"work_ids": [7], "format": fmt})
            (exported,) = entries(export.content).items()
            assert exported[0].endswith(f"È bello.{fmt}")
            assert exported[1] == storage.read(folder / f"È bello.{fmt}")

        assert app.state.manager.submit_compress() is None  # nothing left to zip
    app.state.manager.stop()
