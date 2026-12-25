"""FanFiction.Net story HTML -> shared book model and assembled library HTML.

The FFN client stores a single self-contained HTML file per story (metadata
plus every fetched chapter). This module builds that file and parses it into
the same ``Ao3Book`` model used by the reader and EPUB writer, so neither the
reader nor EPUB conversion ever needs to re-fetch chapters from FFN.
"""

from __future__ import annotations

import json
from html import escape

from bs4 import BeautifulSoup, Tag

from ...ao3.book import Ao3Book, Ao3Chapter, clean_text, sanitize_html_fragment


def _esc(value: object) -> str:
    return escape(str(value or ""), quote=True)


def build_assembled_html(work: dict, chapters: list[dict]) -> str:
    """Build the stored HTML file for a downloaded FFN story."""
    title = work.get("title") or f"Work {work.get('id', '')}"
    authors = work.get("authors") or []
    fandoms = work.get("fandoms") or []
    genres = work.get("genres") or []
    summary = work.get("summary") or ""
    metadata = {
        **{
            k: work.get(k)
            for k in (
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
        },
        "genres": genres,
        "characters": work.get("characters") or [],
        "relationships": work.get("relationships") or [],
    }
    metadata_json = json.dumps(metadata, ensure_ascii=False).replace("</", "<\\/")
    preface_rows = [
        ("Fandoms", ", ".join(fandoms)),
        ("Rating", work.get("rating") or ""),
        ("Genres", ", ".join(genres)),
        ("Language", work.get("language") or ""),
        ("Published", work.get("published_at") or ""),
        ("Updated", work.get("updated_at") or ""),
        ("Words", f"{work.get('word_count'):,}" if work.get("word_count") is not None else ""),
    ]
    dl = "\n".join(
        f"<dt>{_esc(label)}</dt><dd>{_esc(value)}</dd>" for label, value in preface_rows if value
    )
    summary_html = f"<p>{_esc(summary)}</p>" if summary else ""
    chapters_html: list[str] = []
    for index, chapter in enumerate(chapters, start=1):
        chapter_title = chapter.get("title") or f"Chapter {index}"
        body = sanitize_html_fragment(chapter.get("html") or "")
        chapters_html.append(
            f'<section class="ffn-chapter" id="chapter-{index}" data-index="{index}">\n'
            f'<h2 class="ffn-chapter-title">{_esc(chapter_title)}</h2>\n'
            f'<div class="ffn-chapter-body">\n{body}\n</div>\n'
            "</section>"
        )
    return (
        "<!DOCTYPE html>\n"
        '<html lang="en">\n<head>\n<meta charset="utf-8" />\n'
        f"<title>{_esc(title)}</title>\n"
        f'<script type="application/json" id="ffn-work-data">{metadata_json}</script>\n'
        "</head>\n<body>\n"
        f'<article id="ffn-work" data-source="ffn" data-work-id="{_esc(work.get("id", ""))}">\n'
        '<header id="ffn-preface">\n'
        f'<h1 id="ffn-title">{_esc(title)}</h1>\n'
        f'<p class="ffn-authors">by {_esc(", ".join(authors) or "Anonymous")}</p>\n'
        f'<dl class="ffn-metadata">{dl}</dl>\n'
        f'<div class="ffn-summary">{summary_html}</div>\n'
        "</header>\n"
        '<div id="ffn-chapters">\n'
        + "\n".join(chapters_html)
        + "\n</div>\n</article>\n</body>\n</html>\n"
    )


def _load_metadata(soup: BeautifulSoup) -> dict:
    node = soup.find("script", id="ffn-work-data")
    if node is not None:
        raw = node.string or node.get_text() or ""
        try:
            data = json.loads(raw)
            if isinstance(data, dict):
                return data
        except (TypeError, ValueError):
            pass
    return {}


def parse_ffn_html(
    html: str,
    *,
    fallback_title: str = "",
    fallback_authors: list[str] | None = None,
    fallback_language: str | None = None,
    fallback_source: str | None = None,
    work_id: int | None = None,
    reader_links: bool = False,
) -> Ao3Book:
    """Parse a stored FFN assembled HTML file into the shared book model."""
    soup = BeautifulSoup(html, "lxml")
    data = _load_metadata(soup)

    title_node = soup.select_one("#ffn-title")
    title = (
        (clean_text(str(data.get("title") or "")) or None)
        or (clean_text(title_node.get_text(" ", strip=True)) if title_node else None)
        or fallback_title
        or "Untitled"
    )
    authors = [str(a) for a in (data.get("authors") or []) if str(a).strip()]
    if not authors:
        authors_node = soup.select_one(".ffn-authors")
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
        or (f"https://www.fanfiction.net/s/{work_id}/1/" if work_id else None)
    )

    book = Ao3Book(
        title=title,
        authors=authors,
        language=language_code,
        language_name=language,
        source=source,
        summary=summary,
        intro_html=sanitize_html_fragment(
            f"<p><strong>Summary</strong></p><p>{escape(summary)}</p>" if summary else "",
            external_new_tab=reader_links,
        ),
        rating=[str(data["rating"])] if data.get("rating") else [],
        warnings=[],
        categories=[],
        fandoms=[str(item) for item in (data.get("fandoms") or []) if str(item).strip()],
        relationships=[
            str(item) for item in (data.get("relationships") or []) if str(item).strip()
        ],
        characters=[str(item) for item in (data.get("characters") or []) if str(item).strip()],
        additional_tags=[str(item) for item in (data.get("genres") or []) if str(item).strip()],
        published=data.get("published_at"),
        updated=data.get("updated_at"),
        words=data.get("word_count") if isinstance(data.get("word_count"), int) else None,
        profile="ffn",
    )
    # Fallback metadata from the readable preface when the JSON block is absent.
    if not book.fandoms:
        for node in soup.select(".ffn-fandom"):
            name = clean_text(node.get_text(" ", strip=True))
            if name and name not in book.fandoms:
                book.fandoms.append(name)

    chapters_nodes = soup.select("#ffn-chapters section.ffn-chapter")
    if not chapters_nodes:
        chapters_nodes = soup.select("section.ffn-chapter")
    for index, node in enumerate(chapters_nodes, start=1):
        heading = node.select_one(".ffn-chapter-title, h2, h3")
        chapter_title = (clean_text(heading.get_text(" ", strip=True)) if heading else None) or (
            book.title if len(chapters_nodes) == 1 else f"Chapter {index}"
        )
        body_node = node.select_one(".ffn-chapter-body")
        body_html = str(body_node) if isinstance(body_node, Tag) else str(node)
        if body_node is not None:
            body_html = "".join(str(child) for child in body_node.contents)
        book.chapters.append(
            Ao3Chapter(
                title=chapter_title,
                html=sanitize_html_fragment(body_html, external_new_tab=reader_links),
            )
        )
    if not book.chapters:
        story = soup.find(id="storytext")
        if isinstance(story, Tag):
            book.chapters.append(
                Ao3Chapter(
                    title=book.title,
                    html=sanitize_html_fragment(
                        "".join(str(child) for child in story.contents),
                        external_new_tab=reader_links,
                    ),
                )
            )
    return book
