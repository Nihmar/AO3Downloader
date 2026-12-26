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
import ipaddress
import os
import re
import socket
import unicodedata
import uuid
import zipfile
from datetime import UTC, datetime
from html import escape
from urllib.parse import quote, unquote, urlsplit

from bs4 import BeautifulSoup, NavigableString, Tag
from curl_cffi import requests as curl_requests

from .. import db
from ..ao3.book import (
    Ao3Book,
    anchor_ids,
    parse_ao3_html,
    xml_safe,
)
from ..config import Settings
from . import store
from .paths import filename_for_format, folder_for_work, safe_join

# The same bounds as Niman's picture downloads.
MAX_IMAGES_PER_BOOK = 60
MAX_IMAGE_BYTES = 15 * 1024 * 1024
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


def _is_public_host(url: str) -> bool:
    """Work HTML is untrusted: its images must not reach the server's own network."""
    try:
        host = urlsplit(url).hostname
        if not host:
            return False
        addresses = {info[4][0].split("%")[0] for info in socket.getaddrinfo(host, None)}
        return bool(addresses) and all(ipaddress.ip_address(a).is_global for a in addresses)
    except (OSError, ValueError):
        return False


class EpubImageFetcher:
    """Bounded best-effort fetcher for remote images embedded in a work."""

    def __init__(self, user_agent: str, timeout: float = MAX_REMOTE_IMAGE_SECONDS):
        self.user_agent = user_agent
        self.timeout = timeout
        self.session = curl_requests.Session()

    def fetch(self, url: str) -> tuple[bytes, str] | None:
        if not _is_public_host(url):
            return None
        try:
            response = self.session.get(
                url,
                headers={"User-Agent": self.user_agent, "Accept": "image/*,*/*;q=0.8"},
                timeout=self.timeout,
                allow_redirects="safe",
                stream=True,
            )
        except Exception:
            return None
        try:
            if response.status_code != 200:
                return None
            length = response.headers.get("Content-Length")
            if length and length.isdigit() and int(length) > MAX_IMAGE_BYTES:
                return None
            data = bytearray()
            for chunk in response.iter_content():
                data += chunk
                if len(data) > MAX_IMAGE_BYTES:
                    return None
            if not data:
                return None
            sniffed = _sniff_image(bytes(data), response.headers.get("Content-Type"))
            return (bytes(data), sniffed[1]) if sniffed else None
        except Exception:
            return None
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
        # Count attempts, not successes: 60 dead hosts must not stall a conversion further.
        if len(self.by_src) >= MAX_IMAGES_PER_BOOK:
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


def _text_escape(value: object) -> str:
    # Niman's XHTML output escapes double quotes even in text content.
    return escape(xml_safe(str(value or "")), quote=False).replace('"', "&quot;")


def _attrs_text(node: Tag) -> str:
    parts: list[str] = []
    for key, value in node.attrs.items():
        if isinstance(value, (list, tuple)):
            value = " ".join(str(item) for item in value)
        parts.append(f' {key}="{escape(xml_safe(str(value)), quote=True)}"')
    return "".join(parts)


def _trim_text_edges(node: Tag) -> None:
    texts = [item for item in node.descendants if isinstance(item, NavigableString)]
    if not texts:
        return
    first = texts[0]
    stripped = str(first).lstrip()
    if stripped:
        first.replace_with(stripped)
    else:
        first.extract()
    texts = [item for item in node.descendants if isinstance(item, NavigableString)]
    if not texts:
        return
    last = texts[-1]
    stripped = str(last).rstrip()
    if stripped:
        last.replace_with(stripped)
    else:
        last.extract()


BLOCK_TAGS = {
    *("p", "div", "blockquote", "ul", "ol", "li", "dl", "dt", "dd", "pre", "hr", "table"),
    *("figure", "figcaption", "details", "summary", "h1", "h2", "h3", "h4", "h5", "h6"),
}
FLOW_TAGS = ["div", "blockquote", "details"]


INLINE_TAGS = [
    "em",
    "strong",
    "b",
    "i",
    "u",
    "s",
    "small",
    "big",
    "sup",
    "sub",
    "code",
    "q",
    "cite",
]


def _lift_blocks(soup: BeautifulSoup) -> None:
    """``<em><p>a</p><p>b</p></em>`` as ``<p><em>a</em></p><p><em>b</em></p>``."""

    def dress(block: Tag, inline: Tag) -> None:
        inner = [c for c in block.children if isinstance(c, Tag) and c.name in BLOCK_TAGS]
        for child in inner:
            dress(child, inline)
        if not inner and block.contents:
            clone = soup.new_tag(inline.name)
            clone.extend(list(block.contents))
            block.append(clone)

    # Innermost first, so a block is always a direct child when its turn comes.
    for tag in reversed(soup.find_all([*INLINE_TAGS, "p", "span"])):
        if not any(isinstance(c, Tag) and c.name in BLOCK_TAGS for c in tag.children):
            continue
        clone = None
        for child in list(tag.children):
            if isinstance(child, Tag) and child.name in BLOCK_TAGS:
                clone = None
                if tag.name not in {"p", "span"}:
                    dress(child, tag)
                tag.insert_before(child)
            else:
                if clone is None:
                    clone = soup.new_tag(tag.name, attrs=tag.attrs)
                    tag.attrs = {k: v for k, v in tag.attrs.items() if k != "id"}
                    tag.insert_before(clone)
                clone.append(child)
        tag.decompose()


def _wrap_loose_text(soup: BeautifulSoup) -> None:
    """Give text written straight into a block (no ``<p>``) its own paragraph."""
    for container in [soup, *soup.find_all(FLOW_TAGS)]:
        parents = [container, *container.parents]
        if any(p.name not in {*FLOW_TAGS, "li", "td", "th", "dd", soup.name} for p in parents):
            continue  # Inside a list/table wrapper or inline markup: no <p> allowed there.
        run: list = []
        for child in [*container.children, None]:
            if child is not None and not (
                isinstance(child, Tag) and (child.name in BLOCK_TAGS or child.find(BLOCK_TAGS))
            ):
                run.append(child)
                continue
            if any(isinstance(n, Tag) or str(n).strip() for n in run):
                paragraph = soup.new_tag("p")
                run[0].insert_before(paragraph)
                for node in run:
                    paragraph.append(node.extract())
            run = []


def _unwrap_layout_tags(soup: BeautifulSoup, referenced_ids: set[str]) -> None:
    for tag in list(soup.find_all(["div", "span"])):
        if tag.parent is None:
            continue
        if tag.get("id"):
            if str(tag.get("id")) not in referenced_ids and not tag.get_text(strip=True):
                tag.decompose()
                continue
            # Keep anchor ids; a span/div with only an id is a stable anchor.
            continue
        if tag.name == "div":
            # Two blocks in a row must not become one word.
            tag.insert_before(" ")
            tag.insert_after(" ")
        tag.unwrap()


def _split_at_br(soup: BeautifulSoup, node: Tag) -> list[list]:
    """The contents of ``node`` cut at each ``<br>``, also inside inline tags."""
    segments: list[list] = [[]]
    for child in list(node.children):
        if isinstance(child, Tag) and child.name == "br":
            segments.append([])
        elif isinstance(child, Tag) and child.find("br"):
            for index, part in enumerate(_split_at_br(soup, child)):
                if index:
                    segments.append([])
                attrs = {k: v for k, v in child.attrs.items() if index == 0 or k != "id"}
                clone = soup.new_tag(child.name, attrs=attrs)
                clone.extend(part)
                if part:
                    segments[-1].append(clone)
        else:
            segments[-1].append(child.extract())
    return segments


def _split_br_paragraphs(soup: BeautifulSoup) -> None:
    for paragraph in list(soup.find_all("p")):
        if not paragraph.find("br"):
            continue
        for index, segment in enumerate(_split_at_br(soup, paragraph)):
            attrs = {k: v for k, v in paragraph.attrs.items() if index == 0 or k != "id"}
            line = soup.new_tag("p", attrs=attrs)
            line.extend(segment)
            paragraph.insert_before(line)
        paragraph.decompose()


def _drop_empty(soup: BeautifulSoup) -> None:
    """Remove blank paragraphs and links that hold no text, picture or anchor."""
    for tag in soup.find_all(["a", "p"]):
        if not (tag.get("id") or tag.get_text(strip=True) or tag.find("img") or tag.find(id=True)):
            tag.replace_with(" ")


def _clean_block_whitespace(soup: BeautifulSoup) -> None:
    for text_node in list(soup.find_all(string=True)):
        parent = text_node.parent
        if isinstance(parent, Tag) and (parent.name == "pre" or parent.find_parent("pre")):
            continue
        collapsed = re.sub(r"\s+", " ", str(text_node))
        if collapsed != str(text_node):
            text_node.replace_with(collapsed)
    for tag in soup.find_all(
        ["blockquote", "ul", "ol", "li", "p", "h1", "h2", "h3", "h4", "h5", "h6"]
    ):
        if tag.name in {"blockquote", "ul", "ol"}:
            for child in list(tag.children):
                if isinstance(child, NavigableString) and not str(child).strip():
                    child.extract()
        elif tag.name in {"li", "p", "h1", "h2", "h3", "h4", "h5", "h6"}:
            _trim_text_edges(tag)


def _serialize_inline(node: object) -> str:
    if isinstance(node, NavigableString):
        return _text_escape(node)
    if not isinstance(node, Tag):
        return ""
    name = node.name
    attrs = _attrs_text(node)
    if name in {"img", "hr", "br"}:
        return f"<{name}{attrs} />"
    inner = "".join(_serialize_inline(child) for child in node.children)
    return f"<{name}{attrs}>{inner}</{name}>"


def _serialize_block(node: object) -> str:
    if isinstance(node, NavigableString):
        text = str(node)
        if not text.strip():
            return ""
        return _text_escape(text)
    if not isinstance(node, Tag):
        return ""
    name = node.name
    attrs = _attrs_text(node)
    if name in {
        "p",
        "h1",
        "h2",
        "h3",
        "h4",
        "h5",
        "h6",
        "pre",
        "figure",
        "figcaption",
        "table",
        "thead",
        "tbody",
        "tfoot",
        "tr",
        "td",
        "th",
        "dl",
        "dt",
        "dd",
    }:
        return (
            f"<{name}{attrs}>"
            + "".join(_serialize_inline(child) for child in node.children)
            + f"</{name}>"
        )
    if name in {"hr", "br"}:
        return f"<{name}{attrs} />"
    if name in {"blockquote", "ul", "ol"}:
        children: list[str] = []
        for child in node.children:
            if isinstance(child, NavigableString):
                if str(child).strip():
                    children.append(_text_escape(str(child).strip()))
            elif isinstance(child, Tag):
                if name in {"ul", "ol"} and child.name == "li":
                    children.append(
                        f"<li{_attrs_text(child)}>"
                        + "".join(_serialize_inline(item) for item in child.children)
                        + "</li>"
                    )
                else:
                    rendered = _serialize_block(child)
                    if rendered:
                        children.append(rendered)
        inner = "\n".join(children)
        return f"<{name}{attrs}>\n{inner}\n</{name}>"
    if name == "li":
        return (
            f"<li{attrs}>" + "".join(_serialize_inline(child) for child in node.children) + "</li>"
        )
    return (
        f"<{name}{attrs}>"
        + "".join(_serialize_inline(child) for child in node.children)
        + f"</{name}>"
    )


def _process_fragment(
    html: str,
    *,
    current_file: str,
    anchor_map: dict[str, str],
    images: _ImageStore,
    referenced_ids: set[str],
) -> str:
    soup = BeautifulSoup(html or "", "html.parser")
    local_ids = {str(tag.get("id")) for tag in soup.find_all(id=True) if tag.get("id")}
    for img in list(soup.find_all("img")):
        src = str(img.get("src") or "")
        key = images.resolve(src)
        if key is None:
            # Not in the book: keep its words, linked to where the picture is.
            words = str(img.get("alt") or "").strip()
            if src.lower().startswith(("http://", "https://")):
                words = words or src
                if img.find_parent("a") is None:
                    link = soup.new_tag("a", href=src)
                    link.string = words
                    img.replace_with(link)
                    continue
            img.replace_with(words)
            continue
        # Notes live in OEBPS/text/, images in OEBPS/images/.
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

    _lift_blocks(soup)
    _wrap_loose_text(soup)
    _unwrap_layout_tags(soup, referenced_ids)
    _split_br_paragraphs(soup)
    _drop_empty(soup)
    _clean_block_whitespace(soup)
    lines: list[str] = []
    for child in soup.children:
        if isinstance(child, NavigableString):
            if str(child).strip():
                lines.append(_text_escape(str(child).strip()))
        elif isinstance(child, Tag):
            rendered = _serialize_block(child)
            if rendered:
                lines.append(rendered)
    return "\n".join(lines)


def _slugify(value: str) -> str:
    text = unicodedata.normalize("NFKC", value or "").strip().lower()
    text = re.sub(r"[^\w\s-]", "", text)
    text = re.sub(r"[\s_]+", "-", text)
    text = re.sub(r"-+", "-", text).strip("-")
    return text or "title"


def _note_xhtml(title: str, body: str, language: str) -> str:
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!DOCTYPE html>\n"
        f'<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="{_xml_attr(language)}" '
        f'lang="{_xml_attr(language)}">\n'
        "<head>\n"
        '  <meta charset="utf-8" />\n'
        f"  <title>{_xml_text(title)}</title>\n"
        '  <link rel="stylesheet" type="text/css" href="../style.css" />\n'
        '  <link rel="stylesheet" type="text/css" href="../fonts.css" />\n'
        "</head>\n"
        "<body>\n"
        f'<article class="note">\n{body}\n</article>\n'
        "</body>\n"
        "</html>\n"
    )


def _nav_xhtml(title: str, entries: list[tuple[str, str]], language: str) -> str:
    items = "\n".join(
        f'        <li><a href="{_xml_attr(href)}">{_xml_text(label)}</a></li>'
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


STYLE_CSS = """:root {
  color-scheme: light dark;
  --text: #1f1f1f; --muted: #6b6b6b; --bg: #ffffff; --line: #e3e3e3;
  --code-bg: #f5f5f4; --accent: #3b6fd4; --mark: #fff3a3;
}
@media (prefers-color-scheme: dark) {
  :root {
    --text: #e6e6e6; --muted: #a0a0a0; --bg: #1b1b1b; --line: #3a3a3a;
    --code-bg: #262626; --accent: #8fb0f5; --mark: #6b5a00;
  }
}
html { background: var(--bg); color: var(--text); }
body {
  margin: 0; padding: 2rem 1rem;
  font: 16px/1.6 system-ui, -apple-system, "Segoe UI", Roboto, "Noto Sans",
    Ubuntu, Cantarell, sans-serif;
}
.note { max-width: 46rem; margin: 0 auto; overflow-wrap: break-word; }
h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.6em 0 0.6em; }
h1 { font-size: 1.9em; } h2 { font-size: 1.5em; } h3 { font-size: 1.25em; }
p, ul, ol, table, pre, blockquote, .callout, .math-block, .diagram,
.todo-block {
  margin: 0 0 1em; }
a { color: var(--accent); }
.wikilink { color: var(--accent); }
a.wikilink { text-decoration: none; border-bottom: 1px solid currentColor; }
.tag { color: var(--accent); }
.embed { color: var(--muted); }
img { max-width: 100%; height: auto; }
mark { background: var(--mark); color: inherit; padding: 0 0.1em; }
code, pre {
  font-family: ui-monospace, "Cascadia Code", "SF Mono", Menlo, Consolas,
    "DejaVu Sans Mono", monospace;
  font-size: 0.9em;
}
:not(pre) > code { background: var(--code-bg); padding: 0.1em 0.3em;
  border-radius: 4px; }
pre { background: var(--code-bg); padding: 0.8em 1em; border-radius: 6px;
  overflow-x: auto; line-height: 1.45; }
blockquote { margin-left: 0; padding-left: 1em;
  border-left: 3px solid var(--line); color: var(--muted); }
hr { border: 0; border-top: 1px solid var(--line); margin: 2em 0; }
table { border-collapse: collapse; display: block; overflow-x: auto; }
th, td { border: 1px solid var(--line); padding: 0.35em 0.7em; }
th { background: var(--code-bg); }
li.task-list-item { list-style: none; }
li.task-list-item input { margin: 0 0.5em 0 -1.4em; }
svg.math { color: inherit; }
.math-block { text-align: center; overflow-x: auto; }
.math-block svg.math { display: inline-block; }
.diagram { text-align: center; overflow-x: auto; }
.diagram svg { display: inline-block; max-width: 100%; height: auto;
  background: #fff; border-radius: 6px; }
.callout { border-left: 4px solid var(--callout);
  background: color-mix(in srgb, var(--callout) 10%, transparent);
  border-radius: 4px; padding: 0.6em 1em; }
.callout-title { color: var(--callout); font-weight: 600; }
details.callout > summary { cursor: pointer; }
.callout-body > :last-child { margin-bottom: 0; }
.columns { display: flex; flex-wrap: wrap; gap: 1.5em; margin: 0 0 1em; }
.column { flex: 1 1 0; min-width: min(16em, 100%); }
.column > :last-child { margin-bottom: 0; }
.column .columns { flex-direction: column; }
.todo-block { border: 1px solid var(--line); border-radius: 6px;
  padding: 0.4em 1em; }
.todo-block.todo-failed { border-color: #e45649; }
.todo-block p, .todo-block ul { margin: 0.4em 0; }
.todo-head { color: var(--muted); }
.todo-head strong { color: var(--text); }
.todo-tasks, .todo-problems { list-style: none; padding: 0; }
.todo-done { color: var(--muted); text-decoration: line-through; }
.footnotes { font-size: 0.9em; color: var(--muted);
  border-top: 1px solid var(--line); margin-top: 2em; }
.hljs-comment, .hljs-quote { color: #a0a1a7; font-style: italic; }
.hljs-keyword, .hljs-selector-tag, .hljs-doctag { color: #a626a4; }
.hljs-string, .hljs-regexp, .hljs-addition, .hljs-attribute { color: #50a14f; }
.hljs-number, .hljs-literal, .hljs-built_in, .hljs-type { color: #986801; }
.hljs-title, .hljs-section, .hljs-name { color: #4078f2; }
.hljs-variable, .hljs-template-variable, .hljs-attr { color: #e45649; }
.hljs-meta, .hljs-symbol, .hljs-bullet, .hljs-link { color: #0184bb; }
.hljs-deletion { color: #e45649; }
@media (prefers-color-scheme: dark) {
  .hljs-comment, .hljs-quote { color: #7f848e; }
  .hljs-keyword, .hljs-selector-tag, .hljs-doctag { color: #c678dd; }
  .hljs-string, .hljs-regexp, .hljs-addition, .hljs-attribute {
    color: #98c379; }
  .hljs-number, .hljs-literal, .hljs-built_in, .hljs-type { color: #d19a66; }
  .hljs-title, .hljs-section, .hljs-name { color: #61afef; }
  .hljs-variable, .hljs-template-variable, .hljs-attr { color: #e06c75; }
  .hljs-meta, .hljs-symbol, .hljs-bullet, .hljs-link { color: #56b6c2; }
}
@media print {
  @page { size: A4; margin: 18mm; }
  :root { --text: #000; --bg: #fff; }
  body { padding: 0; font-size: 11pt; }
  .note { max-width: none; }
  pre, blockquote, .callout, .math-block, .diagram, .todo-block, table, img {
    break-inside: avoid; }
  h1, h2, h3, h4, h5, h6 { break-after: avoid; }
  a { color: inherit; }
}
"""

FONTS_CSS = ""


def build_epub_bytes(
    book: Ao3Book,
    *,
    work_id: int,
    language: str = "en",
    fetcher=None,
) -> bytes:
    """Build an EPUB 3 file for ``book`` and return its bytes."""
    images = _ImageStore(fetcher)
    front_html, chapters = book.intro_html, book.chapters
    if len(chapters) == 1 and chapters[0].title == book.title:
        # A work without chapter headings is one page, not a title page plus a
        # chapter that repeats the title.
        front_html, chapters = f"{front_html}\n{chapters[0].html}", []
    note_files = [f"note-{i + 1}.xhtml" for i in range(len(chapters) + 1)]
    if not chapters:
        note_files = ["note.xhtml"]
    title_file = note_files[0]
    chapter_files = note_files[1:]
    loaded_parts = [
        (front_html, title_file),
        *[(chapter.html, chapter_files[index]) for index, chapter in enumerate(chapters)],
    ]
    referenced_ids: set[str] = set()
    for part_html, _file in loaded_parts:
        part_soup = BeautifulSoup(part_html or "", "html.parser")
        for anchor in part_soup.find_all("a"):
            href = str(anchor.get("href") or "")
            if href.startswith("#") and len(href) > 1:
                referenced_ids.add(unquote(href[1:]))
    anchor_map: dict[str, str] = {}
    for index, chapter in enumerate(chapters):
        for anchor in anchor_ids(chapter.html):
            anchor_map.setdefault(anchor, chapter_files[index])
    for anchor in anchor_ids(front_html):
        anchor_map.setdefault(anchor, title_file)

    intro_html = _process_fragment(
        front_html,
        current_file=title_file,
        anchor_map=anchor_map,
        images=images,
        referenced_ids=referenced_ids,
    )
    title_heading = f'<h1 id="{_xml_attr(_slugify(book.title))}">{_xml_text(book.title)}</h1>'
    title_body = title_heading
    if intro_html:
        title_body += "\n" + intro_html
    payloads: list[tuple[str, str, str]] = [(book.title, title_file, title_body)]
    for index, chapter in enumerate(chapters):
        body = _process_fragment(
            chapter.html,
            current_file=chapter_files[index],
            anchor_map=anchor_map,
            images=images,
            referenced_ids=referenced_ids,
        )
        heading = f'<h2 id="chapter-{index + 1}">{_xml_text(chapter.title)}</h2>'
        content = f"{heading}\n{body}" if body else heading
        payloads.append((chapter.title, chapter_files[index], content))

    source = book.source or f"https://archiveofourown.org/works/{work_id}"
    identifier = f"urn:uuid:{uuid.uuid5(uuid.NAMESPACE_URL, source)}"
    modified = datetime.now(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")

    manifest_items: list[str] = [
        '    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav" />',
        '    <item id="css" href="style.css" media-type="text/css" />',
        '    <item id="fonts" href="fonts.css" media-type="text/css" />',
    ]
    spine_items: list[str] = []
    nav_entries: list[tuple[str, str]] = []
    for index, (title, href, _content) in enumerate(payloads, start=1):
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
    for tag in book.additional_tags[:50]:
        subject = str(tag or "").strip().lower()
        if subject:
            dc_lines.append(f"    <dc:subject>{_xml_text(subject)}</dc:subject>")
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
        for key, (_name, data) in image_order:
            archive.writestr(f"OEBPS/{key}", data, compress_type=zipfile.ZIP_STORED)
        for title, href, content in payloads:
            archive.writestr(
                f"OEBPS/text/{href}",
                _note_xhtml(title, content, language or "en"),
                compress_type=zipfile.ZIP_DEFLATED,
            )
        archive.writestr("OEBPS/style.css", STYLE_CSS, compress_type=zipfile.ZIP_DEFLATED)
        archive.writestr("OEBPS/fonts.css", FONTS_CSS, compress_type=zipfile.ZIP_DEFLATED)
        archive.writestr(
            "OEBPS/nav.xhtml",
            _nav_xhtml(book.title, nav_entries, language or "en"),
            compress_type=zipfile.ZIP_DEFLATED,
        )
        archive.writestr("OEBPS/content.opf", opf, compress_type=zipfile.ZIP_DEFLATED)
    return buf.getvalue()


def convert_work_to_epub(
    settings: Settings,
    work_id: int,
    *,
    source: str = "ao3",
    skip_existing: bool = False,
    force: bool = False,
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
        if epub_file.get("origin") != "converted":
            source_name = {
                "ao3": "AO3",
                "ffn": "FanFiction.Net",
                "wattpad": "Wattpad",
            }.get(source, source)
            raise EpubConversionError(
                f"This work already has an EPUB file from {source_name}; not overwriting it.",
                409,
                skipped=True,
            )
        if skip_existing and not force:
            raise EpubConversionError("EPUB already exists.", 409, skipped=True)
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
    elif source == "wattpad":
        from ..sources.wattpad.book import parse_wattpad_html

        book = parse_wattpad_html(
            html_text,
            fallback_title=work.get("title") or "",
            fallback_authors=work.get("authors") or [],
            fallback_language=work.get("language_code") or work.get("language"),
            fallback_source=work.get("url") or f"https://www.wattpad.com/story/{work_id}",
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
        if epub_file is not None and epub_file["relative_path"] != relative:
            # The title changed since the last conversion: drop the old copy.
            try:
                safe_join(settings.downloads_dir, epub_file["relative_path"]).unlink(
                    missing_ok=True
                )
            except (OSError, ValueError):
                pass
        return store.get_work(conn, source=source, work_id=work_id) or work
