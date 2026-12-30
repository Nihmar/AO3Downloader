from __future__ import annotations

import logging
import os
import re
import shutil
import tempfile
import threading
import zipfile
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Annotated, Literal
from urllib.parse import quote

from fastapi import Body, FastAPI, HTTPException, Query
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, ConfigDict, Field
from starlette.background import BackgroundTask

from . import __version__, db
from .ao3 import (
    AO3Error,
    AO3RateLimited,
    AO3Unavailable,
    InvalidURL,
    LoginRequiredError,
    WorkNotFoundError,
    option_metadata,
    parse_search_url,
)
from .ao3.book import parse_ao3_html
from .ao3.errors import AO3AuthError
from .config import Settings, merge_runtime_settings, runtime_settings_dict
from .jobs import (
    DownloadManager,
    cancel_job,
    clear_finished_jobs,
    count_jobs,
    get_job,
    list_jobs,
)
from .library import storage, store
from .library.epub import EpubConversionError, EpubImageFetcher, convert_work_to_epub
from .library.paths import safe_join, sanitize_component
from .library.reader_images import collect_image_sources, fetch_reader_image
from .sources import SourceNotAvailableError, SourceRegistry, normalize_source_id
from .sources.ffn.book import parse_ffn_html
from .sources.ffn.filters import parse_url as parse_ffn_url
from .sources.wattpad.book import parse_wattpad_html
from .sources.wattpad.filters import parse_url as parse_wattpad_url

logger = logging.getLogger(__name__)
STATIC_DIR = Path(__file__).parent / "static"

MEDIA_TYPES = {
    "html": "text/html; charset=utf-8",
    "pdf": "application/pdf",
    "epub": "application/epub+zip",
    "mobi": "application/x-mobipocket-ebook",
    "azw3": "application/vnd.amazon.ebook",
}
INLINE_FORMATS = {"html", "pdf"}


class LoginRequest(BaseModel):
    username: str
    password: str


class CookieRequest(BaseModel):
    cookie: str


class UrlRequest(BaseModel):
    url: str


# Without this browsers guess how long to keep app.js and miss new versions.
_REVALIDATE = {"Cache-Control": "no-cache"}


class _RevalidatedStaticFiles(StaticFiles):
    def file_response(self, *args, **kwargs):
        response = super().file_response(*args, **kwargs)
        response.headers.update(_REVALIDATE)
        return response


class DownloadItemRequest(BaseModel):
    source: str | None = None
    id: int | None = None
    work_id: int | None = None
    title: str | None = None


class DownloadRequest(BaseModel):
    work_ids: list[int] = Field(default_factory=list)
    items: list[DownloadItemRequest] | None = None
    formats: list[str] = Field(default_factory=lambda: ["html"])
    titles: dict[str, str] = Field(default_factory=dict)
    source: str = "ao3"


class BulkDownloadRequest(BaseModel):
    filters: dict = Field(default_factory=dict)
    formats: list[str] = Field(default_factory=lambda: ["html"])
    limit: int | None = None
    offset: int = 0
    skip_existing: bool = False
    source: str = "ao3"


class UpdateRequest(BaseModel):
    work_ids: list[int] = Field(default_factory=list)
    items: list[DownloadItemRequest] | None = None
    force: bool = False
    source: str = "ao3"
    # Every work in progress in the library (optionally only of ``only_source``).
    all_incomplete: bool = False
    only_source: str | None = None


class MoveJobRequest(BaseModel):
    direction: Literal["up", "down"]


class PresetRequest(BaseModel):
    name: str
    filters: dict = Field(default_factory=dict)
    source: str = "ao3"


class LibrarySearchRequest(BaseModel):
    filters: dict = Field(default_factory=dict)
    page: int = 1
    per_page: int = 20
    source: str | None = None


class ConvertRequest(BaseModel):
    work_ids: list[int] | None = None
    items: list[DownloadItemRequest] | None = None
    source: str | None = None
    all: bool = False
    force: bool = False


class ExportRequest(BaseModel):
    work_ids: list[int] = Field(default_factory=list)
    items: list[DownloadItemRequest] | None = None
    source: str = "ao3"
    format: str = "html"
    flat: bool = False


class ProgressRequest(BaseModel):
    chapter_index: int = 0
    scroll_percent: float = 0.0
    chapter_title: str | None = None


class RuntimeSettingsRequest(BaseModel):
    model_config = ConfigDict(extra="allow")

    min_interval: float | None = None
    timeout: float | None = None
    retries: int | None = None
    concurrency: int | None = None
    job_workers: int | None = None
    bulk_limit: int | None = None
    bulk_max: int | None = None
    bulk_collect_max: int | None = None
    user_agent: str | None = None
    ffn_min_interval: float | None = None
    ffn_timeout: float | None = None
    ffn_retries: int | None = None
    ffn_concurrency: int | None = None
    ffn_job_workers: int | None = None
    wattpad_min_interval: float | None = None
    wattpad_timeout: float | None = None
    wattpad_retries: int | None = None
    wattpad_concurrency: int | None = None
    wattpad_job_workers: int | None = None


def _public_work(work: dict) -> dict:
    source = work.get("source") or "ao3"
    work_id = work["id"]
    files = []
    for file in work.get("files", []):
        fmt = file["format"]
        if source == "ao3":
            base = f"/api/library/works/{work_id}"
        else:
            base = f"/api/library/works/{source}/{work_id}"
        files.append(
            {
                **file,
                "source": source,
                "open_url": f"{base}/files/{fmt}",
                "download_url": f"{base}/files/{fmt}?download=1",
            }
        )
    result = dict(work)
    result["source"] = source
    result["files"] = files
    result["reading_status"] = store.reading_status(work)
    return result


def _job_response(jobs: list[dict]) -> dict:
    if len(jobs) == 1:
        return jobs[0]
    result = dict(jobs[0])
    result["jobs"] = jobs
    return result


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings.from_env()
    settings.ensure_dirs()
    db.init_db(settings.db_path)

    with db.connect(settings.db_path) as conn:
        saved_runtime = db.json_loads(store.get_setting(conn, "runtime_settings"), {})
    try:
        merge_runtime_settings(settings, saved_runtime)
    except ValueError as exc:
        logger.warning("Ignoring invalid saved runtime settings: %s", exc)

    registry = SourceRegistry(settings)
    client = registry.ao3
    with db.connect(settings.db_path) as conn:
        saved_auth = db.json_loads(store.get_setting(conn, "auth:ao3"), {})
        if isinstance(saved_auth, dict) and (
            saved_auth.get("cookies") or saved_auth.get("username")
        ):
            cookies = saved_auth.get("cookies") or []
            username = saved_auth.get("username")
        else:
            cookies = db.json_loads(store.get_setting(conn, "ao3_cookies"), [])
            username = store.get_setting(conn, "ao3_username")
    if cookies:
        client.load_cookies(cookies)
    if username:
        client.username = username

    manager = DownloadManager(settings, clients=registry.clients)

    # Export ZIPs left behind by a crash or an interrupted transfer.
    for stale in (settings.data_dir / "tmp").glob("export-*.zip"):
        stale.unlink(missing_ok=True)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        # In the background: checking a large library takes a few seconds.
        threading.Thread(target=manager.submit_compress, name="find-unzipped", daemon=True).start()
        yield
        manager.stop()
        registry.close()

    app = FastAPI(title="AO3Downloader", version=__version__, lifespan=lifespan)
    app.state.settings = settings
    app.state.client = client
    app.state.clients = registry.clients
    app.state.registry = registry
    app.state.manager = manager

    # ------------------------------------------------------------- handlers
    @app.exception_handler(AO3RateLimited)
    async def rate_limit_handler(_request, exc):
        return JSONResponse({"detail": str(exc)}, status_code=429)

    @app.exception_handler(AO3Unavailable)
    async def unavailable_handler(_request, exc):
        return JSONResponse({"detail": str(exc)}, status_code=503)

    @app.exception_handler(LoginRequiredError)
    async def login_required_handler(_request, exc):
        return JSONResponse({"detail": str(exc)}, status_code=401)

    @app.exception_handler(AO3AuthError)
    async def auth_error_handler(_request, exc):
        return JSONResponse({"detail": str(exc)}, status_code=401)

    @app.exception_handler(WorkNotFoundError)
    async def not_found_handler(_request, exc):
        return JSONResponse({"detail": str(exc)}, status_code=404)

    @app.exception_handler(InvalidURL)
    async def invalid_url_handler(_request, exc):
        return JSONResponse({"detail": str(exc)}, status_code=400)

    @app.exception_handler(AO3Error)
    async def ao3_error_handler(_request, exc):
        return JSONResponse({"detail": str(exc)}, status_code=502)

    @app.exception_handler(SourceNotAvailableError)
    async def source_not_available_handler(_request, exc):
        return JSONResponse({"detail": str(exc)}, status_code=400)

    @app.exception_handler(OverflowError)
    async def overflow_handler(_request, _exc):
        # e.g. a work ID larger than SQLite's 64-bit integers.
        return JSONResponse({"detail": "Number out of range."}, status_code=400)

    @app.exception_handler(RequestValidationError)
    async def validation_handler(_request, exc):
        return JSONResponse({"detail": str(exc)}, status_code=422)

    # ----------------------------------------------------------------- meta
    def _meta_payload() -> dict:
        data = option_metadata()
        data.update(
            {
                "version": __version__,
                "host": settings.host,
                "port": settings.port,
                "data_dir": str(settings.data_dir),
                "downloads_dir": str(settings.downloads_dir),
                "bulk_limit": settings.bulk_limit,
                "bulk_max": settings.bulk_max,
                "bulk_collect_max": settings.bulk_collect_max,
                "concurrency": settings.concurrency,
                "job_workers": settings.job_workers,
                "min_interval": settings.min_interval,
                "timeout": settings.timeout,
                "retries": settings.retries,
                "user_agent": settings.user_agent,
                "default_formats": ["html"],
                "ffn_enabled": settings.ffn_enabled,
                "ffn_min_interval": settings.ffn_min_interval,
                "ffn_timeout": settings.ffn_timeout,
                "ffn_retries": settings.ffn_retries,
                "ffn_concurrency": settings.ffn_concurrency,
                "ffn_job_workers": settings.ffn_job_workers,
                "wattpad_enabled": settings.wattpad_enabled,
                "wattpad_min_interval": settings.wattpad_min_interval,
                "wattpad_timeout": settings.wattpad_timeout,
                "wattpad_retries": settings.wattpad_retries,
                "wattpad_concurrency": settings.wattpad_concurrency,
                "wattpad_job_workers": settings.wattpad_job_workers,
                "sources": registry.metadata(),
            }
        )
        return data

    def _apply_runtime_services() -> None:
        client.base_headers["User-Agent"] = settings.user_agent
        client.limiter.set_interval(settings.min_interval)
        manager.set_job_workers(settings.job_workers)
        if registry.ffn is not None:
            registry.ffn.base_headers["User-Agent"] = settings.user_agent
            registry.ffn.limiter.set_interval(settings.ffn_min_interval)
            manager.set_source_job_workers("ffn", settings.ffn_job_workers)
        if registry.wattpad is not None:
            registry.wattpad.base_headers["User-Agent"] = settings.user_agent
            registry.wattpad.limiter.set_interval(settings.wattpad_min_interval)
            manager.set_source_job_workers("wattpad", settings.wattpad_job_workers)

    def _persist_runtime_settings() -> None:
        with db.connect(settings.db_path) as conn:
            store.set_setting(
                conn, "runtime_settings", db.json_dumps(runtime_settings_dict(settings))
            )

    @app.get("/api/meta")
    def meta():
        return _meta_payload()

    @app.get("/api/settings")
    def settings_get():
        return {
            "runtime": runtime_settings_dict(settings),
            "read_only": {
                "version": __version__,
                "host": settings.host,
                "port": settings.port,
                "data_dir": str(settings.data_dir),
                "downloads_dir": str(settings.downloads_dir),
                "ao3_base_url": settings.ao3_base_url,
                "ffn_enabled": settings.ffn_enabled,
                "ffn_base_url": settings.ffn_base_url,
                "wattpad_enabled": settings.wattpad_enabled,
                "wattpad_base_url": settings.wattpad_base_url,
            },
        }

    @app.put("/api/settings")
    def settings_update(payload: RuntimeSettingsRequest):
        updates = payload.model_dump(exclude_none=True)
        try:
            merge_runtime_settings(settings, updates)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        _apply_runtime_services()
        _persist_runtime_settings()
        return _meta_payload()

    @app.post("/api/settings/reset")
    def settings_reset():
        defaults = Settings.from_env()
        merge_runtime_settings(settings, runtime_settings_dict(defaults))
        _apply_runtime_services()
        with db.connect(settings.db_path) as conn:
            store.delete_setting(conn, "runtime_settings")
        return _meta_payload()

    # ----------------------------------------------------------------- auth
    def _auth_status_for(source: str) -> dict:
        source = normalize_source_id(source)
        if source != "ao3":
            return {
                "authenticated": False,
                "username": None,
                "cookie_count": 0,
                "supported": False,
            }
        cookies = client.cookies_for_storage()
        return {
            "authenticated": bool(client.username),
            "username": client.username,
            "cookie_count": len(cookies),
            "supported": True,
        }

    def _auth_client_or_400(source: str):
        source = normalize_source_id(source)
        if source != "ao3":
            source_name = registry.entry(source).get("name") or source
            raise HTTPException(
                status_code=400,
                detail=f"{source_name} account login/session support is not available.",
            )
        return source, registry.get("ao3")

    def _persist_auth() -> None:
        cookies = client.cookies_for_storage()
        with db.connect(settings.db_path) as conn:
            store.set_setting(
                conn,
                "auth:ao3",
                db.json_dumps({"cookies": cookies, "username": client.username}),
            )
            store.set_setting(conn, "ao3_cookies", db.json_dumps(cookies))
            if client.username:
                store.set_setting(conn, "ao3_username", client.username)
            else:
                store.delete_setting(conn, "ao3_username")

    def _auth_status() -> dict:
        return _auth_status_for("ao3")

    @app.get("/api/auth/status")
    def auth_status():
        return _auth_status()

    @app.get("/api/auth/{source}/status")
    def auth_status_source(source: str):
        return _auth_status_for(source)

    @app.post("/api/auth/login")
    def auth_login(payload: LoginRequest):
        try:
            username = client.login(payload.username, payload.password)
        finally:
            # A failed login drops the previous session; keep the DB in step.
            _persist_auth()
        return {"authenticated": True, "username": username}

    @app.post("/api/auth/{source}/login")
    def auth_login_source(source: str, payload: LoginRequest):
        _auth_client_or_400(source)
        return auth_login(payload)

    @app.post("/api/auth/cookie")
    def auth_cookie(payload: CookieRequest):
        try:
            username = client.login_with_cookie(payload.cookie)
        finally:
            _persist_auth()
        return {"authenticated": True, "username": username}

    @app.post("/api/auth/{source}/cookie")
    def auth_cookie_source(source: str, payload: CookieRequest):
        _auth_client_or_400(source)
        return auth_cookie(payload)

    @app.post("/api/auth/verify")
    def auth_verify():
        if not client.cookies_for_storage():
            client.username = None
            _persist_auth()
            return _auth_status()
        client.verify_session()
        if not client.username:
            client.clear_session()
        _persist_auth()
        return _auth_status()

    @app.post("/api/auth/{source}/verify")
    def auth_verify_source(source: str):
        _auth_client_or_400(source)
        return auth_verify()

    @app.post("/api/auth/logout")
    def auth_logout():
        client.clear_session()
        _persist_auth()
        return _auth_status()

    @app.post("/api/auth/{source}/logout")
    def auth_logout_source(source: str):
        _auth_client_or_400(source)
        return auth_logout()

    # --------------------------------------------------------------- search
    def _split_search_body(body: dict | None) -> tuple[str, dict]:
        body = body or {}
        if isinstance(body.get("filters"), dict):
            filters = dict(body["filters"])
            source = str(body.get("source") or filters.get("source") or "ao3")
        else:
            filters = dict(body)
            source = str(filters.pop("source", None) or "ao3")
        filters.pop("source", None)
        return source.strip().lower(), filters

    @app.post("/api/search")
    def search(body: Annotated[dict | None, Body()] = None):
        source, filters = _split_search_body(body)
        source_client = registry.get(source)
        try:
            result = source_client.search(filters, priority="high")
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        result = dict(result)
        result["source"] = source
        result.setdefault("cached", False)
        works = result.get("works") or []
        with db.connect(settings.db_path) as conn:
            formats = store.formats_for_works(conn, source, [int(work["id"]) for work in works])
        # Copies: the client may keep these dicts in its search cache.
        result["works"] = [
            {**work, "library_formats": formats.get(int(work["id"]), [])} for work in works
        ]
        return result

    def _looks_like_ffn_url(raw: str) -> bool:
        text = (raw or "").strip()
        if not text:
            return False
        lowered = text.lower()
        if "fanfiction.net" in lowered:
            return True
        return bool(
            re.match(
                r"^/(?:s/\d+|search/?|(?:book|anime|cartoon|comic|game|misc|movie|play|tv)/[^/]+/?)"
                r"(?:[?#]|$)",
                text,
            )
        )

    def _looks_like_wattpad_url(raw: str) -> bool:
        text = (raw or "").strip()
        if not text:
            return False
        lowered = text.lower()
        if "wattpad.com" in lowered:
            return True
        return bool(re.match(r"^/(?:story/\d+|search)(?:[/?#]|$)", text))

    @app.post("/api/search/parse-url")
    def search_parse_url(payload: UrlRequest):
        try:
            if _looks_like_wattpad_url(payload.url):
                return parse_wattpad_url(payload.url)
            if _looks_like_ffn_url(payload.url):
                return parse_ffn_url(payload.url)
            return parse_search_url(payload.url)
        except ValueError as exc:  # urlsplit() rejects some malformed URLs
            raise HTTPException(status_code=400, detail=f"Invalid URL: {exc}") from exc

    @app.get("/api/autocomplete")
    def autocomplete(
        type: str = Query(default="fandom"),
        q: str = Query(default=""),
        kind: str | None = Query(default=None),
        term: str | None = Query(default=None),
        source: str = Query(default="ao3"),
    ):
        source_client = registry.get(source)
        actual_kind = kind or type
        actual_term = term if term is not None else q
        if not getattr(source_client.capabilities, "autocomplete", False):
            return {"results": [], "source": normalize_source_id(source)}
        results = source_client.autocomplete(actual_kind, actual_term)
        return {"results": results, "source": normalize_source_id(source)}

    def _work_payload(source: str, work_id: int, *, include_source: bool) -> dict:
        source = normalize_source_id(source)
        source_client = registry.get(source)
        data = source_client.fetch_work(work_id, priority="high")
        result = {
            "work": data["work"],
            "formats": data["formats"],
        }
        if include_source:
            result["source"] = source
        if source == "ffn":
            result["ffn_url"] = data.get("ffn_url")
            result["chapter_count"] = data.get("chapter_count", len(data.get("chapters") or []))
        elif source == "wattpad":
            result["wattpad_url"] = data.get("wattpad_url") or (data.get("work") or {}).get("url")
            result["chapter_count"] = data.get("chapter_count", len(data.get("chapters") or []))
            result["cover"] = data.get("cover") or (data.get("work") or {}).get("cover")
        else:
            result["ao3_url"] = data.get("ao3_url")
        return result

    @app.get("/api/sources/{source}/work/{work_id}")
    def source_work(source: str, work_id: int):
        return _work_payload(source, work_id, include_source=True)

    @app.get("/api/ao3/work/{work_id}")
    def ao3_work(work_id: int):
        return _work_payload("ao3", work_id, include_source=False)

    # -------------------------------------------------------------- presets
    @app.get("/api/presets")
    def presets_list(source: str | None = Query(default=None)):
        with db.connect(settings.db_path) as conn:
            try:
                presets = store.list_presets(conn, source=source)
            except ValueError as exc:
                raise HTTPException(status_code=400, detail=str(exc)) from exc
            return {"presets": presets}

    @app.post("/api/presets")
    def presets_create(payload: PresetRequest):
        try:
            source = normalize_source_id(payload.source)
        except SourceNotAvailableError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        try:
            with db.connect(settings.db_path) as conn:
                preset = store.create_preset(conn, payload.name, payload.filters, source=source)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        except Exception as exc:
            if "UNIQUE" in str(exc).upper():
                raise HTTPException(
                    status_code=409, detail="A preset with that name already exists."
                ) from exc
            raise
        return preset

    @app.delete("/api/presets/{preset_id}")
    def presets_delete(preset_id: int):
        with db.connect(settings.db_path) as conn:
            if not store.delete_preset(conn, preset_id):
                raise HTTPException(status_code=404, detail="Preset not found.")
        return {"deleted": True}

    # --------------------------------------------------------------- jobs
    @app.post("/api/downloads", status_code=202)
    def downloads_create(payload: DownloadRequest):
        try:
            if payload.items:
                items = []
                for entry in payload.items:
                    item = entry.model_dump()
                    if not item.get("source"):
                        item["source"] = payload.source
                    if item.get("id") is None:
                        item["id"] = item.get("work_id")
                    items.append(item)
                jobs = manager.submit_download_items(items, payload.formats, meta=None)
                return _job_response(jobs)
            return manager.submit_download(
                payload.work_ids,
                payload.formats,
                payload.titles,
                source=payload.source,
            )
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    @app.post("/api/downloads/bulk", status_code=202)
    def downloads_bulk(payload: BulkDownloadRequest):
        limit = payload.limit if payload.limit is not None else settings.bulk_limit
        if limit < 1:
            raise HTTPException(status_code=400, detail="Limit must be at least 1.")
        if payload.offset < 0:
            raise HTTPException(status_code=400, detail="Offset cannot be negative.")
        try:
            return manager.submit_bulk(
                payload.filters,
                payload.formats,
                min(limit, settings.bulk_collect_max),
                offset=payload.offset,
                skip_existing=payload.skip_existing,
                source=payload.source,
            )
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    @app.post("/api/library/update", status_code=202)
    def library_update(payload: UpdateRequest):
        try:
            if payload.all_incomplete:
                only = _lib_source(payload.only_source) if payload.only_source else None
                with db.connect(settings.db_path) as conn:
                    items = store.incomplete_work_keys(conn, only)
                # Works of a source that has since been disabled cannot be updated.
                items = [item for item in items if registry.entry(item["source"])["enabled"]]
                if not items:
                    raise ValueError("There are no works in progress to update.")
                return _job_response(manager.submit_update_items(items, payload.force))
            if payload.items:
                items = []
                for entry in payload.items:
                    item = entry.model_dump()
                    if not item.get("source"):
                        item["source"] = payload.source
                    if item.get("id") is None:
                        item["id"] = item.get("work_id")
                    items.append(item)
                jobs = manager.submit_update_items(items, payload.force)
                return _job_response(jobs)
            return manager.submit_update(payload.work_ids, payload.force, source=payload.source)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    @app.get("/api/jobs")
    def jobs_list(
        limit: int = Query(default=20, ge=1, le=500),
        offset: int = Query(default=0, ge=0),
    ):
        # Job summaries only; fetch /api/jobs/{id} for the per-work item list.
        return {
            "jobs": list_jobs(
                settings.db_path,
                limit=limit,
                include_items=False,
                offset=offset,
            ),
            "paused": manager.queue_paused,
            "total": count_jobs(settings.db_path),
            "limit": limit,
            "offset": offset,
        }

    @app.delete("/api/jobs")
    def jobs_clear():
        return {"deleted": clear_finished_jobs(settings.db_path)}

    @app.post("/api/jobs/pause")
    def jobs_pause_all():
        return {"paused": manager.pause_all()}

    @app.post("/api/jobs/resume")
    def jobs_resume_all():
        return {"paused": manager.resume_all()}

    @app.post("/api/jobs/cancel")
    @app.post("/api/jobs/cancel-all")
    def jobs_cancel_all():
        return {"cancelled": manager.cancel_all()}

    @app.get("/api/jobs/{job_id}")
    def jobs_get(
        job_id: int,
        item_limit: int | None = Query(default=None, ge=1, le=500),
        item_offset: int = Query(default=0, ge=0),
    ):
        job = get_job(
            settings.db_path,
            job_id,
            item_limit=item_limit,
            item_offset=item_offset,
        )
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")
        return job

    @app.post("/api/jobs/{job_id}/cancel")
    def jobs_cancel(job_id: int):
        job = cancel_job(settings.db_path, job_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")
        return job

    @app.post("/api/jobs/{job_id}/pause")
    def jobs_pause(job_id: int):
        job = manager.pause_job(job_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")
        return job

    @app.post("/api/jobs/{job_id}/resume")
    def jobs_resume(job_id: int):
        job = manager.resume_job(job_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")
        return job

    @app.post("/api/jobs/{job_id}/retry")
    def jobs_retry(job_id: int):
        try:
            job = manager.retry_job(job_id)
        except ValueError as exc:
            raise HTTPException(status_code=409, detail=str(exc)) from exc
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")
        return job

    @app.post("/api/jobs/{job_id}/move")
    def jobs_move(job_id: int, payload: MoveJobRequest):
        job = manager.move_job(job_id, payload.direction)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")
        return job

    # -------------------------------------------------------------- library
    def _lib_source(source: str) -> str:
        try:
            return store.normalize_source(source)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    def _library_filters(payload: LibrarySearchRequest) -> dict:
        filters = dict(payload.filters)
        if payload.source and not filters.get("source"):
            filters["source"] = payload.source
        if filters.get("source"):
            filters["source"] = _lib_source(str(filters["source"]))
        return filters

    @app.post("/api/library/select")
    def library_select(payload: LibrarySearchRequest):
        """Every matching work in a light form, for "Select all"."""
        filters = _library_filters(payload)
        try:
            with db.connect(settings.db_path) as conn:
                return {"works": store.matching_works(conn, filters)}
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    @app.get("/api/library/duplicates")
    def library_duplicates():
        with db.connect(settings.db_path) as conn:
            return {"groups": store.duplicate_groups(conn)}

    @app.post("/api/library/search")
    def library_search(payload: LibrarySearchRequest):
        filters = _library_filters(payload)
        try:
            with db.connect(settings.db_path) as conn:
                result = store.list_works(
                    conn, filters, page=payload.page, per_page=payload.per_page
                )
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        result["works"] = [_public_work(work) for work in result["works"]]
        return result

    @app.get("/api/library/facets")
    def library_facets(source: str | None = Query(default=None)):
        if source:
            source = _lib_source(source)
        with db.connect(settings.db_path) as conn:
            return store.facets(conn, source=source)

    def _work_response(source: str, work_id: int) -> dict:
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, source=source, work_id=work_id)
        if work is None:
            raise HTTPException(status_code=404, detail="Work not found in library.")
        return _public_work(work)

    def _file_response(source: str, work_id: int, fmt: str, download: bool):
        fmt = fmt.lower()
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, source=source, work_id=work_id)
            file = store.get_file(conn, source=source, work_id=work_id, fmt=fmt)
        if work is None or file is None:
            raise HTTPException(status_code=404, detail="File not found in library.")
        try:
            path = safe_join(settings.downloads_dir, file["relative_path"])
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Invalid file path.") from exc
        if not storage.exists(path):
            raise HTTPException(status_code=404, detail="File is missing from disk.")
        inline = fmt in INLINE_FORMATS and not download
        # Downloaded pages open on the app's origin: never let them run scripts.
        headers = (
            {"Content-Security-Policy": "script-src 'none'; object-src 'none'"}
            if fmt == "html"
            else None
        )
        disposition = "inline" if inline else "attachment"
        media_type = MEDIA_TYPES.get(fmt, "application/octet-stream")
        if path.suffix in storage.ZIPPED_SUFFIXES:
            return Response(
                storage.read(path),
                media_type=media_type,
                headers={
                    **(headers or {}),
                    "Content-Disposition": f"{disposition}; filename*=utf-8''{quote(path.name)}",
                },
            )
        return FileResponse(
            path,
            headers=headers,
            media_type=media_type,
            filename=path.name,
            content_disposition_type=disposition,
        )

    def _load_reader_book(source: str, work_id: int) -> tuple[dict, dict]:
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, source=source, work_id=work_id)
            file = store.get_file(conn, source=source, work_id=work_id, fmt="html")
        if work is None:
            raise HTTPException(status_code=404, detail="Work not found in library.")
        if file is None:
            raise HTTPException(
                status_code=404,
                detail="No HTML file is available for this work. Download the HTML format first.",
            )
        try:
            path = safe_join(settings.downloads_dir, file["relative_path"])
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Invalid file path.") from exc
        try:
            html_text = storage.read(path).decode("utf-8", errors="replace")
        except FileNotFoundError as exc:
            raise HTTPException(status_code=404, detail="HTML file is missing from disk.") from exc
        if source == "ffn":
            book = parse_ffn_html(
                html_text,
                fallback_title=work.get("title") or "",
                fallback_authors=work.get("authors") or [],
                fallback_language=work.get("language_code") or work.get("language"),
                fallback_source=work.get("url") or f"https://www.fanfiction.net/s/{work_id}/1/",
                work_id=work_id,
                reader_links=True,
            )
        elif source == "wattpad":
            book = parse_wattpad_html(
                html_text,
                fallback_title=work.get("title") or "",
                fallback_authors=work.get("authors") or [],
                fallback_language=work.get("language_code") or work.get("language"),
                fallback_source=work.get("url") or f"https://www.wattpad.com/story/{work_id}",
                work_id=work_id,
                reader_links=True,
            )
        else:
            book = parse_ao3_html(
                html_text,
                fallback_title=work.get("title") or "",
                fallback_authors=work.get("authors") or [],
                fallback_language=work.get("language_code") or work.get("language"),
                fallback_source=work.get("url") or f"https://archiveofourown.org/works/{work_id}",
                work_id=work_id,
                reader_links=True,
            )
        return work, book

    def _reader_response(source: str, work_id: int) -> dict:
        work, book = _load_reader_book(source, work_id)
        return {
            "work": _public_work(work),
            "title": book.title or work.get("title"),
            "authors": book.authors or work.get("authors") or [],
            "intro_html": book.intro_html,
            "chapters": [{"title": c.title, "html": c.html} for c in book.chapters],
            "progress": work.get("progress"),
            "source": book.source or work.get("url"),
        }

    def _reader_image_response(source: str, work_id: int, src: str):
        _, book = _load_reader_book(source, work_id)
        src = src.strip()
        if not src or src not in collect_image_sources(book):
            raise HTTPException(status_code=404, detail="Image is not referenced by this work.")
        if src.lower().startswith("data:image/"):
            raise HTTPException(
                status_code=400, detail="Data URI images are handled by the client."
            )
        cache_dir = settings.data_dir / "reader_images" / source
        fetcher = EpubImageFetcher(settings.user_agent)
        try:
            cached = fetch_reader_image(cache_dir, src, fetcher)
        finally:
            fetcher.close()
        if cached is None:
            raise HTTPException(status_code=404, detail="Could not load this image.")
        path, mime = cached
        return FileResponse(path, media_type=mime)

    def _progress_response(source: str, work_id: int, payload: ProgressRequest) -> dict:
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, source=source, work_id=work_id)
            if work is None:
                raise HTTPException(status_code=404, detail="Work not found in library.")
            chapter_index = max(0, int(payload.chapter_index))
            scroll_percent = max(0.0, min(100.0, float(payload.scroll_percent)))
            title = (payload.chapter_title or "").strip()[:300] or None
            return store.save_progress(
                conn,
                source=source,
                work_id=work_id,
                chapter_index=chapter_index,
                scroll_percent=scroll_percent,
                chapter_title=title,
            )

    def _progress_clear_response(source: str, work_id: int) -> dict:
        with db.connect(settings.db_path) as conn:
            return {"deleted": store.delete_progress(conn, source=source, work_id=work_id)}

    def _convert_one_response(source: str, work_id: int, force: bool = False) -> dict:
        try:
            with manager.locked_work(source, work_id):
                work = convert_work_to_epub(settings, work_id, source=source, force=force)
        except EpubConversionError as exc:
            raise HTTPException(status_code=exc.status_code, detail=str(exc)) from exc
        return {"work": _public_work(work), "converted": True}

    def _delete_file_response(source: str, work_id: int, fmt: str) -> dict:
        fmt = fmt.lower()
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, source=source, work_id=work_id)
            file = store.delete_file_record(conn, source=source, work_id=work_id, fmt=fmt)
            if work is None or file is None:
                raise HTTPException(status_code=404, detail="File not found in library.")
            try:
                path = safe_join(settings.downloads_dir, file["relative_path"])
                storage.delete(path)
            except (OSError, ValueError):
                pass
            remaining = store.get_work(conn, source=source, work_id=work_id)
            if remaining is not None and not remaining["files"]:
                folder = remaining.get("folder")
                store.delete_work(conn, source=source, work_id=work_id)
                if folder:
                    try:
                        folder_path = safe_join(settings.downloads_dir, folder)
                        if folder_path.is_dir():
                            shutil.rmtree(folder_path, ignore_errors=True)
                    except ValueError:
                        pass
        return {"deleted": True}

    def _delete_work_response(source: str, work_id: int) -> dict:
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, source=source, work_id=work_id)
            if work is None:
                raise HTTPException(status_code=404, detail="Work not found in library.")
            store.delete_work(conn, source=source, work_id=work_id)
        folder = work.get("folder")
        if folder:
            try:
                folder_path = safe_join(settings.downloads_dir, folder)
                if folder_path.is_dir():
                    shutil.rmtree(folder_path, ignore_errors=True)
            except ValueError:
                logger.warning("Refusing to remove unsafe folder path: %s", folder)
        return {"deleted": True}

    # Legacy AO3 library aliases (kept for deployed web/mobile clients).
    @app.get("/api/library/works/{work_id}/reader")
    def library_reader(work_id: int):
        return _reader_response("ao3", work_id)

    @app.get("/api/library/works/{work_id}/reader/image")
    def library_reader_image(work_id: int, src: str = Query(default="")):
        return _reader_image_response("ao3", work_id, src)

    @app.post("/api/library/works/{work_id}/progress")
    def library_progress(work_id: int, payload: ProgressRequest):
        return _progress_response("ao3", work_id, payload)

    @app.delete("/api/library/works/{work_id}/progress")
    def library_progress_clear(work_id: int):
        return _progress_clear_response("ao3", work_id)

    @app.post("/api/library/export")
    def library_export(payload: ExportRequest):
        fmt = str(payload.format or "").strip().lower()
        if fmt not in MEDIA_TYPES:
            raise HTTPException(
                status_code=400, detail=f"Unsupported export format: {fmt or '(empty)'}."
            )
        selections: list[tuple[str, int]] = []
        seen: set[tuple[str, int]] = set()
        if payload.items:
            for entry in payload.items:
                source = entry.source or payload.source or "ao3"
                try:
                    source = _lib_source(source)
                except HTTPException:
                    continue
                wid = entry.id if entry.id is not None else entry.work_id
                if wid is None:
                    continue
                key = (source, int(wid))
                if key in seen:
                    continue
                seen.add(key)
                selections.append(key)
        else:
            try:
                source = _lib_source(payload.source or "ao3")
            except HTTPException:
                source = "ao3"
            for wid in payload.work_ids or []:
                key = (source, int(wid))
                if key in seen:
                    continue
                seen.add(key)
                selections.append(key)
        if not selections:
            raise HTTPException(status_code=400, detail="No works selected.")

        exported = 0
        skipped = 0
        temp_dir = settings.data_dir / "tmp"
        temp_dir.mkdir(parents=True, exist_ok=True)
        fd, temp_name = tempfile.mkstemp(prefix="export-", suffix=".zip", dir=temp_dir)
        os.close(fd)
        temp_path = Path(temp_name)
        compression = (
            zipfile.ZIP_STORED if fmt in {"epub", "pdf", "mobi", "azw3"} else zipfile.ZIP_DEFLATED
        )
        used_flat_names: set[str] = set()

        def flat_arcname(source: str, work: dict, work_id: int) -> str:
            source_prefix = {
                "ffn": "FFN - ",
                "wattpad": "Wattpad - ",
            }.get(source, "")
            title = str(work.get("title") or f"Work {work_id}")
            base = sanitize_component(
                f"{source_prefix}{title} ({work_id})",
                f"work-{work_id}",
                max_length=120,
            )
            candidate = f"{base}.{fmt}"
            counter = 2
            while candidate.casefold() in used_flat_names:
                candidate = f"{base} ({counter}).{fmt}"
                counter += 1
            used_flat_names.add(candidate.casefold())
            return candidate

        try:
            with (
                db.connect(settings.db_path) as conn,
                zipfile.ZipFile(temp_path, "w", compression=compression) as archive,
            ):
                for source, work_id in selections:
                    work = store.get_work(conn, source=source, work_id=work_id)
                    if work is None:
                        skipped += 1
                        continue
                    file = next(
                        (item for item in work.get("files", []) if item.get("format") == fmt),
                        None,
                    )
                    if file is None:
                        skipped += 1
                        continue
                    try:
                        path = safe_join(settings.downloads_dir, file["relative_path"])
                    except (ValueError, KeyError):
                        skipped += 1
                        continue
                    try:
                        data = storage.read(path)
                    except (OSError, zipfile.BadZipFile):
                        skipped += 1
                        continue
                    if payload.flat:
                        arcname = flat_arcname(source, work, work_id)
                    else:
                        arcname = str(file["relative_path"]).replace("\\", "/").lstrip("/")
                    if not arcname:
                        skipped += 1
                        continue
                    archive.writestr(arcname, data)
                    exported += 1
            if exported == 0:
                raise HTTPException(
                    status_code=400,
                    detail=f"No selected works have a {fmt.upper()} file in the library.",
                )
        except Exception:
            temp_path.unlink(missing_ok=True)
            raise
        filename = f"ao3downloader-{fmt}.zip"

        def _remove_temp_zip() -> None:
            try:
                temp_path.unlink(missing_ok=True)
            except OSError:
                pass

        return FileResponse(
            temp_path,
            media_type="application/zip",
            filename=filename,
            headers={
                "X-Exported-Works": str(exported),
                "X-Skipped-Works": str(skipped),
            },
            background=BackgroundTask(_remove_temp_zip),
        )

    @app.post("/api/library/works/{work_id}/convert-epub")
    def library_convert_epub_one(work_id: int, force: bool = False):
        return _convert_one_response("ao3", work_id, force=force)

    @app.get("/api/library/works/{work_id}/files/{fmt}")
    def library_file(work_id: int, fmt: str, download: bool = False):
        return _file_response("ao3", work_id, fmt, download)

    @app.delete("/api/library/works/{work_id}/files/{fmt}")
    def library_file_delete(work_id: int, fmt: str):
        return _delete_file_response("ao3", work_id, fmt)

    @app.delete("/api/library/works/{work_id}")
    def library_work_delete(work_id: int):
        return _delete_work_response("ao3", work_id)

    @app.get("/api/library/works/{work_id}")
    def library_work(work_id: int):
        return _work_response("ao3", work_id)

    # Source-aware library routes.
    @app.get("/api/library/works/{source}/{work_id}/reader")
    def library_reader_source(source: str, work_id: int):
        return _reader_response(_lib_source(source), work_id)

    @app.get("/api/library/works/{source}/{work_id}/reader/image")
    def library_reader_image_source(source: str, work_id: int, src: str = Query(default="")):
        return _reader_image_response(_lib_source(source), work_id, src)

    @app.post("/api/library/works/{source}/{work_id}/progress")
    def library_progress_source(source: str, work_id: int, payload: ProgressRequest):
        return _progress_response(_lib_source(source), work_id, payload)

    @app.delete("/api/library/works/{source}/{work_id}/progress")
    def library_progress_clear_source(source: str, work_id: int):
        return _progress_clear_response(_lib_source(source), work_id)

    @app.post("/api/library/works/{source}/{work_id}/convert-epub")
    def library_convert_epub_one_source(source: str, work_id: int, force: bool = False):
        return _convert_one_response(_lib_source(source), work_id, force=force)

    @app.get("/api/library/works/{source}/{work_id}/files/{fmt}")
    def library_file_source(source: str, work_id: int, fmt: str, download: bool = False):
        return _file_response(_lib_source(source), work_id, fmt, download)

    @app.delete("/api/library/works/{source}/{work_id}/files/{fmt}")
    def library_file_delete_source(source: str, work_id: int, fmt: str):
        return _delete_file_response(_lib_source(source), work_id, fmt)

    @app.delete("/api/library/works/{source}/{work_id}")
    def library_work_delete_source(source: str, work_id: int):
        return _delete_work_response(_lib_source(source), work_id)

    @app.get("/api/library/works/{source}/{work_id}")
    def library_work_source(source: str, work_id: int):
        return _work_response(_lib_source(source), work_id)

    @app.post("/api/library/convert-epub", status_code=202)
    def library_convert_epub_bulk(payload: ConvertRequest):
        try:
            if payload.all:
                with db.connect(settings.db_path) as conn:
                    if payload.force:
                        # Rebuild converted EPUBs too, but never overwrite an
                        # official source EPUB.
                        rows = conn.execute(
                            "SELECT w.source AS source, w.id AS id, w.title AS title FROM works w "
                            "WHERE EXISTS (SELECT 1 FROM files f WHERE f.source = w.source "
                            "AND f.work_id = w.id AND f.format = 'html') "
                            "AND NOT EXISTS (SELECT 1 FROM files f WHERE f.source = w.source "
                            "AND f.work_id = w.id AND f.format = 'epub' "
                            "AND COALESCE(f.origin, 'ao3') != 'converted') "
                            "ORDER BY w.source, w.id"
                        ).fetchall()
                    else:
                        rows = conn.execute(
                            "SELECT w.source AS source, w.id AS id, w.title AS title FROM works w "
                            "WHERE EXISTS (SELECT 1 FROM files f WHERE f.source = w.source "
                            "AND f.work_id = w.id AND f.format = 'html') "
                            "AND NOT EXISTS (SELECT 1 FROM files f WHERE f.source = w.source "
                            "AND f.work_id = w.id AND f.format = 'epub') "
                            "ORDER BY w.source, w.id"
                        ).fetchall()
                if not rows:
                    detail = (
                        "No works with HTML need EPUB conversion."
                        if not payload.force
                        else "No works with HTML can be force-reconverted."
                    )
                    raise HTTPException(status_code=400, detail=detail)
                items = [
                    {
                        "source": row["source"] or "ao3",
                        "id": int(row["id"]),
                        "title": row["title"],
                    }
                    for row in rows
                ]
                return manager.submit_convert_items(items, force=payload.force)
            if payload.items:
                items = []
                for entry in payload.items:
                    item = entry.model_dump()
                    if not item.get("source"):
                        item["source"] = payload.source or "ao3"
                    if item.get("id") is None:
                        item["id"] = item.get("work_id")
                    items.append(item)
                return manager.submit_convert_items(items, force=payload.force)
            ids = [int(wid) for wid in (payload.work_ids or [])]
            if not ids:
                raise HTTPException(status_code=400, detail="No works selected.")
            return manager.submit_convert(ids, {}, source=payload.source, force=payload.force)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    # --------------------------------------------------------------- static
    app.mount("/static", _RevalidatedStaticFiles(directory=STATIC_DIR), name="static")

    @app.get("/", include_in_schema=False)
    def index():
        return FileResponse(STATIC_DIR / "index.html", headers=_REVALIDATE)

    @app.get("/favicon.ico", include_in_schema=False)
    def favicon():
        icon = STATIC_DIR / "favicon.svg"
        if icon.is_file():
            return FileResponse(icon, media_type="image/svg+xml")
        raise HTTPException(status_code=404)

    return app
