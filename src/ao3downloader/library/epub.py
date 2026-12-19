"""Convert AO3 HTML downloads to EPUB 3.

The container structure mirrors Niman's EPUB writer: ``mimetype`` first and
uncompressed, ``META-INF/container.xml``, an ``OEBPS`` package with XHTML
chapters, a navigation document, styles, and images stored once with their
media types. AO3-specific handling (preface metadata, chapter notes/endnotes,
summary/notes, chapter splitting and internal endnote links) comes from
``ao3/book.py``.
"""

from __future__ import annotations

import base64
import hashlib
import io
import os
import re
import uuid
import zipfile
from datetime import UTC, datetime
from html import escape
from urllib.parse import quote, unquote, urlsplit

from bs4 import BeautifulSoup
from curl_cffi import requests as curl_requests

from .. import db
from ..ao3.book import (
    Ao3Book,
    anchor_ids,
    parse_ao3_html,
    serialize_soup,
    xml_safe,
)
from ..config import Settings
from . import store
from .paths import filename_for_format, folder_for_work, safe_join

MAX_IMAGES_PER_BOOK = 40
MAX_IMAGE_BYTES = 10 * 1024 * 1024
MAX_REMOTE_IMAGE_SECONDS = 10.0


class EpubConversionError(Exception):
    def __init__(self, message: str, status_code: int = 400, skipped: bool = False):
        super().__init__(message)
        self.status_code = status_code
        self.skipped = skipped


def _xml_text(value: object) -> str:
    return escape(xml_safe(str(value or "")), quote=False)


def _xml_attr(value: object) -> str:
    return escape(xml_safe(str(value or "")), quote=True)


def _sniff_image(data: bytes, content_type: str | None = None) -> tuple[str, str] | None:
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png", "png"
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg", "jpg"
    if data.startswith((b"GIF87a", b"GIF89a")):
        return "image/gif", "gif"
    if len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp", "webp"
    ctype = (content_type or "").split(";")[0].strip().lower()
    mapping = {
        "image/png": ("image/png", "png"),
        "image/jpeg": ("image/jpeg", "jpg"),
        "image/jpg": ("image/jpeg", "jpg"),
        "image/gif": ("image/gif", "gif"),
        "image/webp": ("image/webp", "webp"),
    }
    return mapping.get(ctype)


def _decode_data_image(src: str) -> tuple[bytes, str] | None:
    match = re.match(r"^data:(image/[a-zA-Z0-9.+-]+);base64,(.*)$", src.strip(), re.S)
    if not match:
        return None
    try:
        data = base64.b64decode(match.group(2), validate=False)
    except Exception:
        return None
    if not data or len(data) > MAX_IMAGE_BYTES:
        return None
    sniffed = _sniff_image(data, match.group(1))
    return (data, sniffed[1]) if sniffed else None


class EpubImageFetcher:
    """Bounded best-effort fetcher for remote images embedded in a work."""

    def __init__(self, user_agent: str, timeout: float = MAX_REMOTE_IMAGE_SECONDS):
        self.user_agent = user_agent
        self.timeout = timeout
        self.session = curl_requests.Session()

    def fetch(self, url: str) -> tuple[bytes, str] | None:
        try:
            response = self.session.get(
                url,
                headers={"User-Agent": self.user_agent, "Accept": "image/*,*/*;q=0.8"},
                timeout=self.timeout,
                allow_redirects=True,
            )
        except Exception:
            return None
        try:
            if response.status_code != 200:
                return None
            length = response.headers.get("Content-Length")
            if length and length.isdigit() and int(length) > MAX_IMAGE_BYTES:
                return None
            content_type = response.headers.get("Content-Type")
            if content_type and not content_type.lower().startswith("image/"):
                sniffed = _sniff_image(response.content[:64], content_type)
                if sniffed is None:
                    return None
            data = response.content
            if not data or len(data) > MAX_IMAGE_BYTES:
                return None
            sniffed = _sniff_image(data, content_type)
            return (data, sniffed[1]) if sniffed else None
        finally:
            response.close()

    def close(self) -> None:
        try:
            self.session.close()
        except Exception:
            pass


class _ImageStore:
    def __init__(self, fetcher=None):
        self.fetcher = fetcher
        self.images: dict[str, tuple[str, bytes]] = {}
        self.by_src: dict[str, str | None] = {}
        self.limit_reached = False

    def add_image(self, data: bytes, ext: str) -> str:
        digest = hashlib.sha256(data).hexdigest()[:16]
        name = f"image-{digest}.{ext}"
        key = f"images/{name}"
        self.images[key] = (name, data)
        return key

    def resolve(self, src: str) -> str | None:
        if src.startswith("//"):
            src = f"https:{src}"
        if src in self.by_src:
            return self.by_src[src]
        if len(self.images) >= MAX_IMAGES_PER_BOOK:
            self.limit_reached = True
            self.by_src[src] = None
            return None
        if src.lower().startswith("data:"):
            decoded = _decode_data_image(src)
            if decoded is not None:
                key = self.add_image(*decoded)
                self.by_src[src] = key
                return key
            self.by_src[src] = None
            return None
        try:
            scheme = urlsplit(src).scheme.lower()
        except ValueError:
            self.by_src[src] = None
            return None
        if scheme not in {"http", "https"} or self.fetcher is None:
            self.by_src[src] = None
            return None
        try:
            if hasattr(self.fetcher, "fetch"):
                fetched = self.fetcher.fetch(src)
            else:
                fetched = self.fetcher(src)
        except Exception:
            fetched = None
        if not fetched:
            self.by_src[src] = None
            return None
        data, ext = fetched
        if not data or ext not in {"png", "jpg", "jpeg", "gif", "webp"}:
            self.by_src[src] = None
            return None
        if ext == "jpeg":
            ext = "jpg"
        key = self.add_image(data, ext)
        self.by_src[src] = key
        return key


def _process_fragment(
    html: str,
    *,
    current_file: str,
    anchor_map: dict[str, str],
    images: _ImageStore,
) -> str:
    soup = BeautifulSoup(html or "", "html.parser")
    local_ids = {str(tag.get("id")) for tag in soup.find_all(id=True) if tag.get("id")}
    for img in list(soup.find_all("img")):
        src = str(img.get("src") or "")
        key = images.resolve(src)
        if key is None:
            img.decompose()
            continue
        # Chapters live in OEBPS/text/, images in OEBPS/images/.
        img["src"] = f"../{key}"
        img.attrs.pop("width", None)
        img.attrs.pop("height", None)
    for anchor in list(soup.find_all("a")):
        href = anchor.get("href")
        if not href or not href.startswith("#") or len(href) <= 1:
            continue
        target_id = unquote(href[1:])
        fragment = quote(target_id, safe="-_.~")
        if target_id in local_ids:
            anchor["href"] = f"#{fragment}"
            continue
        target_file = anchor_map.get(target_id)
        if target_file is None:
            continue
        if target_file == current_file:
            anchor["href"] = f"#{fragment}"
        else:
            anchor["href"] = f"{target_file}#{fragment}"
    return serialize_soup(soup)


def _front_matter_section(book: Ao3Book, intro_html: str) -> str:
    parts: list[str] = [f"<h1>{_xml_text(book.title)}</h1>"]
    if book.authors:
        byline = ", ".join(_xml_text(author) for author in book.authors)
        parts.append(f'<p class="byline">by {byline}</p>')
    rows: list[tuple[str, str]] = []
    if book.fandoms:
        rows.append(("Fandoms", ", ".join(book.fandoms)))
    if book.rating:
        rows.append(("Rating", ", ".join(book.rating)))
    if book.warnings:
        rows.append(("Archive Warnings", ", ".join(book.warnings)))
    if book.categories:
        rows.append(("Categories", ", ".join(book.categories)))
    if book.relationships:
        rows.append(("Relationships", ", ".join(book.relationships)))
    if book.characters:
        rows.append(("Characters", ", ".join(book.characters)))
    if book.additional_tags:
        rows.append(("Additional Tags", ", ".join(book.additional_tags)))
    if book.series:
        series = book.series
        if book.series_index is not None:
            series = f"Part {book.series_index} of {series}"
        rows.append(("Series", series))
    stats = []
    if book.published:
        stats.append(f"Published: {book.published}")
    if book.updated:
        stats.append(f"Updated: {book.updated}")
    if book.words is not None:
        stats.append(f"Words: {book.words:,}")
    if stats:
        rows.append(("Stats", " · ".join(stats)))
    if book.source:
        rows.append(("Source", book.source))
    if rows:
        parts.append('<dl class="metadata">')
        for label, value in rows:
            if label == "Source":
                parts.append(
                    f'<dt>{_xml_text(label)}</dt><dd><a href="{_xml_attr(value)}">'
                    f"{_xml_text(value)}</a></dd>"
                )
            else:
                parts.append(f"<dt>{_xml_text(label)}</dt><dd>{_xml_text(value)}</dd>")
        parts.append("</dl>")
    if intro_html:
        parts.append(f'<section class="intro">{intro_html}</section>')
    return "\n".join(parts)


def _chapter_xhtml(title: str, body: str, language: str) -> str:
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!DOCTYPE html>\n"
        f'<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="{_xml_attr(language)}" '
        f'lang="{_xml_attr(language)}">\n'
        "<head>\n"
        '  <meta charset="utf-8" />\n'
        f"  <title>{_xml_text(title)}</title>\n"
        '  <link rel="stylesheet" type="text/css" href="../style.css" />\n'
        "</head>\n"
        "<body>\n"
        f'<article class="ao3-book">\n{body}\n</article>\n'
        "</body>\n"
        "</html>\n"
    )


def _nav_xhtml(title: str, entries: list[tuple[str, str]], language: str) -> str:
    items = "\n".join(
        f'      <li><a href="{_xml_attr(href)}">{_xml_text(label)}</a></li>'
        for label, href in entries
    )
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!DOCTYPE html>\n"
        '<html xmlns="http://www.w3.org/1999/xhtml" '
        'xmlns:epub="http://www.idpf.org/2007/ops" '
        f'xml:lang="{_xml_attr(language)}" lang="{_xml_attr(language)}">\n'
        "<head>\n"
        '  <meta charset="utf-8" />\n'
        f"  <title>{_xml_text(title)}</title>\n"
        "</head>\n"
        "<body>\n"
        '  <nav epub:type="toc" id="toc">\n'
        f"    <h1>{_xml_text(title)}</h1>\n"
        "    <ol>\n"
        f"{items}\n"
        "    </ol>\n"
        "  </nav>\n"
        "</body>\n"
        "</html>\n"
    )


STYLE_CSS = """\
:root { color-scheme: light dark; }
html { background: #ffffff; color: #1f1f1f; }
@media (prefers-color-scheme: dark) {
  html { background: #17191d; color: #e6e6e6; }
}
body { margin: 0; padding: 1.2rem; line-height: 1.6; }
article.ao3-book { max-width: 42rem; margin: 0 auto; overflow-wrap: break-word; }
h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.4em 0 0.6em; }
h1 { font-size: 1.7em; }
p { margin: 0 0 0.9em; }
blockquote { margin: 0 0 0.9em; padding-left: 0.9em; border-left: 3px solid #b9c0ca; color: #5b6470; }
@media (prefers-color-scheme: dark) {
  blockquote { border-left-color: #465063; color: #aeb7c4; }
}
img { max-width: 100%; height: auto; }
hr { border: 0; border-top: 1px solid #c9ced6; margin: 1.6em 0; }
a { color: #2d5aa8; }
@media (prefers-color-scheme: dark) { a { color: #8fb0f5; } }
dl.metadata { font-size: 0.9em; color: #5b6470; }
dl.metadata dt { font-weight: 600; margin-top: 0.4em; }
dl.metadata dd { margin: 0 0 0.2em; }
p.byline { font-style: italic; color: #5b6470; }
section.intro { margin: 1.2em 0; }
"""


def build_epub_bytes(
    book: Ao3Book,
    *,
    work_id: int,
    language: str = "en",
    fetcher=None,
) -> bytes:
    """Build an EPUB 3 file for ``book`` and return its bytes."""
    images = _ImageStore(fetcher)
    single = len(book.chapters) == 1
    chapter_files = [f"chapter-{i + 1:02d}.xhtml" for i in range(len(book.chapters))]
    title_file = chapter_files[0] if single else "title.xhtml"
    anchor_map: dict[str, str] = {}
    for index, chapter in enumerate(book.chapters):
        for anchor in anchor_ids(chapter.html):
            anchor_map.setdefault(anchor, chapter_files[index])
    for anchor in anchor_ids(book.intro_html):
        anchor_map.setdefault(anchor, title_file)
    intro_html = _process_fragment(
        book.intro_html,
        current_file=title_file,
        anchor_map=anchor_map,
        images=images,
    )
    chapters_payload: list[tuple[str, str, str]] = []
    if single:
        chapter = book.chapters[0]
        front = _front_matter_section(book, intro_html)
        body = _process_fragment(
            chapter.html,
            current_file=chapter_files[0],
            anchor_map=anchor_map,
            images=images,
        )
        heading = "" if chapter.title == book.title else f"<h1>{_xml_text(chapter.title)}</h1>"
        content = f"{front}\n<hr />\n{heading}\n{body}" if body else front
        chapters_payload.append((book.title, chapter_files[0], content))
    else:
        chapters_payload.append(("Title Page", title_file, _front_matter_section(book, intro_html)))
        for index, chapter in enumerate(book.chapters):
            body = _process_fragment(
                chapter.html,
                current_file=chapter_files[index],
                anchor_map=anchor_map,
                images=images,
            )
            content = f"<h1>{_xml_text(chapter.title)}</h1>\n{body}"
            chapters_payload.append((chapter.title, chapter_files[index], content))

    source = book.source or f"https://archiveofourown.org/works/{work_id}"
    identifier = f"urn:uuid:{uuid.uuid5(uuid.NAMESPACE_URL, source)}"
    modified = datetime.now(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")

    manifest_items: list[str] = [
        '    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav" />',
        '    <item id="css" href="style.css" media-type="text/css" />',
    ]
    spine_items: list[str] = []
    nav_entries: list[tuple[str, str]] = []
    for index, (title, href, _content) in enumerate(chapters_payload, start=1):
        item_id = f"ch{index}"
        manifest_items.append(
            f'    <item id="{item_id}" href="text/{_xml_attr(href)}" '
            'media-type="application/xhtml+xml" />'
        )
        spine_items.append(f'    <itemref idref="{item_id}" />')
        nav_entries.append((title, f"text/{href}"))

    mime_ext = {"png": "image/png", "jpg": "image/jpeg", "gif": "image/gif", "webp": "image/webp"}
    image_order = list(images.images.items())
    for index, (key, (name, _data)) in enumerate(image_order, start=1):
        ext = name.rsplit(".", 1)[-1]
        manifest_items.append(
            f'    <item id="img{index}" href="{_xml_attr(key)}" '
            f'media-type="{mime_ext.get(ext, "application/octet-stream")}" />'
        )

    dc_lines = [
        f'    <dc:identifier id="pub-id">{_xml_text(identifier)}</dc:identifier>',
        f"    <dc:title>{_xml_text(book.title)}</dc:title>",
        f"    <dc:language>{_xml_attr(language or 'en')}</dc:language>",
    ]
    for author in book.authors:
        if author.strip():
            dc_lines.append(f"    <dc:creator>{_xml_text(author)}</dc:creator>")
    if book.summary:
        dc_lines.append(f"    <dc:description>{_xml_text(book.summary)}</dc:description>")
    if book.published:
        dc_lines.append(f"    <dc:date>{_xml_text(book.published)}</dc:date>")
    for subject in book.subjects[:50]:
        if subject.strip():
            dc_lines.append(f"    <dc:subject>{_xml_text(subject)}</dc:subject>")
    if source:
        dc_lines.append(f"    <dc:source>{_xml_text(source)}</dc:source>")
    if book.series:
        dc_lines.append(
            f'    <meta property="belongs-to-collection" id="series">{_xml_text(book.series)}</meta>'
        )
        dc_lines.append('    <meta refines="#series" property="collection-type">series</meta>')
        if book.series_index is not None:
            dc_lines.append(
                f'    <meta refines="#series" property="group-position">{book.series_index}</meta>'
            )
    dc_lines.append(f'    <meta property="dcterms:modified">{modified}</meta>')

    opf = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" '
        'unique-identifier="pub-id" xml:lang="'
        f'{_xml_attr(language or "en")}">\n'
        '  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">\n'
        + "\n".join(dc_lines)
        + "\n  </metadata>\n  <manifest>\n"
        + "\n".join(manifest_items)
        + "\n  </manifest>\n  <spine>\n"
        + "\n".join(spine_items)
        + "\n  </spine>\n</package>\n"
    )

    container_xml = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\n'
        "  <rootfiles>\n"
        '    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml" />\n'
        "  </rootfiles>\n"
        "</container>\n"
    )

    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as archive:
        mimetype_info = zipfile.ZipInfo("mimetype")
        mimetype_info.compress_type = zipfile.ZIP_STORED
        archive.writestr(mimetype_info, "application/epub+zip")
        archive.writestr(
            "META-INF/container.xml",
            container_xml,
            compress_type=zipfile.ZIP_DEFLATED,
        )
        archive.writestr("OEBPS/content.opf", opf, compress_type=zipfile.ZIP_DEFLATED)
        archive.writestr(
            "OEBPS/nav.xhtml",
            _nav_xhtml(book.title, nav_entries, language or "en"),
            compress_type=zipfile.ZIP_DEFLATED,
        )
        archive.writestr("OEBPS/style.css", STYLE_CSS, compress_type=zipfile.ZIP_DEFLATED)
        for title, href, content in chapters_payload:
            archive.writestr(
                f"OEBPS/text/{href}",
                _chapter_xhtml(title, content, language or "en"),
                compress_type=zipfile.ZIP_DEFLATED,
            )
        for key, (_name, data) in image_order:
            archive.writestr(f"OEBPS/{key}", data, compress_type=zipfile.ZIP_STORED)
    return buf.getvalue()


def convert_work_to_epub(
    settings: Settings,
    work_id: int,
    *,
    source: str = "ao3",
    skip_existing: bool = False,
    fetcher=None,
) -> dict:
    """Convert a library work's HTML file to EPUB and register it.

    Returns the updated work dictionary. Raises ``EpubConversionError`` with
    ``skipped=True`` when there is nothing to do (no HTML, or an EPUB already
    exists and is not being overwritten).
    """
    source = str(source or "ao3").strip().lower()
    with db.connect(settings.db_path) as conn:
        work = store.get_work(conn, source=source, work_id=work_id)
    if work is None:
        raise EpubConversionError("Work not found in the library.", 404, skipped=True)
    source = work.get("source") or source
    files = work.get("files") or []
    html_file = next((f for f in files if f["format"] == "html"), None)
    epub_file = next((f for f in files if f["format"] == "epub"), None)
    if epub_file is not None:
        if skip_existing:
            raise EpubConversionError("EPUB already exists.", 409, skipped=True)
        if epub_file.get("origin") != "converted":
            source_name = "AO3" if source == "ao3" else "FanFiction.Net"
            raise EpubConversionError(
                f"This work already has an EPUB file from {source_name}; not overwriting it.",
                409,
                skipped=True,
            )
    if html_file is None:
        raise EpubConversionError(
            "No HTML file is available to convert. Download the HTML format first.",
            400,
            skipped=True,
        )
    try:
        html_path = safe_join(settings.downloads_dir, html_file["relative_path"])
    except ValueError as exc:
        raise EpubConversionError("Invalid HTML file path.", 400) from exc
    if not html_path.is_file():
        raise EpubConversionError("The HTML file is missing from disk.", 404, skipped=True)
    html_text = html_path.read_text(encoding="utf-8", errors="replace")
    if source == "ffn":
        from ..sources.ffn.book import parse_ffn_html

        book = parse_ffn_html(
            html_text,
            fallback_title=work.get("title") or "",
            fallback_authors=work.get("authors") or [],
            fallback_language=work.get("language_code") or work.get("language"),
            fallback_source=work.get("url") or f"https://www.fanfiction.net/s/{work_id}/1/",
            work_id=work_id,
            reader_links=False,
        )
    else:
        book = parse_ao3_html(
            html_text,
            fallback_title=work.get("title") or "",
            fallback_authors=work.get("authors") or [],
            fallback_language=work.get("language_code") or work.get("language"),
            fallback_source=work.get("url") or f"https://archiveofourown.org/works/{work_id}",
            work_id=work_id,
            reader_links=False,
        )
    if not book.chapters:
        raise EpubConversionError("Could not find readable chapters in the HTML file.", 400)

    language = (work.get("language_code") or book.language or "en").split("-")[0] or "en"
    own_fetcher = None
    if fetcher is None:
        own_fetcher = EpubImageFetcher(settings.user_agent)
        fetcher = own_fetcher
    try:
        data = build_epub_bytes(book, work_id=work_id, language=language, fetcher=fetcher)
    finally:
        if own_fetcher is not None:
            own_fetcher.close()

    folder = work.get("folder") or folder_for_work(work, source)
    relative = f"{folder}/{filename_for_format(work['title'], work_id, 'epub')}"
    destination = safe_join(settings.downloads_dir, relative)
    destination.parent.mkdir(parents=True, exist_ok=True)
    temp = destination.with_name(destination.name + ".tmp")
    try:
        temp.write_bytes(data)
        os.replace(temp, destination)
    except OSError as exc:
        temp.unlink(missing_ok=True)
        raise EpubConversionError(f"Could not write the EPUB file: {exc}", 500) from exc

    with db.connect(settings.db_path) as conn:
        store.record_file(
            conn,
            source=source,
            work_id=work_id,
            fmt="epub",
            relative_path=relative,
            size=len(data),
            origin="converted",
        )
        return store.get_work(conn, source=source, work_id=work_id) or work
