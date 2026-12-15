from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

DEFAULT_USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/124.0 Safari/537.36 AO3Downloader/0.1"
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


def default_data_dir() -> Path:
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
        return cls(
            data_dir=data_dir,
            host=_env("AO3_HOST", "0.0.0.0"),
            port=_env_int("AO3_PORT", 8000),
            min_interval=_env_float("AO3_MIN_INTERVAL", 5.0),
            timeout=_env_float("AO3_TIMEOUT", 40.0),
            retries=_env_int("AO3_RETRIES", 2),
            concurrency=max(1, _env_int("AO3_CONCURRENCY", 2)),
            job_workers=max(1, _env_int("AO3_JOB_WORKERS", 2)),
            bulk_limit=_env_int("AO3_BULK_LIMIT", 50),
            bulk_max=bulk_max,
            bulk_collect_max=bulk_collect_max,
            user_agent=_env("AO3_USER_AGENT", DEFAULT_USER_AGENT),
            ao3_base_url=_env("AO3_BASE_URL", "https://archiveofourown.org").rstrip("/"),
        )

    def ensure_dirs(self) -> None:
        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.downloads_dir.mkdir(parents=True, exist_ok=True)
