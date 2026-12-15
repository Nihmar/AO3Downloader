from __future__ import annotations


class AO3Error(Exception):
    """Base class for errors returned by the AO3 client."""


class AO3Unavailable(AO3Error):
    """AO3 is temporarily unavailable, slow, or returned a server error."""


class AO3RateLimited(AO3Error):
    """AO3 rate-limited our requests (HTTP 429)."""


class AO3AuthError(AO3Error):
    """Authentication with AO3 failed."""


class LoginRequiredError(AO3AuthError):
    """The requested work is restricted to logged-in users."""


class WorkNotFoundError(AO3Error):
    """The work could not be found."""


class DownloadError(AO3Error):
    """A work file could not be downloaded."""


class InvalidURL(AO3Error):
    """The supplied URL could not be parsed as an AO3 search/work URL."""
