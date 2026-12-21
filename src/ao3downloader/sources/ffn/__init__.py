"""FanFiction.Net source adapter."""

from .book import build_assembled_html, parse_ffn_html
from .client import FFNClient
from .errors import FFNBlockedError, FFNError, FFNParseError
from .filters import (
    FFN_BASE_URL,
    FFN_FORMATS,
    build_category_url,
    build_search_url,
    normalize_filters,
    option_metadata,
    parse_url,
)
from .parsers import (
    parse_category_catalog,
    parse_chapter_page,
    parse_search_page,
    parse_story_page,
)

__all__ = [
    "FFNBlockedError",
    "FFNClient",
    "FFNError",
    "FFNParseError",
    "build_assembled_html",
    "parse_ffn_html",
    "FFN_BASE_URL",
    "FFN_FORMATS",
    "build_category_url",
    "build_search_url",
    "normalize_filters",
    "option_metadata",
    "parse_category_catalog",
    "parse_chapter_page",
    "parse_search_page",
    "parse_story_page",
    "parse_url",
]
