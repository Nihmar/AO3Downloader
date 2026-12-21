"""Wattpad search filters, URL helpers, and URL parsing."""

from __future__ import annotations

import re
from urllib.parse import parse_qs, unquote, urlencode, urlsplit

from ...ao3.errors import InvalidURL

WATTPAD_BASE_URL = "https://www.wattpad.com"
WATTPAD_HOSTS = {
    "wattpad.com",
    "www.wattpad.com",
    "m.wattpad.com",
    "mobile.wattpad.com",
}

WATTPAD_FORMATS = ["html"]
WATTPAD_PAGE_SIZE = 20

WATTPAD_CATEGORIES = [
    {"id": "4", "name": "Romance"},
    {"id": "5", "name": "Science Fiction"},
    {"id": "3", "name": "Fantasy"},
    {"id": "7", "name": "Humor"},
    {"id": "12", "name": "Paranormal"},
    {"id": "8", "name": "Mystery / Thriller"},
    {"id": "9", "name": "Horror"},
    {"id": "11", "name": "Adventure"},
    {"id": "23", "name": "Historical Fiction"},
    {"id": "1", "name": "Teen Fiction"},
    {"id": "6", "name": "Fanfiction"},
    {"id": "2", "name": "Poetry"},
    {"id": "17", "name": "Short Story"},
    {"id": "21", "name": "General Fiction"},
    {"id": "24", "name": "ChickLit"},
    {"id": "14", "name": "Action"},
    {"id": "18", "name": "Vampire"},
    {"id": "22", "name": "Werewolf"},
    {"id": "13", "name": "Spiritual"},
    {"id": "16", "name": "Non-Fiction"},
    {"id": "10", "name": "Classics"},
    {"id": "19", "name": "Random"},
]
_CATEGORY_BY_ID = {item["id"]: item["name"] for item in WATTPAD_CATEGORIES}
_CATEGORY_BY_NAME = {item["name"].lower(): item["id"] for item in WATTPAD_CATEGORIES}


def category_names(ids) -> list[str]:
    names: list[str] = []
    for value in ids or []:
        key = str(value or "").strip()
        name = _CATEGORY_BY_ID.get(key)
        if name and name not in names:
            names.append(name)
    return names


def normalize_category(value) -> str:
    text = str(value or "").strip()
    if not text or text == "0":
        return ""
    if text.isdigit():
        return text if text in _CATEGORY_BY_ID else ""
    return _CATEGORY_BY_NAME.get(text.lower(), "")


def empty_filters() -> dict:
    return {
        "source": "wattpad",
        "query": "",
        "category_id": "",
        "page": 1,
    }


def normalize_filters(raw: dict | None) -> dict:
    raw = raw or {}
    filters = empty_filters()
    query = raw.get("query")
    if query is None:
        query = raw.get("keywords")
    filters["query"] = str(query or "").strip()
    category = raw.get("category_id")
    if category is None:
        category = raw.get("category")
    if category is None:
        category = raw.get("categoryid")
    if category is None:
        category = raw.get("category_ids")
    if isinstance(category, (list, tuple, set)):
        category = next(iter(category), "")
    filters["category_id"] = normalize_category(category)
    try:
        page = int(raw.get("page") or raw.get("p") or 1)
    except (TypeError, ValueError):
        page = 1
    filters["page"] = max(1, page)
    return filters


def build_search_url(filters: dict | None, base_url: str = WATTPAD_BASE_URL) -> str:
    f = normalize_filters(filters)
    fields = (
        "stories(id,title,description,user(name,fullname),cover,url,tags,categories,"
        "language,completed,mature,createDate,modifyDate,readCount,voteCount,commentCount,"
        "length,numParts),total,nextUrl"
    )
    params: list[tuple[str, str]] = [
        ("limit", str(WATTPAD_PAGE_SIZE)),
        ("offset", str((f["page"] - 1) * WATTPAD_PAGE_SIZE)),
        ("fields", fields),
    ]
    if f["query"]:
        params.append(("query", f["query"]))
    if f["category_id"]:
        params.append(("category", f["category_id"]))
    return f"{base_url.rstrip('/')}/api/v3/stories?{urlencode(params)}"


def parse_url(url: str, base_url: str = WATTPAD_BASE_URL) -> dict:
    raw = (url or "").strip()
    if not raw:
        raise InvalidURL("Please paste a Wattpad story URL or story ID.")
    if raw.startswith("/"):
        raw = base_url.rstrip("/") + raw
    elif "://" not in raw:
        raw = "https://" + raw
    parts = urlsplit(raw)
    host = (parts.hostname or "").lower()
    if host not in WATTPAD_HOSTS:
        raise InvalidURL("That URL does not point to wattpad.com.")
    path = parts.path.rstrip("/")
    story_match = re.match(r"^/story/(\d+)(?:-[^/]*)?$", path, re.I)
    if story_match:
        return {
            "kind": "work",
            "source": "wattpad",
            "work_id": int(story_match.group(1)),
        }
    if re.match(r"^/\d+(?:-[^/]*)?$", path):
        raise InvalidURL("That is a Wattpad chapter URL. Paste the story URL (…/story/ID) instead.")
    if path.startswith("/search"):
        flat = {key: values[0] for key, values in parse_qs(parts.query).items() if values}
        tail = unquote(path[len("/search") :].strip("/"))
        query = flat.get("query") or flat.get("q") or tail
        filters = normalize_filters({"query": query})
        filters["kind"] = "search"
        return filters
    raise InvalidURL("That URL is not a supported Wattpad story or search URL.")


def option_metadata() -> dict:
    return {
        "source": "wattpad",
        "formats": WATTPAD_FORMATS,
        "categories": WATTPAD_CATEGORIES,
        "ratings": [],
        "statuses": [],
        "word_filters": [],
        "genres": [],
        "languages": [],
        "sort_columns": [{"value": "", "label": "Relevance"}],
        "sort_directions": [{"value": "", "label": "Default"}],
        "match": [{"value": "any", "label": "Any"}],
    }
