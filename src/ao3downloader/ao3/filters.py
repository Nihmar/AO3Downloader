from __future__ import annotations

import json
import re
from pathlib import Path
from urllib.parse import parse_qs, quote_plus, unquote, urlencode, urlsplit

from .errors import InvalidURL

# Canonical AO3 tag IDs. These values are stable on AO3 and match its search form.
RATINGS: list[dict[str, str]] = [
    {"id": "9", "name": "Not Rated"},
    {"id": "10", "name": "General Audiences"},
    {"id": "11", "name": "Teen And Up Audiences"},
    {"id": "12", "name": "Mature"},
    {"id": "13", "name": "Explicit"},
]

WARNINGS: list[dict[str, str]] = [
    {"id": "14", "name": "Creator Chose Not To Use Archive Warnings"},
    {"id": "16", "name": "No Archive Warnings Apply"},
    {"id": "17", "name": "Graphic Depictions Of Violence"},
    {"id": "18", "name": "Major Character Death"},
    {"id": "19", "name": "Rape/Non-Con"},
    {"id": "20", "name": "Underage Sex"},
]

CATEGORIES: list[dict[str, str]] = [
    {"id": "116", "name": "F/F"},
    {"id": "22", "name": "F/M"},
    {"id": "21", "name": "Gen"},
    {"id": "23", "name": "M/M"},
    {"id": "2246", "name": "Multi"},
    {"id": "24", "name": "Other"},
]

SORT_COLUMNS: list[dict[str, str]] = [
    {"value": "_score", "label": "Best Match"},
    {"value": "authors_to_sort_on", "label": "Author"},
    {"value": "title_to_sort_on", "label": "Title"},
    {"value": "created_at", "label": "Date Posted"},
    {"value": "revised_at", "label": "Date Updated"},
    {"value": "word_count", "label": "Word Count"},
    {"value": "hits", "label": "Hits"},
    {"value": "kudos_count", "label": "Kudos"},
    {"value": "comments_count", "label": "Comments"},
    {"value": "bookmarks_count", "label": "Bookmarks"},
]

SORT_DIRECTIONS: list[dict[str, str]] = [
    {"value": "desc", "label": "Descending"},
    {"value": "asc", "label": "Ascending"},
]

FORMATS: list[str] = ["html", "epub", "pdf", "mobi", "azw3"]

# AO3's language list (code used by work_search[language_id], display name).
_LANGUAGES_PATH = Path(__file__).with_name("languages.json")
LANGUAGES: list[dict[str, str]] = json.loads(_LANGUAGES_PATH.read_text(encoding="utf-8"))

_RATING_BY_ID = {item["id"]: item["name"] for item in RATINGS}
_WARNING_BY_ID = {item["id"]: item["name"] for item in WARNINGS}
_CATEGORY_BY_ID = {item["id"]: item["name"] for item in CATEGORIES}

SCALAR_FIELDS = {
    "query": "",
    "title": "",
    "creators": "",
    "revised_at": "",
    "complete": "",
    "crossover": "",
    "word_count": "",
    "words_from": "",
    "words_to": "",
    "date_from": "",
    "date_to": "",
    "language_id": "",
    "rating_id": "",
    "hits": "",
    "kudos_count": "",
    "comments_count": "",
    "bookmarks_count": "",
    "sort_column": "",
    "sort_direction": "",
    "format": "",
}

LIST_FIELDS = [
    "fandom_names",
    "character_names",
    "relationship_names",
    "freeform_names",
    "other_tag_names",
    "excluded_tag_names",
    "exclude_fandom_names",
    "exclude_character_names",
    "exclude_relationship_names",
    "exclude_freeform_names",
    "archive_warning_ids",
    "exclude_archive_warning_ids",
    "category_ids",
    "exclude_category_ids",
    "exclude_rating_ids",
    "fandom_ids",
    "character_ids",
    "relationship_ids",
    "freeform_ids",
    "exclude_fandom_ids",
    "exclude_character_ids",
    "exclude_relationship_ids",
    "exclude_freeform_ids",
]


def empty_filters() -> dict:
    f: dict = {key: value for key, value in SCALAR_FIELDS.items()}
    f["single_chapter"] = False
    f["page"] = 1
    for key in LIST_FIELDS:
        f[key] = []
    return f


def _as_list(value) -> list[str]:
    if value is None or value == "":
        return []
    if isinstance(value, str):
        value = value.split(",")
    elif not isinstance(value, (list, tuple, set)):
        value = [value]
    result: list[str] = []
    for item in value:
        text = str(item).strip()
        if text and text not in result:
            result.append(text)
    return result


def _as_bool(value) -> bool:
    if isinstance(value, bool):
        return value
    return str(value).strip().lower() in {"1", "true", "yes", "on", "t"}


def normalize_filters(raw: dict | None) -> dict:
    """Return a complete, JSON-serialisable filter dict based on raw input."""
    raw = raw or {}
    filters = empty_filters()
    for key in SCALAR_FIELDS:
        value = raw.get(key)
        if value is not None and value != []:
            filters[key] = str(value).strip()
    filters["single_chapter"] = _as_bool(raw.get("single_chapter", False))
    try:
        page = int(raw.get("page") or 1)
    except (TypeError, ValueError):
        page = 1
    filters["page"] = max(1, page)

    # Accept "rating_ids" (possibly a list) as an alias for the include rating.
    if not filters["rating_id"]:
        rating_value = raw.get("rating_ids")
        if isinstance(rating_value, list):
            rating_value = rating_value[0] if rating_value else ""
        if rating_value:
            filters["rating_id"] = str(rating_value).strip()
        else:
            literal = raw.get("rating_id")
            if literal:
                filters["rating_id"] = str(literal).strip()

    for key in LIST_FIELDS:
        filters[key] = _as_list(raw.get(key))

    # Basic validation for enumerated values.
    if filters["rating_id"] and filters["rating_id"] not in _RATING_BY_ID:
        filters["rating_id"] = ""
    filters["archive_warning_ids"] = [
        i for i in filters["archive_warning_ids"] if i in _WARNING_BY_ID
    ]
    filters["exclude_archive_warning_ids"] = [
        i for i in filters["exclude_archive_warning_ids"] if i in _WARNING_BY_ID
    ]
    filters["category_ids"] = [i for i in filters["category_ids"] if i in _CATEGORY_BY_ID]
    filters["exclude_category_ids"] = [
        i for i in filters["exclude_category_ids"] if i in _CATEGORY_BY_ID
    ]
    filters["exclude_rating_ids"] = [i for i in filters["exclude_rating_ids"] if i in _RATING_BY_ID]
    if filters["complete"] not in {"", "T", "F"}:
        filters["complete"] = ""
    if filters["crossover"] not in {"", "T", "F"}:
        filters["crossover"] = ""
    if filters["sort_direction"] not in {"", "asc", "desc"}:
        filters["sort_direction"] = ""
    valid_sort = {item["value"] for item in SORT_COLUMNS}
    if filters["sort_column"] and filters["sort_column"] not in valid_sort:
        filters["sort_column"] = ""
    if filters["format"] and filters["format"] not in FORMATS:
        filters["format"] = ""
    return filters


def build_search_url(filters: dict | None, base_url: str = "https://archiveofourown.org") -> str:
    """Build an AO3 /works/search URL from normalized filters."""
    f = normalize_filters(filters)
    params: list[tuple[str, str]] = [("commit", "Search")]
    if f["page"] > 1:
        params.append(("page", str(f["page"])))

    if f["query"]:
        params.append(("work_search[query]", f["query"]))
    if f["title"]:
        params.append(("work_search[title]", f["title"]))
    if f["creators"]:
        params.append(("work_search[creators]", f["creators"]))
    if f["revised_at"]:
        params.append(("work_search[revised_at]", f["revised_at"]))
    if f["complete"]:
        params.append(("work_search[complete]", f["complete"]))
    if f["crossover"]:
        params.append(("work_search[crossover]", f["crossover"]))
    if f["single_chapter"]:
        params.append(("work_search[single_chapter]", "1"))
    if f["word_count"]:
        params.append(("work_search[word_count]", f["word_count"]))
    if f["words_from"]:
        params.append(("work_search[words_from]", f["words_from"]))
    if f["words_to"]:
        params.append(("work_search[words_to]", f["words_to"]))
    if f["date_from"]:
        params.append(("work_search[date_from]", f["date_from"]))
    if f["date_to"]:
        params.append(("work_search[date_to]", f["date_to"]))
    if f["language_id"]:
        params.append(("work_search[language_id]", f["language_id"]))
    if f["rating_id"]:
        params.append(("work_search[rating_ids]", f["rating_id"]))

    for field in (
        "fandom_names",
        "character_names",
        "relationship_names",
        "freeform_names",
        "other_tag_names",
    ):
        if f[field]:
            params.append((f"work_search[{field}]", ", ".join(f[field])))

    for warning_id in f["archive_warning_ids"]:
        params.append(("work_search[archive_warning_ids][]", warning_id))
    for category_id in f["category_ids"]:
        params.append(("work_search[category_ids][]", category_id))
    for field in ("fandom_ids", "character_ids", "relationship_ids", "freeform_ids"):
        for value in f[field]:
            params.append((f"work_search[{field}][]", value))

    excluded_names: list[str] = []
    for field in (
        "excluded_tag_names",
        "exclude_fandom_names",
        "exclude_character_names",
        "exclude_relationship_names",
        "exclude_freeform_names",
    ):
        for name in f[field]:
            if name not in excluded_names:
                excluded_names.append(name)
    if excluded_names:
        params.append(("work_search[excluded_tag_names]", ", ".join(excluded_names)))

    for value in f["exclude_rating_ids"]:
        params.append(("exclude_work_search[rating_ids][]", value))
    for value in f["exclude_archive_warning_ids"]:
        params.append(("exclude_work_search[archive_warning_ids][]", value))
    for value in f["exclude_category_ids"]:
        params.append(("exclude_work_search[category_ids][]", value))
    for field in (
        "exclude_fandom_ids",
        "exclude_character_ids",
        "exclude_relationship_ids",
        "exclude_freeform_ids",
    ):
        for value in f[field]:
            params.append((f"exclude_work_search[{field.removeprefix('exclude_')}][]", value))

    for field in ("hits", "kudos_count", "comments_count", "bookmarks_count"):
        if f[field]:
            params.append((f"work_search[{field}]", f[field]))

    if f["sort_column"]:
        params.append(("work_search[sort_column]", f["sort_column"]))
    if f["sort_direction"]:
        params.append(("work_search[sort_direction]", f["sort_direction"]))

    return f"{base_url}/works/search?{urlencode(params, quote_via=quote_plus)}"


def _decode_tag_path(segment: str) -> str:
    tag = unquote(segment)
    replacements = {
        "*s*": "/",
        "*a*": "&",
        "*q*": "?",
        "*d*": ".",
        "*e*": "!",
        "*r*": "*",
        "*p*": "+",
        "*h*": "#",
    }
    for pattern, value in replacements.items():
        tag = tag.replace(pattern, value)
    return tag.strip()


def _split_names(values: list[str]) -> list[str]:
    result: list[str] = []
    for value in values:
        for part in value.split(","):
            part = part.strip()
            if part and part not in result:
                result.append(part)
    return result


def parse_search_url(url: str) -> dict:
    """Parse an AO3 search/filter/work URL into our filter object.

    Returns a dict with the normalized filters plus a ``kind`` key:
    ``"search"`` for search URLs or ``"work"`` (with ``work_id``) for a work URL.
    """
    url = url.strip()
    if not url:
        raise InvalidURL("Please paste an AO3 URL.")
    if url.startswith("/"):
        url = "https://archiveofourown.org" + url
    elif "://" not in url:
        url = "https://" + url
    parts = urlsplit(url)
    host = (parts.hostname or "").lower()
    allowed = {
        "archiveofourown.org",
        "www.archiveofourown.org",
        "archiveofourown.com",
        "www.archiveofourown.com",
        "archiveofourown.net",
        "www.archiveofourown.net",
        "ao3.org",
        "www.ao3.org",
    }
    if host not in allowed:
        raise InvalidURL("That URL does not point to archiveofourown.org.")

    path = parts.path.rstrip("/")
    work_match = re.match(r"^(?:/collections/[^/]+)?/works/(\d+)(?:/|$)", path)
    if work_match:
        return {"kind": "work", "work_id": int(work_match.group(1))}

    filters = empty_filters()
    raw = parse_qs(parts.query, keep_blank_values=False)

    scalar_map = {
        "work_search[query]": "query",
        "work_search[title]": "title",
        "work_search[creators]": "creators",
        "work_search[revised_at]": "revised_at",
        "work_search[complete]": "complete",
        "work_search[crossover]": "crossover",
        "work_search[word_count]": "word_count",
        "work_search[words_from]": "words_from",
        "work_search[words_to]": "words_to",
        "work_search[date_from]": "date_from",
        "work_search[date_to]": "date_to",
        "work_search[language_id]": "language_id",
        "work_search[hits]": "hits",
        "work_search[kudos_count]": "kudos_count",
        "work_search[comments_count]": "comments_count",
        "work_search[bookmarks_count]": "bookmarks_count",
        "work_search[sort_column]": "sort_column",
        "work_search[sort_direction]": "sort_direction",
    }
    for param, field in scalar_map.items():
        if raw.get(param):
            filters[field] = raw[param][-1].strip()
    if raw.get("work_search[single_chapter]"):
        filters["single_chapter"] = _as_bool(raw["work_search[single_chapter]"][-1])

    name_map = {
        "work_search[fandom_names]": "fandom_names",
        "work_search[character_names]": "character_names",
        "work_search[relationship_names]": "relationship_names",
        "work_search[freeform_names]": "freeform_names",
        "work_search[other_tag_names]": "other_tag_names",
        "work_search[excluded_tag_names]": "excluded_tag_names",
    }
    for param, field in name_map.items():
        if raw.get(param):
            filters[field] = _split_names(raw[param])

    for value in raw.get("work_search[rating_ids]", []) + raw.get("work_search[rating_ids][]", []):
        if value.strip():
            filters["rating_id"] = value.strip()
            break

    id_list_map = {
        "work_search[archive_warning_ids][]": "archive_warning_ids",
        "work_search[archive_warning_ids]": "archive_warning_ids",
        "work_search[category_ids][]": "category_ids",
        "work_search[category_ids]": "category_ids",
        "work_search[fandom_ids][]": "fandom_ids",
        "work_search[fandom_ids]": "fandom_ids",
        "work_search[character_ids][]": "character_ids",
        "work_search[character_ids]": "character_ids",
        "work_search[relationship_ids][]": "relationship_ids",
        "work_search[relationship_ids]": "relationship_ids",
        "work_search[freeform_ids][]": "freeform_ids",
        "work_search[freeform_ids]": "freeform_ids",
    }
    for param, field in id_list_map.items():
        for value in raw.get(param, []):
            if value.strip() and value.strip() not in filters[field]:
                filters[field].append(value.strip())

    # Include filters (tag-page checkboxes): map known IDs; keep ID-only filters too.
    include_map = {
        "archive_warning_ids": "archive_warning_ids",
        "category_ids": "category_ids",
        "fandom_ids": "fandom_ids",
        "character_ids": "character_ids",
        "relationship_ids": "relationship_ids",
        "freeform_ids": "freeform_ids",
    }
    for src, dest in include_map.items():
        for param in (f"include_work_search[{src}][]", f"include_work_search[{src}]"):
            for value in raw.get(param, []):
                value = value.strip()
                if not value:
                    continue
                if src == "archive_warning_ids" and value not in filters[dest]:
                    filters[dest].append(value)
                elif src == "rating_ids":
                    continue
                elif value not in filters[dest]:
                    filters[dest].append(value)
    for param in ("include_work_search[rating_ids][]", "include_work_search[rating_ids]"):
        for value in raw.get(param, []):
            if value.strip():
                filters["rating_id"] = value.strip()
                break

    exclude_map = {
        "rating_ids": "exclude_rating_ids",
        "archive_warning_ids": "exclude_archive_warning_ids",
        "category_ids": "exclude_category_ids",
        "fandom_ids": "exclude_fandom_ids",
        "character_ids": "exclude_character_ids",
        "relationship_ids": "exclude_relationship_ids",
        "freeform_ids": "exclude_freeform_ids",
    }
    for src, dest in exclude_map.items():
        for param in (f"exclude_work_search[{src}][]", f"exclude_work_search[{src}]"):
            for value in raw.get(param, []):
                value = value.strip()
                if value and value not in filters[dest]:
                    filters[dest].append(value)

    # Fandom from tag works URL: /tags/<tag>/works
    tag_match = re.match(r"^/tags/([^/]+)/works$", path)
    if tag_match and tag_match.group(1).lower() not in {"search"}:
        tag = _decode_tag_path(tag_match.group(1))
        if tag and tag not in filters["fandom_names"]:
            filters["fandom_names"].append(tag)
    if raw.get("tag_id"):
        tag = _decode_tag_path(raw["tag_id"][-1])
        if tag and tag not in filters["fandom_names"]:
            filters["fandom_names"].append(tag)

    try:
        filters["page"] = max(1, int(raw.get("page", ["1"])[-1]))
    except ValueError:
        filters["page"] = 1

    normalized = normalize_filters(filters)
    normalized["kind"] = "search"
    return normalized


def option_metadata() -> dict:
    """Metadata used by the frontend filter form."""
    return {
        "ratings": RATINGS,
        "warnings": WARNINGS,
        "categories": CATEGORIES,
        "languages": LANGUAGES,
        "sort_columns": SORT_COLUMNS,
        "sort_directions": SORT_DIRECTIONS,
        "formats": FORMATS,
    }


def rating_name(rating_id: str) -> str | None:
    return _RATING_BY_ID.get(str(rating_id))


def warning_name(warning_id: str) -> str | None:
    return _WARNING_BY_ID.get(str(warning_id))


def category_name(category_id: str) -> str | None:
    return _CATEGORY_BY_ID.get(str(category_id))
