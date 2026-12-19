from __future__ import annotations

from ...ao3.errors import AO3Error, AO3Unavailable


class FFNError(AO3Error):
    """Base class for FanFiction.Net client errors."""


class FFNBlockedError(AO3Unavailable):
    """FanFiction.Net presented an anti-bot challenge or denied access."""


class FFNParseError(FFNError):
    """FanFiction.Net returned HTML that could not be parsed."""
