"""Wattpad source adapter."""

from .book import build_assembled_html, parse_wattpad_html
from .client import WattpadClient
from .errors import WattpadBlockedError, WattpadError, WattpadParseError
from .filters import (
    WATTPAD_BASE_URL,
    WATTPAD_CATEGORIES,
    WATTPAD_FORMATS,
    build_search_url,
    normalize_filters,
    option_metadata,
    parse_url,
)

__all__ = [
    "WATTPAD_BASE_URL",
    "WATTPAD_CATEGORIES",
    "WATTPAD_FORMATS",
    "WattpadBlockedError",
    "WattpadClient",
    "WattpadError",
    "WattpadParseError",
    "build_assembled_html",
    "build_search_url",
    "normalize_filters",
    "option_metadata",
    "parse_url",
    "parse_wattpad_html",
]
