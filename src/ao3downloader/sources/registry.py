"""Source registry: configured source clients + capability metadata."""

from __future__ import annotations

from ..ao3.filters import FORMATS as AO3_FORMATS
from ..ao3.filters import option_metadata as ao3_option_metadata
from ..config import Settings
from .ao3_adapter import AO3SourceClient
from .base import SourceCapabilities, SourceClient
from .ffn import FFNClient
from .ffn.filters import FFN_FORMATS
from .ffn.filters import option_metadata as ffn_option_metadata
from .wattpad import WATTPAD_FORMATS, WattpadClient
from .wattpad.filters import option_metadata as wattpad_option_metadata

SOURCE_IDS = ("ao3", "ffn", "wattpad")


class SourceNotAvailableError(ValueError):
    """The requested source is unknown or disabled."""


def normalize_source_id(source: str | None) -> str:
    value = str(source or "ao3").strip().lower()
    if value not in SOURCE_IDS:
        raise SourceNotAvailableError(f"Unknown source: {source}")
    return value


class SourceRegistry:
    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.ao3 = AO3SourceClient(settings)
        self.ffn: FFNClient | None = FFNClient(settings) if settings.ffn_enabled else None
        self.wattpad: WattpadClient | None = (
            WattpadClient(settings) if getattr(settings, "wattpad_enabled", True) else None
        )
        self.clients: dict[str, SourceClient] = {"ao3": self.ao3}
        if self.ffn is not None:
            self.clients["ffn"] = self.ffn
        if self.wattpad is not None:
            self.clients["wattpad"] = self.wattpad
        self.entries: dict[str, dict] = {
            "ao3": {
                "id": "ao3",
                "name": "Archive of Our Own",
                "enabled": True,
                "formats": list(AO3_FORMATS),
                "capabilities": {
                    "search": True,
                    "bulk": True,
                    "autocomplete": True,
                    "auth": True,
                    "chapter_progress": False,
                },
                "default_formats": ["html"],
                "filter_options": ao3_option_metadata(),
            },
            "ffn": {
                "id": "ffn",
                "name": "FanFiction.Net",
                "enabled": bool(settings.ffn_enabled),
                "formats": list(FFN_FORMATS),
                "capabilities": {
                    "search": True,
                    "bulk": True,
                    "autocomplete": True,
                    "auth": False,
                    "chapter_progress": True,
                },
                "default_formats": ["html"],
                "filter_options": ffn_option_metadata(),
            },
            "wattpad": {
                "id": "wattpad",
                "name": "Wattpad",
                "enabled": bool(getattr(settings, "wattpad_enabled", True)),
                "formats": list(WATTPAD_FORMATS),
                "capabilities": {
                    "search": True,
                    "bulk": True,
                    "autocomplete": False,
                    "auth": False,
                    "chapter_progress": True,
                },
                "default_formats": ["html"],
                "filter_options": wattpad_option_metadata(),
            },
        }

    def get(self, source: str | None = "ao3", *, require_enabled: bool = True) -> SourceClient:
        source = normalize_source_id(source)
        entry = self.entries[source]
        if require_enabled and not entry["enabled"]:
            raise SourceNotAvailableError(
                f"{entry['name']} support is disabled. Set {source.upper()}_ENABLED=true on the "
                "server to enable it."
            )
        client = self.clients.get(source)
        if client is None:
            raise SourceNotAvailableError(f"Source {source} is not available.")
        return client

    def entry(self, source: str | None = "ao3") -> dict:
        return self.entries[normalize_source_id(source)]

    def capabilities(self, source: str | None) -> SourceCapabilities:
        client = self.clients.get(normalize_source_id(source))
        if client is not None:
            return client.capabilities
        source = normalize_source_id(source)
        return SourceCapabilities(
            search=True,
            bulk=True,
            autocomplete=False,
            auth=False,
            formats=tuple(WATTPAD_FORMATS if source == "wattpad" else FFN_FORMATS),
        )

    def metadata(self) -> list[dict]:
        settings = self.settings
        entries: list[dict] = []
        for source in SOURCE_IDS:
            base = dict(self.entries[source])
            if source == "ao3":
                base.update(
                    {
                        "min_interval": settings.min_interval,
                        "timeout": settings.timeout,
                        "retries": settings.retries,
                        "concurrency": settings.concurrency,
                        "job_workers": settings.job_workers,
                    }
                )
            elif source == "ffn":
                base.update(
                    {
                        "min_interval": settings.ffn_min_interval,
                        "timeout": settings.ffn_timeout,
                        "retries": settings.ffn_retries,
                        "concurrency": settings.ffn_concurrency,
                        "job_workers": settings.ffn_job_workers,
                    }
                )
            else:
                base.update(
                    {
                        "min_interval": settings.wattpad_min_interval,
                        "timeout": settings.wattpad_timeout,
                        "retries": settings.wattpad_retries,
                        "concurrency": settings.wattpad_concurrency,
                        "job_workers": settings.wattpad_job_workers,
                    }
                )
            base.update(
                {
                    "bulk_limit": settings.bulk_limit,
                    "bulk_max": settings.bulk_max,
                    "bulk_collect_max": settings.bulk_collect_max,
                }
            )
            entries.append(base)
        return entries

    def close(self) -> None:
        for client in self.clients.values():
            try:
                client.close()
            except Exception:  # pragma: no cover
                pass
