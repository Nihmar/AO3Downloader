from __future__ import annotations

import re
from datetime import datetime
from urllib.parse import parse_qs, urljoin, urlsplit

from bs4 import BeautifulSoup, Tag

from .errors import LoginRequiredError, WorkNotFoundError
from .filters import FORMATS

DATE_FORMATS = ("%Y-%m-%d", "%d %b %Y", "%d %B %Y", "%b %d, %Y", "%B %d, %Y")


def collapse(text: str | None) -> str:
    return re.sub(r"\s+", " ", (text or "")).strip()


def text_of(node: Tag | None) -> str:
    if node is None:
        return ""
    return collapse(node.get_text(" ", strip=True))


def to_int(value: str | None) -> int | None:
    if not value:
        return None
    cleaned = re.sub(r"[^\d]", "", value)
    return int(cleaned) if cleaned else None


def normalize_date(value: str | None) -> str | None:
    if not value:
        return None
    text = collapse(value)
    text = re.sub(r"^(?:Updated|Published|Posted)\s*:\s*", "", text, flags=re.I)
    if not text:
        return None
    for fmt in DATE_FORMATS:
        try:
            return datetime.strptime(text, fmt).date().isoformat()
        except ValueError:
            continue
    # Already-ISO timestamp or similar
    match = re.search(r"(\d{4}-\d{2}-\d{2})", text)
    if match:
        return match.group(1)
    return None


def parse_chapters(value: str | None) -> tuple[int | None, int | None]:
    if not value:
        return None, None
    text = collapse(value)
    match = re.search(r"([\d,]+)\s*/\s*([\d,]+|\?)", text)
    if match:
        current = to_int(match.group(1))
        total = to_int(match.group(2)) if match.group(2) != "?" else None
        return current, total
    number = to_int(text)
    if number is not None and "/" not in text:
        return number, number
    return None, None


def parse_username(html: str) -> str | None:
    """Extract the logged-in username from AO3's header greeting, if any."""
    soup = BeautifulSoup(html, "lxml")
    greeting = soup.select_one("nav#greeting")
    if greeting is None:
        return None
    for link in greeting.select("a[href^='/users/']"):
        href = link.get("href", "")
        match = re.match(r"^/users/([^/]+)", href)
        if match and match.group(1) not in {"login"}:
            return match.group(1)
        text = text_of(link)
        match = re.match(r"Hi,\s*(.+?)!", text)
        if match:
            return match.group(1).strip()
    return None


def _classes(node: Tag) -> list[str]:
    value = node.get("class") or []
    return value if isinstance(value, list) else str(value).split()


def _tag_texts(container: Tag, *class_names: str) -> list[str]:
    """Return tag anchor texts inside ul.tags li.<class_names>."""
    result: list[str] = []
    for li in container.select("ul.tags li, .tags li"):
        li_classes = set(_classes(li))
        if not li_classes.intersection(class_names):
            continue
        anchors = li.select("a.tag") or li.select("a")
        if not anchors:
            name = text_of(li)
            if name and name not in result:
                result.append(name)
            continue
        for anchor in anchors:
            name = text_of(anchor)
            if name and name not in result:
                result.append(name)
    return result


def _stats_from_dl(stats_dl: Tag | None) -> dict[str, str]:
    values: dict[str, str] = {}
    if stats_dl is None:
        return values
    for dt in stats_dl.find_all("dt"):
        classes = _classes(dt)
        if not classes:
            continue
        key = classes[0]
        dd = dt.find_next_sibling("dd")
        values[key] = text_of(dd)
    return values


def _required_tag_values(li: Tag, css_class: str) -> list[str]:
    values: list[str] = []
    for span in li.select(f".required-tags .{css_class}"):
        text = (span.get("title") or "").strip() or text_of(span.select_one(".text") or span)
        text = collapse(text)
        if text and text not in values:
            values.append(text)
    return values


def parse_work_blurb(li: Tag, base_url: str = "https://archiveofourown.org") -> dict:
    """Parse a work card from a search results page or bookmark list."""
    title_link = li.select_one("h4.heading a[href^='/works/']")
    if title_link is None:
        title_link = li.select_one("a[href^='/works/']")
    if title_link is None:
        raise ValueError("Work blurb has no work link")
    href = title_link.get("href", "")
    match = re.search(r"/works/(\d+)", href)
    if not match:
        raise ValueError(f"Cannot find work id in {href}")
    work_id = int(match.group(1))
    title = text_of(title_link)

    authors: list[str] = []
    for anchor in li.select("h4.heading a[rel='author']") or li.select("h4.heading a[rel=author]"):
        name = text_of(anchor)
        if name and name not in authors:
            authors.append(name)
    if not authors:
        byline_links = li.select("h4.heading a[href^='/users/']")
        for anchor in byline_links:
            href_a = anchor.get("href", "")
            if "/gifts" in href_a:
                continue
            name = text_of(anchor)
            if name and name not in authors:
                authors.append(name)

    fandoms = []
    for anchor in li.select("h5.fandoms a.tag, h5.fandoms a"):
        name = text_of(anchor)
        if name and name not in fandoms:
            fandoms.append(name)

    rating_values = _required_tag_values(li, "rating")
    rating = rating_values[0] if rating_values else None
    categories = _required_tag_values(li, "category")

    warnings = _tag_texts(li, "warnings", "warning")
    relationships = _tag_texts(li, "relationships", "relationship")
    characters = _tag_texts(li, "characters", "character")
    freeforms = _tag_texts(li, "freeforms", "freeform")
    if not warnings:
        warnings = _required_tag_values(li, "warnings")

    summary_node = li.select_one("blockquote.userstuff.summary") or li.select_one(
        "blockquote.userstuff"
    )
    summary = text_of(summary_node) if summary_node else None

    stats_dl = li.select_one("dl.stats")
    stats = _stats_from_dl(stats_dl)
    language = stats.get("language") or None
    language_code = None
    language_dd = li.select_one("dl.stats dd.language[lang]")
    if language_dd is not None:
        language_code = language_dd.get("lang")
        if not language:
            language = text_of(language_dd)

    word_count = to_int(stats.get("words"))
    chapters_current, chapters_total = parse_chapters(stats.get("chapters"))
    complete: bool | None = None
    complete_span = li.select_one(
        ".required-tags .complete-yes, .required-tags span[title='Complete Work']"
    )
    complete_no = li.select_one(
        ".required-tags .complete-no, .required-tags span[title='Work in Progress']"
    )
    if chapters_current is not None and chapters_total is not None:
        complete = chapters_current >= chapters_total
    elif complete_span is not None:
        complete = True
    elif complete_no is not None:
        complete = False

    datetime_node = li.select_one("p.datetime")
    updated_raw = text_of(datetime_node) if datetime_node else ""
    updated_at = normalize_date(updated_raw) or (updated_raw or None)

    html_text = str(li)
    updated_match = re.search(r"updated_at=(\d+)", html_text)
    ao3_updated_at = int(updated_match.group(1)) if updated_match else None

    restricted = bool(
        li.select_one("img[title='Restricted'], img[alt='(Restricted)'], .status .restricted")
    )

    return {
        "id": work_id,
        "title": title or f"Work {work_id}",
        "authors": authors,
        "fandoms": fandoms,
        "rating": rating,
        "archive_warnings": warnings,
        "categories": categories,
        "characters": characters,
        "relationships": relationships,
        "additional_tags": freeforms,
        "language": language,
        "language_code": language_code,
        "word_count": word_count,
        "chapters_current": chapters_current,
        "chapters_total": chapters_total,
        "complete": complete,
        "summary": summary,
        "kudos": to_int(stats.get("kudos")),
        "hits": to_int(stats.get("hits")),
        "bookmarks": to_int(stats.get("bookmarks")),
        "comments": to_int(stats.get("comments")),
        "published_at": None,
        "updated_at": updated_at,
        "ao3_updated_at": ao3_updated_at,
        "restricted": restricted,
        "url": f"{base_url}/works/{work_id}",
    }


def _parse_total_results(soup: BeautifulSoup) -> int:
    candidates: list[str] = []
    for selector in (
        "#main h3.heading",
        "#main h2.heading",
        ".works-search h3.heading",
        "h2.heading",
        "h3.heading",
    ):
        for node in soup.select(selector):
            text = text_of(node)
            if text:
                candidates.append(text)
    patterns = [
        r"\bof\s+([\d,]+)\s+(?:Works|Found|Bookmarks)\b",
        r"([\d,]+)\s+Found\b",
        r"([\d,]+)\s+Works\b",
    ]
    for text in candidates:
        for pattern in patterns:
            match = re.search(pattern, text, flags=re.I)
            if match:
                return int(match.group(1).replace(",", ""))
    return 0


def parse_search_page(
    html: str, base_url: str = "https://archiveofourown.org"
) -> tuple[list[dict], int]:
    """Parse an AO3 works search/results page into (works, total_count)."""
    soup = BeautifulSoup(html, "lxml")
    text = collapse(soup.get_text(" ", strip=True))
    if "No results found" in text or "no results found" in text.lower():
        return [], 0

    total = _parse_total_results(soup)
    items = soup.select("ol.work.index > li.work, ol.index.group > li.work, li.work.blurb")
    if not items:
        items = soup.select("li.work[role='article'], li[role='article'].work")
    seen: set[int] = set()
    works: list[dict] = []
    for li in items:
        try:
            work = parse_work_blurb(li, base_url=base_url)
        except ValueError:
            continue
        if work["id"] in seen:
            continue
        seen.add(work["id"])
        works.append(work)
    if total == 0 and works:
        total = len(works)
    return works, total


def parse_work_page(
    html: str,
    work_id: int,
    base_url: str = "https://archiveofourown.org",
) -> tuple[dict, dict[str, str]]:
    """Parse a work page.

    Returns ``(work_metadata, format_urls)`` where ``format_urls`` maps
    lowercase format names (html, epub, ...) to absolute AO3 download URLs.
    """
    soup = BeautifulSoup(html, "lxml")
    page_text = collapse(soup.get_text(" ", strip=True))

    if "This work is only available to registered users" in page_text or soup.select_one(
        "#loginform"
    ):
        raise LoginRequiredError("This work is restricted to logged-in AO3 users.")
    title_node = soup.select_one("h2.title.heading")
    heading_texts = " ".join(text_of(h) for h in soup.select("h2.heading, h1.heading"))
    if (
        "Error 404" in page_text
        or "Error 404" in heading_texts
        or (title_node is None and "404" in soup.title.get_text() if soup.title else False)
    ):
        raise WorkNotFoundError(f"Work {work_id} was not found on AO3.")
    if title_node is None:
        raise WorkNotFoundError(f"Could not load work {work_id} from AO3.")
    if (
        "unrevealed" in page_text.lower()
        and "mystery" in page_text.lower()
        and not soup.select_one("h3.byline.heading")
    ):
        raise WorkNotFoundError(f"Work {work_id} is unrevealed or unavailable.")

    title = text_of(title_node)
    authors: list[str] = []
    byline = soup.select_one("h3.byline.heading")
    if byline is not None:
        for anchor in byline.select("a[rel=author], a[rel='author']") or byline.select("a"):
            name = text_of(anchor)
            if name and name not in authors:
                authors.append(name)

    meta_dl = soup.select_one("dl.work.meta.group")

    def meta_tags(kind: str) -> list[str]:
        if meta_dl is None:
            return []
        result: list[str] = []
        for dd in meta_dl.select(f"dd.{kind}.tags"):
            anchors = dd.select("li a.tag") or dd.select("a.tag") or dd.select("a")
            for anchor in anchors:
                name = text_of(anchor)
                if name and name not in result:
                    result.append(name)
        return result

    rating_values = meta_tags("rating")
    rating = rating_values[0] if rating_values else None
    warnings = meta_tags("warning")
    categories = meta_tags("category")
    fandoms = meta_tags("fandom")
    characters = meta_tags("character")
    relationships = meta_tags("relationship")
    freeforms = meta_tags("freeform")

    summary_node = soup.select_one("div.summary.module blockquote.userstuff")
    summary = text_of(summary_node) if summary_node else None

    language = None
    language_code = None
    if meta_dl is not None:
        language_dd = meta_dl.find("dd", class_="language")
        if language_dd is not None:
            language = text_of(language_dd) or None
            language_code = language_dd.get("lang")

    stats_dl = None
    if meta_dl is not None:
        stats_dl = meta_dl.select_one("dd.stats dl.stats")
    if stats_dl is None:
        stats_dl = soup.select_one("dl.stats")
    stats = _stats_from_dl(stats_dl)

    published_at = normalize_date(stats.get("published")) or (stats.get("published") or None)
    updated_at = normalize_date(stats.get("updated")) or published_at
    word_count = to_int(stats.get("words"))
    chapters_current, chapters_total = parse_chapters(stats.get("chapters"))
    complete: bool | None
    if chapters_current is not None and chapters_total is not None:
        complete = chapters_current >= chapters_total
    elif "?" in (stats.get("chapters") or ""):
        complete = False
    else:
        complete = None

    formats: dict[str, str] = {}
    updated_timestamps: list[int] = []
    anchors = soup.select("li.download a[href*='/downloads/']") or soup.select(
        "a[href*='/downloads/']"
    )
    for anchor in anchors:
        href = anchor.get("href") or ""
        path = urlsplit(href).path
        suffix = path.rsplit(".", 1)[-1].lower() if "." in path else ""
        label = text_of(anchor).lower()
        fmt = suffix if suffix in FORMATS else (label if label in FORMATS else None)
        if fmt is None:
            continue
        if fmt not in formats:
            formats[fmt] = urljoin(base_url, href)
        query = parse_qs(urlsplit(href).query)
        for value in query.get("updated_at", []):
            if value.isdigit():
                updated_timestamps.append(int(value))
    if not updated_timestamps:
        for match in re.finditer(r"updated_at=(\d+)", html):
            updated_timestamps.append(int(match.group(1)))
    ao3_updated_at = max(updated_timestamps) if updated_timestamps else None

    restricted = bool(
        soup.select_one("h2.title img[title='Restricted'], .preface img[title='Restricted']")
    )

    work = {
        "id": work_id,
        "title": title or f"Work {work_id}",
        "authors": authors,
        "fandoms": fandoms,
        "rating": rating,
        "archive_warnings": warnings,
        "categories": categories,
        "characters": characters,
        "relationships": relationships,
        "additional_tags": freeforms,
        "language": language,
        "language_code": language_code,
        "word_count": word_count,
        "chapters_current": chapters_current,
        "chapters_total": chapters_total,
        "complete": complete,
        "summary": summary,
        "kudos": to_int(stats.get("kudos")),
        "hits": to_int(stats.get("hits")),
        "bookmarks": to_int(stats.get("bookmarks")),
        "comments": to_int(stats.get("comments")),
        "published_at": published_at,
        "updated_at": updated_at,
        "ao3_updated_at": ao3_updated_at,
        "restricted": restricted,
        "url": f"{base_url}/works/{work_id}",
    }
    ordered_formats = {fmt: formats[fmt] for fmt in FORMATS if fmt in formats}
    return work, ordered_formats
