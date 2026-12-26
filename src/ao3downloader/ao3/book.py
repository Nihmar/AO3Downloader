"""Parse AO3 HTML downloads into a clean book model.

The AO3-specific structure follows the approach used by Niman's
``html_book_ao3.dart``: an AO3 HTML download has ``div#preface`` (metadata,
title, authors, summary/notes and related works), ``div#chapters`` (chapter
headings inside ``div.meta.group`` plus chapter notes/endnotes) and
``div#afterword`` (work end notes and related works). Chapter notes belong
above the chapter text and endnotes stay with their chapter so ``#endnotesN``
links keep working.

Parsed fragments are sanitized and serialized as well-formed XHTML so they can
be used both by the in-app reader and by the EPUB writer.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from html import escape
from typing import Any
from urllib.parse import unquote, urlsplit

from bs4 import (
    BeautifulSoup,
    Comment,
    Declaration,
    Doctype,
    NavigableString,
    ProcessingInstruction,
    Tag,
)

ALLOWED_TAGS = {
    "p",
    "br",
    "hr",
    "em",
    "strong",
    "b",
    "i",
    "u",
    "s",
    "blockquote",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "ul",
    "ol",
    "li",
    "a",
    "img",
    "span",
    "div",
    "sup",
    "sub",
    "table",
    "thead",
    "tbody",
    "tfoot",
    "tr",
    "td",
    "th",
    "caption",
    "code",
    "pre",
    "q",
    "cite",
    "small",
    "big",
    "dl",
    "dt",
    "dd",
    "figure",
    "figcaption",
    "ruby",
    "rt",
    "rp",
    "mark",
    "del",
    "ins",
    "abbr",
    "details",
    "summary",
}
# Legacy tags AO3 still allows, written as their HTML5 equivalents.
RENAMED_TAGS = {
    "center": "div",
    "address": "div",
    "strike": "s",
    "tt": "code",
    "kbd": "code",
    "samp": "code",
}
VOID_TAGS = {"br", "hr", "img"}
DANGEROUS_TAGS = {
    "script",
    "style",
    "noscript",
    "template",
    "iframe",
    "frame",
    "frameset",
    "object",
    "embed",
    "applet",
    "form",
    "input",
    "button",
    "select",
    "textarea",
    "option",
    "link",
    "meta",
    "base",
    "svg",
    "math",
    "canvas",
    "video",
    "audio",
    "source",
    "track",
    "map",
    "area",
}
AO3_WORK_RE = re.compile(r"^https?://(?:www\.)?archiveofourown\.org/works/\d+", re.I)
XML_INVALID_RE = re.compile("[^\u0009\u000a\u000d\u0020-\ud7ff\ue000-\ufffd\U00010000-\U0010ffff]")


def xml_safe(value: str) -> str:
    """Remove characters that are not allowed in XML 1.0 text or attributes."""
    return XML_INVALID_RE.sub("", value)


@dataclass
class Ao3Chapter:
    title: str
    html: str


@dataclass
class Ao3Book:
    title: str
    authors: list[str] = field(default_factory=list)
    language: str | None = None
    language_name: str | None = None
    source: str | None = None
    summary: str | None = None
    intro_html: str = ""
    chapters: list[Ao3Chapter] = field(default_factory=list)
    rating: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    categories: list[str] = field(default_factory=list)
    fandoms: list[str] = field(default_factory=list)
    relationships: list[str] = field(default_factory=list)
    characters: list[str] = field(default_factory=list)
    additional_tags: list[str] = field(default_factory=list)
    series: str | None = None
    series_index: int | None = None
    published: str | None = None
    updated: str | None = None
    words: int | None = None
    profile: str = "ao3"

    @property
    def subjects(self) -> list[str]:
        seen: list[str] = []
        for item in [*self.fandoms, *self.additional_tags, *self.relationships, *self.characters]:
            if item and item not in seen:
                seen.append(item)
        return seen

    def metadata_dict(self) -> dict[str, Any]:
        return {
            "title": self.title,
            "authors": self.authors,
            "language": self.language,
            "source": self.source,
            "rating": self.rating,
            "warnings": self.warnings,
            "categories": self.categories,
            "fandoms": self.fandoms,
            "relationships": self.relationships,
            "characters": self.characters,
            "additional_tags": self.additional_tags,
            "series": self.series,
            "series_index": self.series_index,
            "published": self.published,
            "updated": self.updated,
            "words": self.words,
        }


def clean_text(value: str | None) -> str | None:
    if value is None:
        return None
    text = re.sub(r"\s+", " ", value).strip()
    return text or None


def _norm_label(text: str) -> str:
    text = (clean_text(text) or "").lower()
    text = text[:-1] if text.endswith(":") else text
    text = text[:-1] if text.endswith("s") else text
    return text


def _plain_text(node: Any) -> str | None:
    if node is None:
        return None
    if isinstance(node, NavigableString):
        return clean_text(str(node))
    if not isinstance(node, Tag):
        return None
    parts: list[str] = []

    def walk(current: Any) -> None:
        if isinstance(current, NavigableString):
            parts.append(str(current))
        elif isinstance(current, Tag):
            if current.name in {"br", "p"}:
                parts.append(" ")
            for child in current.children:
                walk(child)
            if current.name == "p":
                parts.append(" ")

    walk(node)
    return clean_text("".join(parts))


def _items_from_dds(dds: list[Tag] | None) -> list[str]:
    out: list[str] = []
    for dd in dds or []:
        links = dd.find_all("a")
        if links:
            for link in links:
                name = clean_text(link.get_text(" ", strip=True))
                if name and name not in out:
                    out.append(name)
        else:
            for part in dd.get_text(" ", strip=True).split(","):
                name = clean_text(part)
                if name and name not in out:
                    out.append(name)
    return out


def _first_item(items: list[str] | None) -> str | None:
    return items[0] if items else None


def _stat(text: str | None, label: str, pattern: str) -> str | None:
    if not text:
        return None
    match = re.search(rf"{label}:?\s*({pattern})", text, re.I)
    return match.group(1) if match else None


def _url_scheme(value: str) -> str:
    try:
        return urlsplit(value).scheme.lower()
    except ValueError:
        return ""


def _safe_href(href: str, *, external_new_tab: bool = False) -> str | None:
    value = (href or "").strip()
    if not value:
        return None
    if value.startswith("#") and len(value) > 1:
        return value
    candidate = f"https:{value}" if value.startswith("//") else value
    scheme = _url_scheme(candidate)
    if scheme in {"http", "https", "mailto"}:
        return candidate
    return None


def _safe_image_src(src: str) -> str | None:
    value = (src or "").strip()
    if not value:
        return None
    lower = value.lower()
    if lower.startswith("data:image/"):
        return value
    candidate = f"https:{value}" if value.startswith("//") else value
    scheme = _url_scheme(candidate)
    if scheme in {"http", "https"}:
        return candidate
    return None


def _sanitize_node(node: Any, *, external_new_tab: bool = False) -> None:
    if isinstance(node, Comment):
        node.extract()
        return
    if not isinstance(node, Tag):
        return
    name = (node.name or "").lower()
    if name in DANGEROUS_TAGS:
        node.decompose()
        return
    if name in RENAMED_TAGS:
        node.name = name = RENAMED_TAGS[name]
    elif name == "summary" and (node.parent is None or node.parent.name != "details"):
        node.name = name = "div"
    if name not in ALLOWED_TAGS:
        children = list(node.children)
        node.unwrap()
        for child in children:
            _sanitize_node(child, external_new_tab=external_new_tab)
        return

    attrs: dict[str, str] = {}
    for key, value in list(node.attrs.items()):
        key = key.lower()
        if isinstance(value, list):
            value = " ".join(str(item) for item in value)
        value = str(value)
        if key == "id":
            value = value.strip()
            if value:
                attrs["id"] = value
        elif name == "a" and key == "name" and value.strip():
            # The old spelling of an anchor: footnote links point at it.
            attrs.setdefault("id", value.strip())
        elif key in {"lang", "dir", "title"}:
            attrs[key] = value
        elif name == "a" and key == "href":
            href = _safe_href(value, external_new_tab=external_new_tab)
            if href:
                attrs["href"] = href
                if external_new_tab and href.lower().startswith(("http://", "https://")):
                    attrs["target"] = "_blank"
                    attrs["rel"] = "noopener noreferrer"
        elif name == "img" and key in {"src", "alt"}:
            if key == "src":
                src = _safe_image_src(value)
                if src:
                    attrs["src"] = src
            else:
                attrs["alt"] = value
        elif name in {"td", "th"} and key in {"colspan", "rowspan"} and value.isdigit():
            attrs[key] = value
    if name == "img" and "src" not in attrs:
        node.decompose()
        return
    node.attrs = attrs
    for child in list(node.children):
        _sanitize_node(child, external_new_tab=external_new_tab)


def serialize_soup(soup: BeautifulSoup) -> str:
    """Serialize the children of a BeautifulSoup tree as XHTML."""
    return "".join(_serialize_node(node) for node in soup.children)


def _serialize_node(node: Any) -> str:
    if isinstance(node, (Comment, Doctype, Declaration, ProcessingInstruction)):
        return ""
    if isinstance(node, NavigableString):
        return escape(xml_safe(str(node)), quote=False)
    if not isinstance(node, Tag):
        return ""
    name = node.name.lower()
    if name in DANGEROUS_TAGS or name not in ALLOWED_TAGS:
        return "".join(_serialize_node(child) for child in node.children)
    attrs = []
    for key, value in node.attrs.items():
        attrs.append(f' {key}="{escape(xml_safe(str(value)), quote=True)}"')
    attr_text = "".join(attrs)
    if name in VOID_TAGS:
        return f"<{name}{attr_text} />"
    inner = "".join(_serialize_node(child) for child in node.children)
    return f"<{name}{attr_text}>{inner}</{name}>"


def sanitize_html_fragment(html: str | Tag, *, external_new_tab: bool = False) -> str:
    """Return well-formed XHTML for a safe subset of HTML."""
    markup = html if isinstance(html, str) else str(html)
    soup = BeautifulSoup(markup, "html.parser")
    for node in list(soup.children):
        _sanitize_node(node, external_new_tab=external_new_tab)
    return serialize_soup(soup)


def _keep_meta(
    meta: Tag,
    out: list[str],
    *,
    on_quote: Any = None,
) -> None:
    """Keep an AO3 meta block's quotes and lists (Niman's ``_keepMeta``)."""
    children = [child for child in meta.children if isinstance(child, Tag)]
    for index, child in enumerate(children):
        next_tag = children[index + 1] if index + 1 < len(children) else None
        name = child.name.lower()
        if (
            name == "p"
            and not any(isinstance(grand, Tag) for grand in child.children)
            and next_tag is not None
            and next_tag.name.lower() == "blockquote"
        ):
            label = clean_text(child.get_text(" ", strip=True)) or ""
            if label:
                out.append(f"<p><strong>{escape(label)}</strong></p>")
            if on_quote:
                on_quote(label, next_tag)
        elif name in {"blockquote", "ul", "ol"}:
            out.append(str(child))
        elif name == "dl":
            classes = child.get("class") or []
            if "tags" not in classes and child.find("dd") is not None:
                out.append(str(child))
        elif name == "div" and not {"byline", "endnote-link"} & set(child.get("class") or []):
            # The work's end notes: AO3 nests them as div.meta > div#endnotes.
            if child.get("id"):
                out.append(f'<div id="{escape(str(child["id"]), quote=True)}"></div>')
            _keep_meta(child, out)


def _preface_tags(preface: Tag) -> dict[str, list[Tag]]:
    result: dict[str, list[Tag]] = {}
    tags_dl = preface.find("dl", class_="tags")
    if tags_dl is None:
        meta = preface.find("div", class_="meta")
        if meta is not None:
            tags_dl = meta.find("dl")
    if tags_dl is None:
        return result
    label: str | None = None
    for child in tags_dl.find_all(recursive=False):
        if child.name == "dt":
            label = _norm_label(child.get_text(" ", strip=True))
        elif child.name == "dd" and label:
            result.setdefault(label, []).append(child)
    return result


def _apply_tag_metadata(book: Ao3Book, tags: dict[str, list[Tag]]) -> None:
    book.rating = _items_from_dds(tags.get("rating"))
    book.warnings = _items_from_dds(tags.get("archive warning"))
    book.categories = _items_from_dds(tags.get("category") or tags.get("categories"))
    book.fandoms = _items_from_dds(tags.get("fandom"))
    book.relationships = _items_from_dds(tags.get("relationship"))
    book.characters = _items_from_dds(tags.get("character"))
    book.additional_tags = _items_from_dds(tags.get("additional tag"))

    language_items = _items_from_dds(tags.get("language"))
    book.language_name = _first_item(language_items)

    series_dd = (tags.get("serie") or [None])[0]
    if series_dd is not None:
        link = series_dd.find("a")
        linked = clean_text(link.get_text(" ", strip=True)) if link else None
        book.series = linked or clean_text(series_dd.get_text(" ", strip=True))
        match = re.search(r"Part\s+(\d+)", series_dd.get_text(" ", strip=True), re.I)
        if match:
            book.series_index = int(match.group(1))

    stats_text = _plain_text((tags.get("stat") or [None])[0])
    book.published = _stat(stats_text, "Published", r"\d{4}-\d{2}-\d{2}")
    book.updated = _stat(stats_text, "Completed", r"\d{4}-\d{2}-\d{2}") or _stat(
        stats_text, "Updated", r"\d{4}-\d{2}-\d{2}"
    )
    words_raw = _stat(stats_text, "Words", r"[\d,.]+")
    if words_raw:
        digits = words_raw.replace(",", "").replace(".", "")
        if digits.isdigit():
            book.words = int(digits)


def _parse_ao3_download(
    soup: BeautifulSoup,
    preface: Tag,
    chapters_div: Tag,
    source_match: re.Match | None,
    *,
    fallback_title: str = "",
    fallback_authors: list[str] | None = None,
    fallback_language: str | None = None,
    fallback_source: str | None = None,
    reader_links: bool = False,
) -> Ao3Book:
    title = (
        clean_text((preface.find("h1") or {}).get_text(" ", strip=True))
        if preface.find("h1")
        else None
    )
    if not title:
        message_b = preface.select_one("p.message b")
        title = clean_text(message_b.get_text(" ", strip=True)) if message_b else None
    title = title or fallback_title or "Untitled"

    authors: list[str] = []
    byline = preface.select_one(".byline")
    if byline is not None:
        linked = byline.select("a[rel~='author']")
        for link in linked:
            name = clean_text(link.get_text(" ", strip=True))
            if name and name not in authors:
                authors.append(name)
        if not authors:
            text = clean_text(byline.get_text(" ", strip=True)) or ""
            text = re.sub(r"^by\s+", "", text, flags=re.I).strip()
            if text:
                authors.append(text)
    if not authors and fallback_authors:
        authors = list(fallback_authors)

    tags = _preface_tags(preface)
    book = Ao3Book(
        title=title,
        authors=authors,
        source=(source_match.group(0) if source_match else None) or fallback_source,
        language=clean_text(soup.html.get("lang")) if soup.html else None,
        profile="ao3",
    )
    if not book.language:
        book.language = fallback_language
    _apply_tag_metadata(book, tags)

    intro_parts: list[str] = []
    summary_holder: list[str | None] = [None]

    def on_intro_quote(label: str, quote: Tag) -> None:
        if _norm_label(label) == "summary" and summary_holder[0] is None:
            summary_holder[0] = _plain_text(quote)

    meta_div = preface.find("div", class_="meta")
    if meta_div is not None:
        if meta_div.get("id"):
            intro_parts.append(f'<div id="{escape(str(meta_div["id"]), quote=True)}"></div>')
        _keep_meta(meta_div, intro_parts, on_quote=on_intro_quote)
    book.summary = summary_holder[0]
    book.intro_html = sanitize_html_fragment("\n".join(intro_parts), external_new_tab=reader_links)

    chapter_dicts: list[dict[str, Any]] = []
    current: dict[str, Any] | None = None
    before_first: list[str] = []
    for child in chapters_div.find_all(recursive=False):
        if not isinstance(child, Tag):
            continue
        classes = child.get("class") or []
        if "meta" not in classes:
            target = current["fragments"] if current is not None else before_first
            target.append(str(child))
            continue
        heading = child.find("h2", class_="heading")
        if heading is not None:
            chapter_title = (
                clean_text(heading.get_text(" ", strip=True)) or f"Chapter {len(chapter_dicts) + 1}"
            )
            fragments = before_first if not chapter_dicts else []
            current = {"title": chapter_title, "fragments": fragments}
            before_first = []
            chapter_dicts.append(current)
        target = current["fragments"] if current is not None else before_first
        if child.get("id"):
            target.append(f'<div id="{escape(str(child["id"]), quote=True)}"></div>')
        _keep_meta(child, target)

    afterword = soup.find(id="afterword")
    afterword_parts: list[str] = []
    if isinstance(afterword, Tag):
        for child in afterword.find_all(recursive=False):
            if isinstance(child, Tag) and "meta" in (child.get("class") or []):
                if child.get("id"):
                    afterword_parts.append(
                        f'<div id="{escape(str(child["id"]), quote=True)}"></div>'
                    )
                _keep_meta(child, afterword_parts)

    if not chapter_dicts:
        chapter_title = book.title
        chapter_dicts.append(
            {"title": chapter_title, "fragments": [*before_first, *afterword_parts]}
        )
    elif afterword_parts:
        chapter_dicts[-1]["fragments"].extend(afterword_parts)

    for item in chapter_dicts:
        html = sanitize_html_fragment("\n".join(item["fragments"]), external_new_tab=reader_links)
        book.chapters.append(Ao3Chapter(title=item["title"], html=html))
    return book


def _parse_work_page_fallback(
    soup: BeautifulSoup,
    *,
    fallback_title: str = "",
    fallback_authors: list[str] | None = None,
    fallback_language: str | None = None,
    fallback_source: str | None = None,
    reader_links: bool = False,
) -> Ao3Book:
    title_node = soup.select_one("h2.title.heading")
    title = clean_text(title_node.get_text(" ", strip=True)) if title_node else None
    if not title:
        h1 = soup.find("h1")
        title = clean_text(h1.get_text(" ", strip=True)) if h1 else None
    if not title and soup.title:
        title = clean_text(
            re.sub(
                r"\s*[-|]\s*Archive of Our Own.*$",
                "",
                soup.title.get_text(" ", strip=True),
                flags=re.I,
            )
        )
    title = title or fallback_title or "Untitled"

    authors: list[str] = []
    byline = soup.select_one("h3.byline.heading")
    if byline is not None:
        for anchor in byline.select("a[rel~='author']") or byline.select("a"):
            name = clean_text(anchor.get_text(" ", strip=True))
            if name and name not in authors:
                authors.append(name)
    if not authors and fallback_authors:
        authors = list(fallback_authors)

    book = Ao3Book(
        title=title,
        authors=authors,
        source=fallback_source,
        language=(clean_text(soup.html.get("lang")) if soup.html else None) or fallback_language,
        profile="work_page",
    )
    meta_dl = soup.select_one("dl.work.meta.group")
    if meta_dl is not None:

        def meta_items(kind: str) -> list[str]:
            out: list[str] = []
            for dd in meta_dl.select(f"dd.{kind}.tags"):
                for anchor in dd.select("a.tag") or dd.select("a"):
                    name = clean_text(anchor.get_text(" ", strip=True))
                    if name and name not in out:
                        out.append(name)
            return out

        rating = meta_items("rating")
        book.rating = rating[:1]
        book.warnings = meta_items("warning")
        book.categories = meta_items("category")
        book.fandoms = meta_items("fandom")
        book.characters = meta_items("character")
        book.relationships = meta_items("relationship")
        book.additional_tags = meta_items("freeform")
        lang_dd = meta_dl.find("dd", class_="language")
        if lang_dd is not None:
            book.language_name = clean_text(lang_dd.get_text(" ", strip=True))
            book.language = clean_text(lang_dd.get("lang")) or book.language
        stats_dl = meta_dl.select_one("dd.stats dl.stats") or soup.select_one("dl.stats")
        if stats_dl is not None:
            stats: dict[str, str] = {}
            for dt in stats_dl.find_all("dt"):
                classes = dt.get("class") or []
                dd = dt.find_next_sibling("dd")
                if classes and dd is not None:
                    stats[classes[0]] = clean_text(dd.get_text(" ", strip=True)) or ""
            book.published = stats.get("published") or None
            book.updated = stats.get("updated") or stats.get("status") or book.published
            words = (stats.get("words") or "").replace(",", "")
            if words.isdigit():
                book.words = int(words)

    summary_node = soup.select_one("div.summary blockquote")
    if summary_node is not None:
        book.summary = _plain_text(summary_node)
        book.intro_html = sanitize_html_fragment(
            f"<p><strong>Summary</strong></p>{summary_node}",
            external_new_tab=reader_links,
        )

    chapter_nodes = soup.select("#chapters div.chapter:not(.preface)")
    if chapter_nodes:
        for index, node in enumerate(chapter_nodes):
            heading = node.select_one("h3.title, h2.heading, h3.heading")
            chapter_title = clean_text(heading.get_text(" ", strip=True)) if heading else None
            default_title = book.title if len(chapter_nodes) == 1 else f"Chapter {index + 1}"
            chapter_title = chapter_title or default_title
            body_parts = []
            if node.get("id"):
                body_parts.append(f'<div id="{escape(str(node["id"]), quote=True)}"></div>')
            for content in node.select("div.userstuff") or [node]:
                body_parts.append(str(content))
            html = sanitize_html_fragment("\n".join(body_parts), external_new_tab=reader_links)
            book.chapters.append(Ao3Chapter(title=chapter_title, html=html))
    if not book.chapters:
        container = soup.select_one("#chapters") or soup.select_one("#workskin")
        if container is None:
            container = soup.body or soup
        book.chapters.append(
            Ao3Chapter(
                title=book.title,
                html=sanitize_html_fragment(str(container), external_new_tab=reader_links),
            )
        )
    return book


def parse_ao3_html(
    html: str,
    *,
    fallback_title: str = "",
    fallback_authors: list[str] | None = None,
    fallback_language: str | None = None,
    fallback_source: str | None = None,
    work_id: int | None = None,
    reader_links: bool = False,
) -> Ao3Book:
    """Parse an AO3 HTML download (or a full work page fallback) into a book."""
    soup = BeautifulSoup(html, "lxml")
    preface = soup.find(id="preface")
    chapters_div = soup.find(id="chapters")
    source_match: re.Match | None = None
    if isinstance(preface, Tag):
        for link in preface.select("p.message a[href]"):
            match = AO3_WORK_RE.match((link.get("href") or "").strip())
            if match:
                source_match = match
                break
    if work_id and not source_match and isinstance(preface, Tag) and isinstance(chapters_div, Tag):
        # AO3 downloads always name the work, but tolerate a missing message link.
        source_match = AO3_WORK_RE.match(f"https://archiveofourown.org/works/{work_id}")
    if isinstance(preface, Tag) and isinstance(chapters_div, Tag):
        book = _parse_ao3_download(
            soup,
            preface,
            chapters_div,
            source_match,
            fallback_title=fallback_title,
            fallback_authors=fallback_authors,
            fallback_language=fallback_language,
            fallback_source=fallback_source
            or (f"https://archiveofourown.org/works/{work_id}" if work_id else None),
            reader_links=reader_links,
        )
        if book.chapters:
            return book
    return _parse_work_page_fallback(
        soup,
        fallback_title=fallback_title,
        fallback_authors=fallback_authors,
        fallback_language=fallback_language,
        fallback_source=fallback_source
        or (f"https://archiveofourown.org/works/{work_id}" if work_id else None),
        reader_links=reader_links,
    )


def anchor_ids(html: str) -> set[str]:
    soup = BeautifulSoup(html, "lxml")
    return {str(tag.get("id")) for tag in soup.find_all(id=True)}


def find_anchor_chapter(book: Ao3Book, anchor: str) -> int | None:
    target = unquote(anchor)
    for index, chapter in enumerate(book.chapters):
        if target in anchor_ids(chapter.html):
            return index
    return None
