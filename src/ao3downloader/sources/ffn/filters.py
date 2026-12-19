"""FanFiction.Net search filters, URL building, and URL parsing."""

from __future__ import annotations

import re
from urllib.parse import parse_qs, unquote, urlencode, urlsplit

from ...ao3.errors import InvalidURL

FFN_BASE_URL = "https://www.fanfiction.net"
FFN_HOSTS = {
    "fanfiction.net",
    "www.fanfiction.net",
    "m.fanfiction.net",
    "beta.fanfiction.net",
}
FFN_CATEGORY_SECTIONS = {"book", "anime", "cartoon", "comic", "game", "misc", "movie", "play", "tv"}

FFN_FORMATS = ["html"]

FFN_RATINGS = [
    {"id": "K", "name": "K"},
    {"id": "K+", "name": "K+"},
    {"id": "T", "name": "T"},
    {"id": "M", "name": "M"},
    {"id": "MA", "name": "MA"},
]
_RATING_TO_CENSOR = {"K": "1", "K+": "2", "T": "3", "M": "4", "MA": "5"}
_CENSOR_TO_RATING = {value: key for key, value in _RATING_TO_CENSOR.items()}
# FFN exposes a combined K-T filter value on category pages.
_CENSOR_TO_RATING["103"] = "K-T"

FFN_STATUS_FILTERS = [
    {"id": "in_progress", "name": "In-Progress"},
    {"id": "complete", "name": "Complete"},
]
_STATUS_TO_ID = {"in_progress": "1", "complete": "2"}
_ID_TO_STATUS = {value: key for key, value in _STATUS_TO_ID.items()}

FFN_WORD_FILTERS = [
    {"id": "1", "name": "< 1K"},
    {"id": "2", "name": "< 5K"},
    {"id": "3", "name": "5K+"},
    {"id": "4", "name": "10K+"},
    {"id": "5", "name": "30K+"},
    {"id": "6", "name": "50K+"},
    {"id": "7", "name": "150K+"},
    {"id": "8", "name": "300K+"},
]
_WORDS_TO_ID = {item["id"]: item["id"] for item in FFN_WORD_FILTERS}
_WORDS_TO_ID.update({item["name"].lower(): item["id"] for item in FFN_WORD_FILTERS})
_WORDS_TO_ID.update(
    {
        "<1k": "1",
        "5k+": "3",
        "10k+": "4",
        "30k+": "5",
        "50k+": "6",
        "150k+": "7",
        "300k+": "8",
    }
)

FFN_SORT_FILTERS = [
    {"value": "", "label": "Relevance"},
    {"value": "dateupdate", "label": "Updated"},
    {"value": "datesubmit", "label": "Published"},
]
_SORT_ALIASES = {
    "relevance": "",
    "_score": "",
    "updated": "dateupdate",
    "update": "dateupdate",
    "revised_at": "dateupdate",
    "dateupdate": "dateupdate",
    "1": "dateupdate",
    "published": "datesubmit",
    "publish": "datesubmit",
    "created_at": "datesubmit",
    "datesubmit": "datesubmit",
    "2": "datesubmit",
    "reviews": "reviews",
    "3": "reviews",
    "favs": "favs",
    "favorites": "favs",
    "4": "favs",
    "follows": "follows",
    "5": "follows",
}

FFN_GENRES = [
    {"id": "1", "name": "General"},
    {"id": "2", "name": "Romance"},
    {"id": "3", "name": "Humor"},
    {"id": "4", "name": "Drama"},
    {"id": "5", "name": "Poetry"},
    {"id": "6", "name": "Adventure"},
    {"id": "7", "name": "Mystery"},
    {"id": "8", "name": "Horror"},
    {"id": "9", "name": "Parody"},
    {"id": "10", "name": "Angst"},
    {"id": "11", "name": "Supernatural"},
    {"id": "12", "name": "Suspense"},
    {"id": "13", "name": "Sci-Fi"},
    {"id": "14", "name": "Fantasy"},
    {"id": "15", "name": "Spiritual"},
    {"id": "16", "name": "Tragedy"},
    {"id": "17", "name": "Western"},
    {"id": "18", "name": "Crime"},
    {"id": "19", "name": "Family"},
    {"id": "20", "name": "Hurt/Comfort"},
    {"id": "21", "name": "Friendship"},
]
_GENRE_BY_NAME = {item["name"].lower(): item for item in FFN_GENRES}
_GENRE_BY_NAME["action/adventure"] = _GENRE_BY_NAME["adventure"]
_GENRE_BY_ID = {item["id"]: item["name"] for item in FFN_GENRES}

FFN_LANGUAGES = [
    {"id": "1", "code": "en", "name": "English"},
    {"id": "2", "code": "es", "name": "Spanish"},
    {"id": "3", "code": "fr", "name": "French"},
    {"id": "4", "code": "de", "name": "German"},
    {"id": "5", "code": "zh", "name": "Chinese"},
    {"id": "6", "code": "ja", "name": "Japanese"},
    {"id": "7", "code": "nl", "name": "Dutch"},
    {"id": "8", "code": "pt", "name": "Portuguese"},
    {"id": "9", "code": "sc", "name": "Scandinavian"},
    {"id": "10", "code": "ru", "name": "Russian"},
    {"id": "11", "code": "it", "name": "Italian"},
    {"id": "12", "code": "bg", "name": "Bulgarian"},
    {"id": "13", "code": "pl", "name": "Polish"},
    {"id": "14", "code": "hu", "name": "Hungarian"},
    {"id": "15", "code": "he", "name": "Hebrew"},
    {"id": "16", "code": "ar", "name": "Arabic"},
    {"id": "17", "code": "sv", "name": "Swedish"},
    {"id": "18", "code": "no", "name": "Norwegian"},
    {"id": "19", "code": "da", "name": "Danish"},
    {"id": "20", "code": "fi", "name": "Finnish"},
    {"id": "21", "code": "fil", "name": "Filipino"},
    {"id": "22", "code": "eo", "name": "Esperanto"},
    {"id": "23", "code": "hi", "name": "Hindi"},
    {"id": "24", "code": "pa", "name": "Punjabi"},
    {"id": "25", "code": "fa", "name": "Farsi"},
    {"id": "26", "code": "el", "name": "Greek"},
    {"id": "27", "code": "ro", "name": "Romanian"},
    {"id": "28", "code": "sq", "name": "Albanian"},
    {"id": "29", "code": "sr", "name": "Serbian"},
    {"id": "30", "code": "tr", "name": "Turkish"},
    {"id": "31", "code": "cs", "name": "Czech"},
    {"id": "32", "code": "id", "name": "Indonesian"},
    {"id": "33", "code": "hr", "name": "Croatian"},
    {"id": "34", "code": "ca", "name": "Catalan"},
    {"id": "35", "code": "la", "name": "Latin"},
    {"id": "36", "code": "ko", "name": "Korean"},
    {"id": "37", "code": "vi", "name": "Vietnamese"},
    {"id": "38", "code": "th", "name": "Thai"},
    {"id": "39", "code": "dev", "name": "Devanagari"},
    {"id": "40", "code": "is", "name": "Icelandic"},
    {"id": "41", "code": "et", "name": "Estonian"},
    {"id": "42", "code": "ms", "name": "Malay"},
    {"id": "43", "code": "sk", "name": "Slovak"},
    {"id": "44", "code": "uk", "name": "Ukrainian"},
    {"id": "45", "code": "af", "name": "Afrikaans"},
]
_LANGUAGE_BY_ID = {item["id"]: item for item in FFN_LANGUAGES}
_LANGUAGE_BY_NAME = {item["name"].lower(): item for item in FFN_LANGUAGES}
_LANGUAGE_BY_CODE = {item["code"].lower(): item for item in FFN_LANGUAGES}


def empty_filters() -> dict:
    return {
        "source": "ffn",
        "query": "",
        "category_id": "",
        "category_path": "",
        "fandom_names": [],
        "match": "any",
        "genres": [],
        "exclude_genres": [],
        "language_id": "",
        "rating": "",
        "status": "",
        "words": "",
        "sort": "",
        "character_ids": [],
        "format_filter": "any",
        "page": 1,
    }


def _as_list(value) -> list[str]:
    if value is None or value == "":
        return []
    if isinstance(value, str):
        parts = value.split(",")
    elif isinstance(value, (list, tuple, set)):
        parts = value
    else:
        parts = [value]
    result: list[str] = []
    for part in parts:
        text = str(part).strip()
        if text and text not in result:
            result.append(text)
    return result


def _as_bool(value) -> bool:
    if isinstance(value, bool):
        return value
    return str(value).strip().lower() in {"1", "true", "yes", "on", "t"}


def language_to_id(value) -> str:
    text = str(value or "").strip()
    if not text or text == "0":
        return ""
    if text.isdigit():
        return text
    item = _LANGUAGE_BY_NAME.get(text.lower()) or _LANGUAGE_BY_CODE.get(text.lower())
    return item["id"] if item else ""


def language_from_id(value) -> tuple[str, str]:
    item = _LANGUAGE_BY_ID.get(str(value or "").strip())
    if not item:
        return "", ""
    return item["name"], item["code"]


def language_code_for_name(name: str | None) -> str | None:
    if not name:
        return None
    item = _LANGUAGE_BY_NAME.get(name.strip().lower())
    return item["code"] if item else None


def normalize_rating(value) -> str:
    text = str(value or "").strip()
    if not text:
        return ""
    lower = text.lower()
    if lower in {"k-t", "k - t", "103"}:
        return "K-T"
    if lower in _CENSOR_TO_RATING:
        return _CENSOR_TO_RATING[lower]
    cleaned = re.sub(r"^(?:fiction\s*)?rated:?\s*", "", lower).strip().upper()
    if cleaned in {"K", "K+", "T", "M", "MA"}:
        return cleaned
    return ""


def normalize_status(value) -> str:
    text = str(value or "").strip().lower()
    if not text:
        return ""
    if text in _ID_TO_STATUS:
        return _ID_TO_STATUS[text]
    if text in {"complete", "completed", "t", "true"}:
        return "complete"
    if text in {"in-progress", "in_progress", "in progress", "wip", "f", "false"}:
        return "in_progress"
    return ""


def _normalize_genre(value) -> str:
    text = str(value or "").strip()
    if not text:
        return ""
    if text in _GENRE_BY_ID:
        return _GENRE_BY_ID[text]
    item = _GENRE_BY_NAME.get(text.lower())
    return item["name"] if item else text


def normalize_sort(value) -> str:
    text = str(value or "").strip().lower()
    if text in _SORT_ALIASES:
        return _SORT_ALIASES[text]
    return text


def normalize_filters(raw: dict | None) -> dict:
    raw = raw or {}
    filters = empty_filters()
    query = raw.get("query")
    if query is None:
        query = raw.get("keywords")
    filters["query"] = str(query or "").strip()

    category_id = raw.get("category_id")
    if category_id is None:
        category_id = raw.get("categoryid")
    if category_id is None:
        category_id = raw.get("fandom_id")
    category_text = str(category_id or "").strip()
    if category_text.isdigit() and category_text != "0":
        filters["category_id"] = category_text

    path = str(raw.get("category_path") or "").strip()
    if path:
        if not path.startswith("/"):
            path = "/" + path
        if not path.endswith("/"):
            path = path + "/"
        filters["category_path"] = path

    filters["fandom_names"] = _as_list(raw.get("fandom_names"))

    match = str(raw.get("match") or "any").strip().lower()
    filters["match"] = match if match in {"any", "title", "summary"} else "any"

    genres: list[str] = []
    for value in _as_list(raw.get("genres") or raw.get("genre_names") or raw.get("genre_ids")):
        normalized = _normalize_genre(value)
        if normalized and normalized not in genres:
            genres.append(normalized)
    # Support FFN's genreid1 / genreid2 query names.
    for key in ("genreid1", "genreid2"):
        value = raw.get(key)
        if value and str(value) != "0":
            normalized = _normalize_genre(value)
            if normalized and normalized not in genres:
                genres.append(normalized)
    filters["genres"] = genres[:2]

    exclude_genres: list[str] = []
    for value in _as_list(raw.get("exclude_genres") or raw.get("exclude_genre_names")):
        normalized = _normalize_genre(value)
        if normalized and normalized not in exclude_genres:
            exclude_genres.append(normalized)
    filters["exclude_genres"] = exclude_genres

    filters["language_id"] = language_to_id(
        raw.get("language_id") if raw.get("language_id") is not None else raw.get("languageid")
    )
    filters["rating"] = normalize_rating(
        raw.get("rating")
        if raw.get("rating") is not None
        else raw.get("rating_id")
        if raw.get("rating_id") is not None
        else raw.get("censorid")
    )

    status_value = raw.get("status")
    if status_value is None:
        status_value = raw.get("statusid")
    if not status_value and raw.get("complete") is not None:
        status_value = "complete" if _as_bool(raw.get("complete")) else "in_progress"
    filters["status"] = normalize_status(status_value)

    words_value = raw.get("words")
    words_text = str(words_value or "").strip().lower()
    if words_text:
        filters["words"] = _WORDS_TO_ID.get(
            words_text, words_text if words_text in _WORDS_TO_ID else ""
        )
        if filters["words"] == "" and words_text in {str(i) for i in range(1, 9)}:
            filters["words"] = words_text

    filters["sort"] = normalize_sort(
        raw.get("sort") if raw.get("sort") not in (None, "") else raw.get("sort_column")
    )

    character_values: list[str] = []
    character_values.extend(_as_list(raw.get("character_ids")))
    for key in (
        "characterid1",
        "characterid2",
        "characterid3",
        "characterid4",
        "c1",
        "c2",
        "c3",
        "c4",
    ):
        value = raw.get(key)
        if value and str(value).strip() not in {"", "0"}:
            character_values.append(str(value).strip())
    if not character_values:
        for value in _as_list(raw.get("character_names")):
            if value.isdigit():
                character_values.append(value)
    filters["character_ids"] = []
    for value in character_values:
        if value and value not in filters["character_ids"]:
            filters["character_ids"].append(value)
    filters["character_ids"] = filters["character_ids"][:4]

    format_value = str(raw.get("format_filter") or raw.get("formatid") or "any").strip().lower()
    format_map = {
        "any": "any",
        "0": "any",
        "1": "crossovers",
        "crossovers": "crossovers",
        "only_crossovers": "crossovers",
        "2": "no_crossovers",
        "no_crossovers": "no_crossovers",
        "exclude_crossovers": "no_crossovers",
    }
    filters["format_filter"] = format_map.get(format_value, "any")

    try:
        page = int(raw.get("page") or raw.get("ppage") or raw.get("p") or 1)
    except (TypeError, ValueError):
        page = 1
    filters["page"] = max(1, page)
    return filters


def _genre_id(value: str) -> str:
    text = str(value or "").strip()
    if text.isdigit():
        return text
    item = _GENRE_BY_NAME.get(text.lower())
    return item["id"] if item else ""


def build_search_url(filters: dict | None, base_url: str = FFN_BASE_URL) -> str:
    f = normalize_filters(filters)
    params: list[tuple[str, str]] = [
        ("ready", "1"),
        ("keywords", f["query"]),
        ("categoryid", f["category_id"] or "0"),
        ("type", "story"),
        ("match", f["match"] or "any"),
    ]
    genre_ids = [gid for gid in (_genre_id(name) for name in f["genres"]) if gid]
    params.append(("genreid1", genre_ids[0] if len(genre_ids) > 0 else "0"))
    params.append(("genreid2", genre_ids[1] if len(genre_ids) > 1 else "0"))
    params.append(("languageid", f["language_id"] or "0"))
    rating_value = f["rating"]
    if rating_value == "K-T":
        censor_id = "103"
    else:
        censor_id = _RATING_TO_CENSOR.get(rating_value, "0")
    params.append(("censorid", censor_id))
    params.append(("statusid", _STATUS_TO_ID.get(f["status"], "0")))
    if f["sort"] in {"dateupdate", "datesubmit"}:
        params.append(("sort", f["sort"]))
    params.append(("ppage", str(f["page"])))
    for index in range(4):
        value = f["character_ids"][index] if index < len(f["character_ids"]) else "0"
        params.append((f"characterid{index + 1}", value))
    params.append(("words", f["words"] or "0"))
    format_ids = {"any": "0", "crossovers": "1", "no_crossovers": "2"}
    params.append(("formatid", format_ids.get(f["format_filter"], "0")))
    return f"{base_url.rstrip('/')}/search/?{urlencode(params)}"


def build_category_url(filters: dict | None, base_url: str = FFN_BASE_URL) -> str:
    f = normalize_filters(filters)
    path = f["category_path"] or "/"
    params: list[tuple[str, str]] = []
    if f["sort"]:
        sort_ids = {
            "dateupdate": "1",
            "datesubmit": "2",
            "reviews": "3",
            "favs": "4",
            "follows": "5",
        }
        params.append(("srt", sort_ids.get(f["sort"], "1")))
    if f["rating"]:
        params.append(
            ("r", "103" if f["rating"] == "K-T" else _RATING_TO_CENSOR.get(f["rating"], "0"))
        )
    if f["words"]:
        params.append(("len", f["words"]))
    if f["language_id"]:
        params.append(("lan", f["language_id"]))
    if f["status"]:
        params.append(("s", _STATUS_TO_ID.get(f["status"], "0")))
    genre_ids = [gid for gid in (_genre_id(name) for name in f["genres"]) if gid]
    if len(genre_ids) > 0:
        params.append(("g1", genre_ids[0]))
    if len(genre_ids) > 1:
        params.append(("g2", genre_ids[1]))
    for index, cid in enumerate(f["character_ids"][:4], start=1):
        params.append((f"c{index}", cid))
    if f["page"] > 1:
        params.append(("p", str(f["page"])))
    query = urlencode(params)
    return f"{base_url.rstrip('/')}{path}?{query}"


def parse_url(url: str, base_url: str = FFN_BASE_URL) -> dict:
    raw = (url or "").strip()
    if not raw:
        raise InvalidURL("Please paste a FanFiction.Net URL.")
    if raw.startswith("/"):
        raw = base_url.rstrip("/") + raw
    elif "://" not in raw:
        raw = "https://" + raw
    parts = urlsplit(raw)
    host = (parts.hostname or "").lower()
    if host not in FFN_HOSTS:
        raise InvalidURL("That URL does not point to fanfiction.net.")

    path = parts.path.rstrip("/")
    work_match = re.match(r"^/s/(\d+)(?:/(\d+))?(?:/[^/]*)?$", path, re.I)
    if work_match:
        result: dict = {"kind": "work", "source": "ffn", "work_id": int(work_match.group(1))}
        if work_match.group(2):
            result["chapter"] = int(work_match.group(2))
        return result

    query = parse_qs(parts.query, keep_blank_values=False)
    flat = {key: values[0] for key, values in query.items() if values}

    category_match = re.match(
        r"^/(book|anime|cartoon|comic|game|misc|movie|play|tv)/([^/]+)$", path, re.I
    )
    if category_match:
        section = category_match.group(1).lower()
        slug = unquote(category_match.group(2))
        category_path = f"/{section}/{category_match.group(2)}/"
        raw_filters: dict = {
            "kind": "search",
            "source": "ffn",
            "category_path": category_path,
            "fandom_names": [slug.replace("-", " ")],
        }
        if "srt" in flat:
            raw_filters["sort"] = flat["srt"]
        if "r" in flat:
            raw_filters["rating"] = flat["r"]
        if "len" in flat:
            raw_filters["words"] = flat["len"]
        if "lan" in flat:
            raw_filters["language_id"] = flat["lan"]
        if "s" in flat:
            raw_filters["status"] = flat["s"]
        if "p" in flat:
            raw_filters["page"] = flat["p"]
        genres = []
        for key in ("g1", "g2"):
            if flat.get(key) and flat[key] not in {"0", ""}:
                genres.append(flat[key])
        raw_filters["genres"] = genres
        character_ids = [
            flat[key] for key in ("c1", "c2", "c3", "c4") if flat.get(key) and flat[key] != "0"
        ]
        raw_filters["character_ids"] = character_ids
        normalized = normalize_filters(raw_filters)
        normalized["kind"] = "search"
        return normalized

    if path in {"/search", ""} or path.startswith("/search/"):
        if flat.get("type") and flat.get("type").lower() != "story":
            raise InvalidURL("Only FanFiction.Net story searches are supported.")
        raw_filters = {
            "kind": "search",
            "source": "ffn",
            "query": flat.get("keywords", ""),
            "category_id": flat.get("categoryid", ""),
            "match": flat.get("match", "any"),
            "language_id": flat.get("languageid", ""),
            "rating": flat.get("censorid", ""),
            "status": flat.get("statusid", ""),
            "words": flat.get("words", ""),
            "sort": flat.get("sort", ""),
            "page": flat.get("ppage") or flat.get("page") or 1,
            "format_filter": flat.get("formatid", "any"),
        }
        genres = []
        for key in ("genreid1", "genreid2"):
            if flat.get(key) and flat[key] != "0":
                genres.append(flat[key])
        raw_filters["genres"] = genres
        character_ids = []
        for key in ("characterid1", "characterid2", "characterid3", "characterid4"):
            if flat.get(key) and flat[key] != "0":
                character_ids.append(flat[key])
        raw_filters["character_ids"] = character_ids
        normalized = normalize_filters(raw_filters)
        normalized["kind"] = "search"
        return normalized

    raise InvalidURL("That URL is not a supported FanFiction.Net story, search, or category URL.")


def category_id_from_html(html: str) -> str | None:
    match = re.search(r"cid1(?:=|':\s*|:\s*)['\"]?(\d+)", html or "")
    return match.group(1) if match else None


def option_metadata() -> dict:
    return {
        "source": "ffn",
        "formats": FFN_FORMATS,
        "ratings": FFN_RATINGS,
        "statuses": FFN_STATUS_FILTERS,
        "word_filters": FFN_WORD_FILTERS,
        "genres": FFN_GENRES,
        "languages": [
            {"id": item["id"], "code": item["code"], "name": item["name"]} for item in FFN_LANGUAGES
        ],
        "sort_columns": FFN_SORT_FILTERS,
        "sort_directions": [{"value": "", "label": "Default"}],
        "match": [
            {"value": "any", "label": "Any"},
            {"value": "title", "label": "Title"},
            {"value": "summary", "label": "Summary"},
        ],
    }
