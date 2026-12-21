"""Source adapters for supported fanfiction sites."""

from .ao3_adapter import AO3SourceClient
from .base import SourceCapabilities, SourceClient
from .ffn import FFNBlockedError, FFNClient, FFNError, parse_ffn_html
from .registry import SourceNotAvailableError, SourceRegistry, normalize_source_id
from .wattpad import WattpadBlockedError, WattpadClient, WattpadError, parse_wattpad_html

__all__ = [
    "AO3SourceClient",
    "FFNBlockedError",
    "FFNClient",
    "FFNError",
    "SourceCapabilities",
    "SourceClient",
    "SourceNotAvailableError",
    "SourceRegistry",
    "WattpadBlockedError",
    "WattpadClient",
    "WattpadError",
    "normalize_source_id",
    "parse_ffn_html",
    "parse_wattpad_html",
]
