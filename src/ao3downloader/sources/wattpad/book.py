"""Wattpad assembled story HTML builder and shared book-model parser."""

from __future__ import annotations

import json
from html import escape

from bs4 import BeautifulSoup, Tag

from ...ao3.book import Ao3Book, Ao3Chapter, clean_text, sanitize_html_fragment


def _esc(value: object) -> str:
    return escape(str(value or ""), quote=True)


def build_assembled_html(work: dict, chapters: list[dict]) -> str:
    """Build the stored HTML file for a downloaded Wattpad story."""
    title = work.get("title") or f"Work {work.get('id', '')}"
    authors = work.get("authors") or []
    fandoms = work.get("fandoms") or []
    summary = work.get("summary") or ""
    cover = work.get("cover") or ""
    metadata = {
        key: work.get(key)
        for key in (
            "source",
            "id",
            "title",
            "authors",
            "fandoms",
            "rating",
            "language",
            "language_code",
            "word_count",
            "chapters_current",
            "chapters_total",
            "complete",
            "summary",
            "published_at",
            "updated_at",
            "source_updated_at",
            "url",
            "source_meta",
        )
    }
    metadata["cover"] = cover
    metadata["tags"] = work.get("additional_tags") or []
    metadata_json = json.dumps(metadata, ensure_ascii=False).replace("</", "<\\/")
    preface_rows = [
        ("Categories", ", ".join(fandoms)),
        ("Tags", ", ".join(work.get("additional_tags") or [])),
        ("Language", work.get("language") or ""),
        ("Published", work.get("published_at") or ""),
        ("Updated", work.get("updated_at") or ""),
        ("Words", f"{work.get('word_count'):,}" if work.get("word_count") is not None else ""),
    ]
    dl = "\n".join(
        f"<dt>{_esc(label)}</dt><dd>{_esc(value)}</dd>" for label, value in preface_rows if value
    )
    summary_html = f"<p>{_esc(summary)}</p>" if summary else ""
    cover_html = (
        f'<p class="wattpad-cover"><img src="{_esc(cover)}" alt="{_esc(title)} cover" /></p>'
        if cover
        else ""
    )
    chapters_html: list[str] = []
    for index, chapter in enumerate(chapters, start=1):
        chapter_title = chapter.get("title") or f"Chapter {index}"
        body = sanitize_html_fragment(chapter.get("html") or "")
        chapters_html.append(
            f'<section class="wattpad-chapter" id="chapter-{index}" data-index="{index}">\n'
            f'<h2 class="wattpad-chapter-title">{_esc(chapter_title)}</h2>\n'
            f'<div class="wattpad-chapter-body">\n{body}\n</div>\n'
            "</section>"
        )
    return (
        "<!DOCTYPE html>\n"
        '<html lang="en">\n<head>\n<meta charset="utf-8" />\n'
        f"<title>{_esc(title)}</title>\n"
        f'<script type="application/json" id="wattpad-work-data">{metadata_json}</script>\n'
        "</head>\n<body>\n"
        f'<article id="wattpad-work" data-source="wattpad" data-work-id="{_esc(work.get("id", ""))}">\n'
        '<header id="wattpad-preface">\n'
        f'<h1 id="wattpad-title">{_esc(title)}</h1>\n'
        f'<p class="wattpad-authors">by {_esc(", ".join(authors) or "Anonymous")}</p>\n'
        f'<dl class="wattpad-metadata">{dl}</dl>\n'
        f'<div class="wattpad-summary">{summary_html}</div>\n'
        f"{cover_html}\n"
        "</header>\n"
        '<div id="wattpad-chapters">\n'
        + "\n".join(chapters_html)
        + "\n</div>\n</article>\n</body>\n</html>\n"
    )


def _load_metadata(soup: BeautifulSoup) -> dict:
    node = soup.find("script", id="wattpad-work-data")
    if node is not None:
        raw = node.string or node.get_text() or ""
        try:
            data = json.loads(raw)
            if isinstance(data, dict):
                return data
        except (TypeError, ValueError):
            pass
    return {}


def parse_wattpad_html(
    html: str,
    *,
    fallback_title: str = "",
    fallback_authors: list[str] | None = None,
    fallback_language: str | None = None,
    fallback_source: str | None = None,
    work_id: int | None = None,
    reader_links: bool = False,
) -> Ao3Book:
    """Parse a stored Wattpad assembled HTML file into the shared book model."""
    soup = BeautifulSoup(html, "lxml")
    data = _load_metadata(soup)

    title_node = soup.select_one("#wattpad-title")
    title = (
        (clean_text(str(data.get("title") or "")) or None)
        or (clean_text(title_node.get_text(" ", strip=True)) if title_node else None)
        or fallback_title
        or "Untitled"
    )
    authors = [str(a) for a in (data.get("authors") or []) if str(a).strip()]
    if not authors:
        authors_node = soup.select_one(".wattpad-authors")
        if authors_node is not None:
            raw = clean_text(authors_node.get_text(" ", strip=True)) or ""
            if raw.lower().startswith("by "):
                raw = raw[3:]
            if raw:
                authors = [raw]
    if not authors and fallback_authors:
        authors = list(fallback_authors)

    language = data.get("language") or None
    language_code = data.get("language_code") or fallback_language or "en"
    summary = clean_text(str(data.get("summary"))) if data.get("summary") else None
    source = (
        data.get("url")
        or fallback_source
        or (f"https://www.wattpad.com/story/{work_id}" if work_id else None)
    )
    cover = data.get("cover") or ""
    intro_parts: list[str] = []
    if summary:
        intro_parts.append(f"<p><strong>Summary</strong></p><p>{escape(summary)}</p>")
    if cover:
        intro_parts.append(
            f'<p class="wattpad-cover"><img src="{escape(cover)}" alt="{escape(title)} cover" /></p>'
        )
    if not intro_parts:
        cover_node = soup.select_one(".wattpad-cover img")
        if isinstance(cover_node, Tag) and cover_node.get("src"):
            intro_parts.append(
                f'<p class="wattpad-cover"><img src="{escape(str(cover_node.get("src")))}" '
                f'alt="{escape(title)} cover" /></p>'
            )

    book = Ao3Book(
        title=title,
        authors=authors,
        language=language_code,
        language_name=language,
        source=source,
        summary=summary,
        intro_html=sanitize_html_fragment("\n".join(intro_parts), external_new_tab=reader_links),
        rating=[str(data["rating"])] if data.get("rating") else [],
        warnings=[],
        categories=[],
        fandoms=[str(item) for item in (data.get("fandoms") or []) if str(item).strip()],
        relationships=[],
        characters=[],
        additional_tags=[str(item) for item in (data.get("tags") or []) if str(item).strip()],
        published=data.get("published_at"),
        updated=data.get("updated_at"),
        words=data.get("word_count") if isinstance(data.get("word_count"), int) else None,
        profile="wattpad",
    )
    chapters_nodes = soup.select("#wattpad-chapters section.wattpad-chapter")
    if not chapters_nodes:
        chapters_nodes = soup.select("section.wattpad-chapter")
    for index, node in enumerate(chapters_nodes, start=1):
        heading = node.select_one(".wattpad-chapter-title, h2, h3")
        chapter_title = (clean_text(heading.get_text(" ", strip=True)) if heading else None) or (
            book.title if len(chapters_nodes) == 1 else f"Chapter {index}"
        )
        body_node = node.select_one(".wattpad-chapter-body")
        if body_node is not None:
            body_html = "".join(str(child) for child in body_node.contents)
        else:
            body_html = "".join(str(child) for child in node.contents)
        book.chapters.append(
            Ao3Chapter(
                title=chapter_title,
                html=sanitize_html_fragment(body_html, external_new_tab=reader_links),
            )
        )
    return book
