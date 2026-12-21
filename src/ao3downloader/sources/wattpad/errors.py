from __future__ import annotations

from ...ao3.errors import AO3Error, AO3Unavailable


class WattpadError(AO3Error):
    """Base class for Wattpad client errors."""


class WattpadBlockedError(AO3Unavailable):
    """Wattpad blocked the request or presented an anti-bot challenge."""


class WattpadParseError(WattpadError):
    """Wattpad returned a response that could not be parsed."""
