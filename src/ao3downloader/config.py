from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

_IS_WINDOWS = os.name == "nt"

DEFAULT_USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/124.0 Safari/537.36 "
    "AO3Downloader/0.1 (+https://github.com/Nihmar/AO3Downloader)"
)


def _env(name: str, default: str) -> str:
    return os.environ.get(name, default)


def _env_int(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, default))
    except ValueError:
        return default


def _env_float(name: str, default: float) -> float:
    try:
        return float(os.environ.get(name, default))
    except ValueError:
        return default


def _env_bool(name: str, default: bool) -> bool:
    raw = os.environ.get(name)
    if raw is None:
        return default
    return raw.strip().lower() in {"1", "true", "yes", "on"}


RUNTIME_NUMERIC_BOUNDS: dict[str, tuple[type, float, float, str]] = {
    "min_interval": (float, 1.0, 300.0, "AO3 request spacing (seconds)"),
    "timeout": (float, 1.0, 600.0, "Request timeout (seconds)"),
    "retries": (int, 0, 10, "Retries"),
    "concurrency": (int, 1, 32, "Parallel works per job"),
    "job_workers": (int, 1, 32, "Parallel background jobs"),
    "bulk_limit": (int, 1, 100000, "Bulk default results"),
    "bulk_max": (int, 1, 100000, "Max works per download job"),
    "bulk_collect_max": (int, 1, 1000000, "Max results per bulk collect"),
    "ffn_min_interval": (float, 1.0, 300.0, "FanFiction.Net request spacing (seconds)"),
    "ffn_timeout": (float, 1.0, 600.0, "FanFiction.Net request timeout (seconds)"),
    "ffn_retries": (int, 0, 10, "FanFiction.Net retries"),
    "ffn_concurrency": (int, 1, 32, "Parallel FanFiction.Net works per job"),
    "ffn_job_workers": (int, 1, 32, "Parallel FanFiction.Net background jobs"),
    "wattpad_min_interval": (float, 1.0, 300.0, "Wattpad request spacing (seconds)"),
    "wattpad_timeout": (float, 1.0, 600.0, "Wattpad request timeout (seconds)"),
    "wattpad_retries": (int, 0, 10, "Wattpad retries"),
    "wattpad_concurrency": (int, 1, 32, "Parallel Wattpad works per job"),
    "wattpad_job_workers": (int, 1, 32, "Parallel Wattpad background jobs"),
}
RUNTIME_FIELDS: list[str] = [*RUNTIME_NUMERIC_BOUNDS, "user_agent"]

_RUNTIME_ALIASES = {
    "source:ao3:min_interval": "min_interval",
    "source:ao3:timeout": "timeout",
    "source:ao3:retries": "retries",
    "source:ao3:concurrency": "concurrency",
    "source:ao3:job_workers": "job_workers",
    "source:ffn:min_interval": "ffn_min_interval",
    "source:ffn:timeout": "ffn_timeout",
    "source:ffn:retries": "ffn_retries",
    "source:ffn:concurrency": "ffn_concurrency",
    "source:ffn:job_workers": "ffn_job_workers",
    "source:wattpad:min_interval": "wattpad_min_interval",
    "source:wattpad:timeout": "wattpad_timeout",
    "source:wattpad:retries": "wattpad_retries",
    "source:wattpad:concurrency": "wattpad_concurrency",
    "source:wattpad:job_workers": "wattpad_job_workers",
}


def runtime_settings_dict(settings: Settings) -> dict:
    return {field: getattr(settings, field) for field in RUNTIME_FIELDS}


def merge_runtime_settings(settings: Settings, updates: dict | None) -> None:
    """Validate and apply editable runtime settings onto ``settings``."""
    if not updates:
        return
    candidate = runtime_settings_dict(settings)
    for field, raw in updates.items():
        field = _RUNTIME_ALIASES.get(field, field)
        if field not in candidate or raw is None:
            continue
        if field == "user_agent":
            text = str(raw).strip()
            if not text:
                raise ValueError("User-Agent cannot be empty.")
            if len(text) > 500:
                raise ValueError("User-Agent is too long (maximum 500 characters).")
            candidate[field] = text
            continue
        caster, minimum, maximum, label = RUNTIME_NUMERIC_BOUNDS[field]
        if isinstance(raw, bool):
            raise ValueError(f"{label} must be a number.")
        try:
            number = caster(raw)
        except (TypeError, ValueError, OverflowError) as exc:
            raise ValueError(f"{label} must be a number.") from exc
        if not minimum <= number <= maximum:
            raise ValueError(f"{label} must be between {minimum:g} and {maximum:g}.")
        candidate[field] = number
    if candidate["bulk_collect_max"] < candidate["bulk_max"]:
        raise ValueError(
            "Max results per bulk collect must be at least Max works per download job."
        )
    if candidate["bulk_limit"] > candidate["bulk_collect_max"]:
        raise ValueError("Bulk default results cannot exceed Max results per bulk collect.")
    for field, value in candidate.items():
        setattr(settings, field, value)


def default_data_dir() -> Path:
    if _IS_WINDOWS:
        local_app_data = os.environ.get("LOCALAPPDATA")
        base = (
            Path(local_app_data).expanduser()
            if local_app_data
            else Path.home() / "AppData" / "Local"
        )
        return base / "ao3downloader"
    xdg = os.environ.get("XDG_DATA_HOME")
    base = Path(xdg).expanduser() if xdg else Path.home() / ".local" / "share"
    return base / "ao3downloader"


@dataclass
class Settings:
    data_dir: Path
    host: str = "0.0.0.0"
    port: int = 8000
    min_interval: float = 5.0
    timeout: float = 40.0
    retries: int = 2
    concurrency: int = 2
    job_workers: int = 2
    bulk_limit: int = 50
    bulk_max: int = 200
    bulk_collect_max: int = 10000
    user_agent: str = DEFAULT_USER_AGENT
    ao3_base_url: str = "https://archiveofourown.org"
    ffn_enabled: bool = False
    ffn_base_url: str = "https://www.fanfiction.net"
    ffn_min_interval: float = 5.0
    ffn_timeout: float = 40.0
    ffn_retries: int = 2
    ffn_concurrency: int = 2
    ffn_job_workers: int = 2
    wattpad_enabled: bool = True
    wattpad_base_url: str = "https://www.wattpad.com"
    wattpad_min_interval: float = 5.0
    wattpad_timeout: float = 40.0
    wattpad_retries: int = 2
    wattpad_concurrency: int = 2
    wattpad_job_workers: int = 2

    @property
    def db_path(self) -> Path:
        return self.data_dir / "library.db"

    @property
    def downloads_dir(self) -> Path:
        return self.data_dir / "downloads"

    @classmethod
    def from_env(cls) -> Settings:
        data_dir = Path(_env("AO3_DATA_DIR", str(default_data_dir()))).expanduser()
        bulk_max = max(1, _env_int("AO3_BULK_MAX", 200))
        bulk_collect_max = max(bulk_max, _env_int("AO3_BULK_COLLECT_MAX", 10000))
        settings = cls(
            data_dir=data_dir,
            host=_env("AO3_HOST", "0.0.0.0"),
            port=_env_int("AO3_PORT", 8000),
            min_interval=max(1.0, _env_float("AO3_MIN_INTERVAL", 5.0)),
            timeout=_env_float("AO3_TIMEOUT", 40.0),
            retries=_env_int("AO3_RETRIES", 2),
            concurrency=max(1, _env_int("AO3_CONCURRENCY", 2)),
            job_workers=max(1, _env_int("AO3_JOB_WORKERS", 2)),
            bulk_limit=_env_int("AO3_BULK_LIMIT", 50),
            bulk_max=bulk_max,
            bulk_collect_max=bulk_collect_max,
            user_agent=_env("AO3_USER_AGENT", DEFAULT_USER_AGENT),
            ao3_base_url=_env("AO3_BASE_URL", "https://archiveofourown.org").rstrip("/"),
            ffn_enabled=_env_bool("FFN_ENABLED", False),
            ffn_base_url=_env("FFN_BASE_URL", "https://www.fanfiction.net").rstrip("/"),
            ffn_min_interval=max(1.0, _env_float("FFN_MIN_INTERVAL", 5.0)),
            ffn_timeout=_env_float("FFN_TIMEOUT", 40.0),
            ffn_retries=_env_int("FFN_RETRIES", 2),
            ffn_concurrency=max(1, _env_int("FFN_CONCURRENCY", 2)),
            ffn_job_workers=max(1, _env_int("FFN_JOB_WORKERS", 2)),
            wattpad_enabled=_env_bool("WATTPAD_ENABLED", True),
            wattpad_base_url=_env("WATTPAD_BASE_URL", "https://www.wattpad.com").rstrip("/"),
            wattpad_min_interval=max(1.0, _env_float("WATTPAD_MIN_INTERVAL", 5.0)),
            wattpad_timeout=_env_float("WATTPAD_TIMEOUT", 40.0),
            wattpad_retries=_env_int("WATTPAD_RETRIES", 2),
            wattpad_concurrency=max(1, _env_int("WATTPAD_CONCURRENCY", 2)),
            wattpad_job_workers=max(1, _env_int("WATTPAD_JOB_WORKERS", 2)),
        )
        # Keep env values inside the bounds the settings API enforces; otherwise
        # saving or resetting the settings later fails validation.
        for field, (_caster, low, high, _label) in RUNTIME_NUMERIC_BOUNDS.items():
            setattr(settings, field, type(low)(min(max(getattr(settings, field), low), high)))
        settings.bulk_limit = min(settings.bulk_limit, settings.bulk_collect_max)
        return settings

    def ensure_dirs(self) -> None:
        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.downloads_dir.mkdir(parents=True, exist_ok=True)
