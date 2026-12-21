"""HTML parsers for FanFiction.Net search, story, and chapter pages."""

from __future__ import annotations

import re
from datetime import UTC, datetime
from html import unescape
from urllib.parse import urljoin

from bs4 import BeautifulSoup, Tag

from ...ao3.errors import LoginRequiredError, WorkNotFoundError
from .filters import (
    FFN_BASE_URL,
    FFN_CATEGORY_SECTIONS,
    category_id_from_html,
    language_code_for_name,
    normalize_rating,
)

__all__ = [
    "category_id_from_html",
    "extract_storytext_html",
    "parse_category_catalog",
    "parse_chapter_page",
    "parse_search_page",
    "parse_story_page",
]


def collapse(text: str | None) -> str:
    return re.sub(r"\s+", " ", (text or "")).strip()


_FFN_MAIN_CATEGORIES = {
    "201": "Anime/Manga",
    "202": "Books",
    "203": "Cartoons",
    "204": "Comics",
    "205": "Movies",
    "207": "Plays/Musicals",
    "208": "TV Shows",
    "209": "Games",
    "211": "Misc",
}
_OPTION_RE = re.compile(r"<option\b([^>]*)>([^<]*)", re.I)
_OPTION_VALUE_RE = re.compile(r"\bvalue\s*=\s*['\"]?(\d+)", re.I)
_MAIN_SELECT_RE = re.compile(
    r"<select\b[^>]*\bid\s*=\s*['\"]?pcategoryid['\"]?[^>]*>(.*?)</select>",
    re.I | re.S,
)
_CATEGORY_SELECT_RE = re.compile(
    r"<div\b[^>]*\bid\s*=\s*['\"]?cat_(\d+)['\"]?[^>]*>(.*?)</select>",
    re.I | re.S,
)


def _catalog_options(fragment: str) -> list[tuple[str, str]]:
    options: list[tuple[str, str]] = []
    for attrs, label in _OPTION_RE.findall(fragment or ""):
        value_match = _OPTION_VALUE_RE.search(attrs)
        if not value_match:
            continue
        value = value_match.group(1)
        name = collapse(unescape(label))
        if value == "0" or not name or name.startswith("--"):
            continue
        options.append((value, name))
    return options


def parse_category_catalog(html: str) -> list[dict]:
    """Parse FanFiction.Net's category picker into ``{id, name, section}`` entries."""
    main_names = dict(_FFN_MAIN_CATEGORIES)
    main_match = _MAIN_SELECT_RE.search(html or "")
    if main_match:
        for value, name in _catalog_options(main_match.group(1)):
            main_names[value] = name
    categories: list[dict] = []
    seen: set[str] = set()
    for section_id, block in _CATEGORY_SELECT_RE.findall(html or ""):
        section = main_names.get(section_id, "")
        for value, name in _catalog_options(block):
            if value in seen:
                continue
            seen.add(value)
            categories.append({"id": value, "name": name, "section": section})
    return categories


def text_of(node: Tag | None) -> str:
    if node is None:
        return ""
    return collapse(node.get_text(" ", strip=True))


def _to_int(value: str | None) -> int | None:
    if not value:
        return None
    cleaned = re.sub(r"[^\d]", "", value)
    return int(cleaned) if cleaned else None


def _iso_from_ts(value: int | None) -> str | None:
    if value is None:
        return None
    try:
        return datetime.fromtimestamp(int(value), UTC).date().isoformat()
    except (OverflowError, OSError, ValueError):
        return None


def _parse_total(text: str) -> int:
    found = re.search(r"([\d,]+)\s+found\b", text, re.I)
    if found:
        return int(found.group(1).replace(",", ""))
    compact = re.search(r"([\d,.]+)\s*([KM])?\s*\|\s*Page\b", text, re.I)
    if compact:
        raw = compact.group(1).replace(",", "")
        try:
            number = float(raw)
        except ValueError:
            return 0
        suffix = (compact.group(2) or "").upper()
        if suffix == "K":
            number *= 1000
        elif suffix == "M":
            number *= 1_000_000
        return int(number)
    return 0


def _parse_genres(value: str) -> list[str]:
    segment = (value or "").strip()
    if not segment:
        return []
    from .filters import _GENRE_BY_ID, _GENRE_BY_NAME

    # Known genre names can contain a slash (Hurt/Comfort); split carefully.
    parts = [part.strip() for part in segment.split("/") if part.strip()]
    result: list[str] = []
    index = 0
    while index < len(parts):
        part = parts[index]
        if (
            part.lower() == "hurt"
            and index + 1 < len(parts)
            and parts[index + 1].lower() == "comfort"
        ):
            name = "Hurt/Comfort"
            result.append(name)
            index += 2
            continue
        if part.lower() == "sci" and index + 1 < len(parts) and parts[index + 1].lower() == "fi":
            result.append("Sci-Fi")
            index += 2
            continue
        if part in _GENRE_BY_ID:
            result.append(_GENRE_BY_ID[part])
        else:
            item = _GENRE_BY_NAME.get(part.lower())
            result.append(item["name"] if item else part)
        index += 1
    return result


def _segment_is_genres(segment: str) -> bool:
    from .filters import _GENRE_BY_ID, _GENRE_BY_NAME

    if "/" in segment:
        return True
    text = segment.strip()
    return text in _GENRE_BY_ID or text.lower() in _GENRE_BY_NAME


def parse_characters(value: str) -> tuple[list[str], list[str]]:
    """Return ``(characters, relationships)`` from an FF.net character line."""
    text = collapse(value)
    if not text:
        return [], []
    characters: list[str] = []
    relationships: list[str] = []

    def add_relationship(names: list[str]) -> None:
        names = [name.strip() for name in names if name and name.strip()]
        if len(names) < 2:
            return
        value_text = "/".join(names)
        if value_text not in relationships:
            relationships.append(value_text)

    for bracket in re.findall(r"\[([^\]]+)\]", text):
        add_relationship(bracket.split(","))
    remaining = re.sub(r"\[[^\]]+\]", ",", text)
    for part in remaining.split(","):
        name = part.strip()
        if not name:
            continue
        if "/" in name and not name.lower().startswith(("http://", "https://")):
            pieces = [piece.strip() for piece in name.split("/") if piece.strip()]
            if len(pieces) >= 2:
                add_relationship(pieces)
                continue
        if name not in characters:
            characters.append(name)
    return characters, relationships


def _extract_timestamps(meta_node: Tag) -> tuple[int | None, int | None]:
    raw = str(meta_node)
    updated_match = re.search(
        r"Updated:\s*<span[^>]*data-xutime\s*=\s*['\"](\d+)", raw, re.I | re.S
    )
    published_match = re.search(
        r"Published:\s*<span[^>]*data-xutime\s*=\s*['\"](\d+)", raw, re.I | re.S
    )
    updated = int(updated_match.group(1)) if updated_match else None
    published = int(published_match.group(1)) if published_match else None
    if updated is None and published is None:
        values = []
        for span in meta_node.select("span[data-xutime]"):
            value = str(span.get("data-xutime") or "").strip()
            if value.isdigit():
                values.append(int(value))
        if len(values) == 1:
            published = updated = values[0]
        elif len(values) >= 2:
            published = min(values)
            updated = max(values)
    if published is None:
        published = updated
    if updated is None:
        updated = published
    return updated, published


def _parse_meta_node(meta_node: Tag | None) -> dict:
    if meta_node is None:
        return {
            "rating": None,
            "language": None,
            "genres": [],
            "characters": [],
            "relationships": [],
            "chapters": None,
            "words": None,
            "reviews": None,
            "favorites": None,
            "follows": None,
            "complete": None,
            "updated_ts": None,
            "published_ts": None,
            "fandom_text": None,
        }
    meta_text = collapse(meta_node.get_text(" ", strip=True))
    updated_ts, published_ts = _extract_timestamps(meta_node)
    segments = [part.strip() for part in meta_text.split(" - ") if part.strip()]

    rating = None
    language = None
    genres: list[str] = []
    characters: list[str] = []
    relationships: list[str] = []
    chapters = None
    words = None
    reviews = None
    favorites = None
    follows = None
    complete: bool | None = None
    fandom_text = None

    language_seen = False
    after_published = False
    for segment in segments:
        lower = segment.lower()
        if lower.startswith("rated:"):
            rating_text = re.sub(r"^rated:\s*", "", segment, flags=re.I).strip()
            rating_text = re.sub(r"^fiction\s*", "", rating_text, flags=re.I).strip()
            token = rating_text.split()[0] if rating_text.split() else ""
            rating = normalize_rating(token) or normalize_rating(rating_text) or token or None
            continue
        if " - rated:" in f" - {lower}" and fandom_text is None:
            pass
        if lower.startswith("chapters:"):
            chapters = _to_int(segment.split(":", 1)[1])
            continue
        if lower.startswith("words:"):
            words = _to_int(segment.split(":", 1)[1])
            continue
        if lower.startswith("reviews:"):
            reviews = _to_int(segment.split(":", 1)[1])
            continue
        if lower.startswith(("favs:", "favorites:", "favourites:")):
            favorites = _to_int(segment.split(":", 1)[1])
            continue
        if lower.startswith("follows:"):
            follows = _to_int(segment.split(":", 1)[1])
            continue
        if lower.startswith("published:"):
            after_published = True
            continue
        if lower.startswith("updated:"):
            continue
        if lower.startswith("id:") or lower.startswith("status:"):
            if "complete" in lower and "in-progress" not in lower and "in progress" not in lower:
                complete = True
            elif "in-progress" in lower or "in progress" in lower:
                complete = False
            continue
        if lower == "complete":
            complete = True
            continue
        if lower in {"in-progress", "in progress"}:
            complete = False
            continue

        # Language is the first unstructured segment after the rating.
        if rating is not None and not language_seen and not genres:
            language_seen = True
            language = segment
            continue
        if rating is not None and language_seen and not genres and not after_published:
            if _segment_is_genres(segment):
                genres = _parse_genres(segment)
                continue
            # Might be a character list on a single-chapter story page.
            chars, rels = parse_characters(segment)
            if chars or rels:
                characters.extend(item for item in chars if item not in characters)
                relationships.extend(item for item in rels if item not in relationships)
            continue
        if after_published:
            if lower.startswith(("published:", "updated:")):
                continue
            chars, rels = parse_characters(segment)
            for item in chars:
                if item not in characters:
                    characters.append(item)
            for item in rels:
                if item not in relationships:
                    relationships.append(item)
            continue

    # Some listing pages include the fandom before "Rated:" (possibly a
    # crossover prefix such as "Crossover - Fandom A & Fandom B").
    prefix: list[str] = []
    for segment in segments:
        lower = segment.lower()
        if lower.startswith("rated:"):
            break
        if "rated:" in lower:
            before = segment[: lower.find("rated:")].strip(" -")
            if before:
                prefix.append(before)
            break
        prefix.append(segment)
    if prefix:
        fandom_text = " - ".join(prefix)
    return {
        "rating": rating,
        "language": language,
        "genres": genres,
        "characters": characters,
        "relationships": relationships,
        "chapters": chapters,
        "words": words,
        "reviews": reviews,
        "favorites": favorites,
        "follows": follows,
        "complete": complete,
        "updated_ts": updated_ts,
        "published_ts": published_ts,
        "fandom_text": fandom_text,
    }


def _fandom_list(fandom_text: str | None) -> list[str]:
    text = collapse(fandom_text)
    if not text:
        return []
    if text.lower().startswith("crossover"):
        rest = re.sub(r"^crossover\s*-?\s*", "", text, flags=re.I).strip()
        if rest:
            return [part.strip() for part in rest.split("&") if part.strip()]
    return [text]


def _make_work(
    *,
    work_id: int,
    title: str,
    authors: list[str],
    fandoms: list[str],
    meta: dict,
    summary: str | None,
    url: str,
    source_meta_extra: dict | None = None,
) -> dict:
    complete = meta.get("complete")
    chapters_current = meta.get("chapters")
    chapters_total = chapters_current if complete else None
    language = meta.get("language")
    language_code = language_code_for_name(language)
    updated_ts = meta.get("updated_ts")
    published_ts = meta.get("published_ts")
    updated_at = _iso_from_ts(updated_ts or published_ts)
    published_at = _iso_from_ts(published_ts or updated_ts)
    source_meta = {
        "rating": meta.get("rating"),
        "language": language,
        "genres": meta.get("genres") or [],
        "characters": meta.get("characters") or [],
        "relationships": meta.get("relationships") or [],
        "reviews": meta.get("reviews"),
        "favorites": meta.get("favorites"),
        "follows": meta.get("follows"),
        "updated_ts": updated_ts,
        "published_ts": published_ts,
    }
    if source_meta_extra:
        source_meta.update(source_meta_extra)
    return {
        "source": "ffn",
        "id": int(work_id),
        "title": title or f"Work {work_id}",
        "authors": authors,
        "fandoms": fandoms,
        "rating": meta.get("rating"),
        "archive_warnings": [],
        "categories": [],
        "characters": meta.get("characters") or [],
        "relationships": meta.get("relationships") or [],
        "additional_tags": [],
        "genres": meta.get("genres") or [],
        "language": language,
        "language_code": language_code,
        "word_count": meta.get("words"),
        "chapters_current": chapters_current,
        "chapters_total": chapters_total,
        "complete": bool(complete) if complete is not None else False,
        "summary": summary,
        "kudos": None,
        "hits": None,
        "bookmarks": None,
        "comments": None,
        "published_at": published_at,
        "updated_at": updated_at,
        "ao3_updated_at": None,
        "source_updated_at": updated_ts or published_ts,
        "restricted": False,
        "url": url,
        "source_meta": source_meta,
    }


def parse_search_page(
    html: str,
    base_url: str = FFN_BASE_URL,
    *,
    category_path: str | None = None,
) -> tuple[list[dict], int]:
    soup = BeautifulSoup(html, "lxml")
    page_text = collapse(soup.get_text(" ", strip=True))
    if re.search(r"no results found|no stories found", page_text, re.I):
        return [], 0
    total = _parse_total(page_text)
    works: list[dict] = []
    seen: set[int] = set()
    for item in soup.select("div.z-list"):
        link = item.select_one("a.stitle[href*='/s/']")
        if link is None:
            continue
        href = str(link.get("href") or "")
        match = re.search(r"/s/(\d+)(?:/(\d+))?", href)
        if not match:
            continue
        work_id = int(match.group(1))
        if work_id in seen:
            continue
        seen.add(work_id)
        title = text_of(link) or f"Work {work_id}"
        author_link = item.select_one("a[href^='/u/']")
        authors = [text_of(author_link)] if author_link and text_of(author_link) else []
        indent = item.select_one(".z-indent")
        meta_node = item.select_one(".z-padtop2")
        meta = _parse_meta_node(meta_node)
        summary = None
        if indent is not None:
            if meta_node is not None and meta_node.parent is indent:
                meta_node.extract()
            # Remove any leftover meta block before extracting the summary.
            for leftover in indent.select(".z-padtop2"):
                leftover.extract()
            summary = collapse(indent.get_text(" ", strip=True)) or None
        fandoms = _fandom_list(meta.get("fandom_text"))
        if not fandoms and category_path:
            slug = category_path.strip("/").split("/")[-1]
            fandoms = [slug.replace("-", " ")]
        slug_match = re.search(r"/s/\d+/\d+/([^/?#]+)", href)
        slug = slug_match.group(1) if slug_match else None
        work_url = urljoin(base_url.rstrip("/") + "/", href.lstrip("/"))
        work = _make_work(
            work_id=work_id,
            title=title,
            authors=authors,
            fandoms=fandoms,
            meta=meta,
            summary=summary,
            url=work_url,
            source_meta_extra={
                "slug": slug,
                "category_path": category_path,
            },
        )
        works.append(work)
    if total == 0 and works:
        total = len(works)
    return works, total


def _resolve_relative_urls(node: Tag, base_url: str) -> None:
    for img in node.find_all("img"):
        src = str(img.get("src") or "").strip()
        if not src:
            continue
        if src.startswith("//"):
            img["src"] = "https:" + src
        elif src.startswith("/"):
            img["src"] = urljoin(base_url.rstrip("/") + "/", src.lstrip("/"))
    for anchor in node.find_all("a"):
        href = str(anchor.get("href") or "").strip()
        if not href or href.startswith("#"):
            continue
        if href.startswith("//"):
            anchor["href"] = "https:" + href
        elif href.startswith("/"):
            anchor["href"] = urljoin(base_url.rstrip("/") + "/", href.lstrip("/"))


def extract_storytext_html(soup: BeautifulSoup, base_url: str = FFN_BASE_URL) -> str | None:
    story = soup.find(id="storytext")
    if not isinstance(story, Tag):
        return None
    _resolve_relative_urls(story, base_url)
    return "".join(str(child) for child in story.contents)


def _chapter_title_from_select(soup: BeautifulSoup, chapter_index: int | None = None) -> str | None:
    options = soup.select("#chap_select option")
    selected = None
    if options:
        for option in options:
            if option.has_attr("selected"):
                selected = option
                break
        if selected is None and chapter_index is not None:
            for option in options:
                if str(option.get("value")) == str(chapter_index):
                    selected = option
                    break
        if selected is None:
            selected = options[0]
    if selected is not None:
        title = text_of(selected)
        title = re.sub(r"^\d+\.\s*", "", title).strip()
        return title or None
    return None


def parse_story_page(
    html: str,
    work_id: int,
    base_url: str = FFN_BASE_URL,
    page_url: str | None = None,
) -> dict:
    soup = BeautifulSoup(html, "lxml")
    page_text = collapse(soup.get_text(" ", strip=True))
    lowered = page_text.lower()
    if "story not found" in lowered or "unable to locate story" in lowered:
        raise WorkNotFoundError(f"Story {work_id} was not found on FanFiction.Net.")
    if any(
        phrase in lowered
        for phrase in (
            "this story is only available to registered users",
            "you must be logged in",
            "log in to read",
            "login required",
        )
    ):
        raise LoginRequiredError("This FanFiction.Net story requires a logged-in account.")
    profile = soup.select_one("#profile_top")
    storytext = soup.find(id="storytext")
    if profile is None or not isinstance(storytext, Tag):
        raise WorkNotFoundError(f"Could not load story {work_id} from FanFiction.Net.")

    title_node = profile.select_one("b.xcontrast_txt")
    title = text_of(title_node)
    if not title:
        title_tag = soup.find("title")
        raw_title = text_of(title_tag)
        title = re.sub(r"\s*,?\s*a .* fanfic.*$", "", raw_title, flags=re.I).strip()
    title = title or f"Work {work_id}"

    author_link = profile.select_one("a[href^='/u/']")
    authors = [text_of(author_link)] if author_link and text_of(author_link) else []

    summary = None
    for div in profile.select("div.xcontrast_txt"):
        text = text_of(div)
        if text:
            summary = text
            break

    meta_node = profile.select_one("span.xgray") or profile.select_one("span.xgray.xcontrast_txt")
    meta = _parse_meta_node(meta_node)

    # Fandom/category comes from the breadcrumb links.
    category_path = None
    fandoms: list[str] = []
    for anchor in soup.select("#pre_story_links a"):
        href = str(anchor.get("href") or "").strip()
        match = re.match(rf"^/({'|'.join(sorted(FFN_CATEGORY_SECTIONS))})/([^/]+)/?$", href, re.I)
        if not match:
            continue
        category_path = f"/{match.group(1).lower()}/{match.group(2)}/"
        name = text_of(anchor)
        if name and name not in fandoms:
            fandoms.append(name)
    if not fandoms:
        fandoms = _fandom_list(meta.get("fandom_text"))

    canonical = soup.select_one("link[rel='canonical']")
    canonical_url = None
    if canonical and canonical.get("href"):
        href = str(canonical.get("href")).strip()
        canonical_url = f"https:{href}" if href.startswith("//") else href
    page_url = canonical_url or page_url or f"{base_url.rstrip('/')}/s/{work_id}/1/"
    slug = None
    slug_match = re.search(r"/s/\d+/\d+/([^/?#]+)", page_url)
    if slug_match:
        slug = slug_match.group(1)
    if not slug:
        select = soup.select_one("#chap_select")
        if select and select.get("onchange"):
            m = re.search(r"/s/\d+/'?\s*\+\s*.*?\+\s*'/([^'/]+)'", str(select.get("onchange")))
            if m:
                slug = m.group(1)

    chapter_rows: list[dict] = []
    seen_chapters: set[int] = set()
    for option in soup.select("#chap_select option"):
        value = str(option.get("value") or "").strip()
        if not value.isdigit():
            continue
        index = int(value)
        if index in seen_chapters:
            continue
        seen_chapters.add(index)
        chapter_title = re.sub(r"^\d+\.\s*", "", text_of(option)).strip()
        chapter_rows.append({"index": index, "title": chapter_title or f"Chapter {index}"})
    if not chapter_rows:
        chapter_rows = [{"index": 1, "title": title}]
    chapter_rows.sort(key=lambda item: item["index"])
    if meta.get("chapters") is None:
        meta["chapters"] = len(chapter_rows)
    if meta.get("complete") is None:
        meta["complete"] = False

    first_title = chapter_rows[0]["title"] if len(chapter_rows) > 1 else title
    first_html = extract_storytext_html(soup, base_url) or ""
    work_url = (
        f"{base_url.rstrip('/')}/s/{work_id}/1/{slug}"
        if slug
        else f"{base_url.rstrip('/')}/s/{work_id}/1/"
    )
    work = _make_work(
        work_id=work_id,
        title=title,
        authors=authors,
        fandoms=fandoms,
        meta=meta,
        summary=summary,
        url=work_url,
        source_meta_extra={
            "slug": slug,
            "category_path": category_path,
            "canonical_url": page_url,
        },
    )
    # Prefer the number of chapter entries when present.
    work["chapters_current"] = len(chapter_rows)
    if work.get("complete"):
        work["chapters_total"] = len(chapter_rows)
    return {
        "work": work,
        "chapters": chapter_rows,
        "first_chapter": {"title": first_title, "html": first_html},
        "slug": slug,
        "page_url": page_url,
    }


def parse_chapter_page(
    html: str,
    work_id: int,
    base_url: str = FFN_BASE_URL,
    *,
    chapter_index: int | None = None,
    default_title: str | None = None,
) -> dict:
    soup = BeautifulSoup(html, "lxml")
    page_text = collapse(soup.get_text(" ", strip=True)).lower()
    if "story not found" in page_text or "unable to locate story" in page_text:
        raise WorkNotFoundError(f"Story {work_id} was not found on FanFiction.Net.")
    if any(
        phrase in page_text
        for phrase in (
            "this story is only available to registered users",
            "you must be logged in",
            "log in to read",
            "login required",
        )
    ):
        raise LoginRequiredError("This FanFiction.Net story requires a logged-in account.")
    story = soup.find(id="storytext")
    if not isinstance(story, Tag):
        raise WorkNotFoundError(f"Could not load chapter for story {work_id} from FanFiction.Net.")
    title = (
        _chapter_title_from_select(soup, chapter_index)
        or default_title
        or (f"Chapter {chapter_index}" if chapter_index else f"Work {work_id}")
    )
    body = extract_storytext_html(soup, base_url) or ""
    return {"title": title, "html": body}
