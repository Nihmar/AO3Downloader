from __future__ import annotations

import logging
import shutil
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Annotated, Literal

from fastapi import Body, FastAPI, HTTPException, Query
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from . import __version__, db
from .ao3 import (
    AO3Client,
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
    get_job,
    list_jobs,
)
from .library import store
from .library.epub import EpubConversionError, EpubImageFetcher, convert_work_to_epub
from .library.paths import safe_join
from .library.reader_images import collect_image_sources, fetch_reader_image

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


class DownloadRequest(BaseModel):
    work_ids: list[int] = Field(min_length=1)
    formats: list[str] = Field(default_factory=lambda: ["html"])
    titles: dict[str, str] = Field(default_factory=dict)


class BulkDownloadRequest(BaseModel):
    filters: dict = Field(default_factory=dict)
    formats: list[str] = Field(default_factory=lambda: ["html"])
    limit: int | None = None
    offset: int = 0
    skip_existing: bool = False


class UpdateRequest(BaseModel):
    work_ids: list[int] = Field(min_length=1)
    force: bool = False


class MoveJobRequest(BaseModel):
    direction: Literal["up", "down"]


class PresetRequest(BaseModel):
    name: str
    filters: dict = Field(default_factory=dict)


class LibrarySearchRequest(BaseModel):
    filters: dict = Field(default_factory=dict)
    page: int = 1
    per_page: int = 20


class ConvertRequest(BaseModel):
    work_ids: list[int] | None = None
    all: bool = False


class ProgressRequest(BaseModel):
    chapter_index: int = 0
    scroll_percent: float = 0.0
    chapter_title: str | None = None


class RuntimeSettingsRequest(BaseModel):
    min_interval: float | None = None
    timeout: float | None = None
    retries: int | None = None
    concurrency: int | None = None
    job_workers: int | None = None
    bulk_limit: int | None = None
    bulk_max: int | None = None
    bulk_collect_max: int | None = None
    user_agent: str | None = None


def _public_work(work: dict) -> dict:
    files = []
    for file in work.get("files", []):
        fmt = file["format"]
        files.append(
            {
                **file,
                "open_url": f"/api/library/works/{work['id']}/files/{fmt}",
                "download_url": f"/api/library/works/{work['id']}/files/{fmt}?download=1",
            }
        )
    result = dict(work)
    result["files"] = files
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

    client = AO3Client(settings)
    with db.connect(settings.db_path) as conn:
        cookies = db.json_loads(store.get_setting(conn, "ao3_cookies"), [])
        username = store.get_setting(conn, "ao3_username")
    if cookies:
        client.load_cookies(cookies)
    if username:
        client.username = username

    manager = DownloadManager(settings, client)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        yield
        manager.stop()
        client.close()

    app = FastAPI(title="AO3Downloader", version=__version__, lifespan=lifespan)
    app.state.settings = settings
    app.state.client = client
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
            }
        )
        return data

    def _apply_runtime_services() -> None:
        client.base_headers["User-Agent"] = settings.user_agent
        client.limiter.set_interval(settings.min_interval)
        manager.set_job_workers(settings.job_workers)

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
    def _auth_status() -> dict:
        cookies = client.cookies_for_storage()
        return {
            "authenticated": bool(client.username),
            "username": client.username,
            "cookie_count": len(cookies),
        }

    def _persist_auth() -> None:
        with db.connect(settings.db_path) as conn:
            store.set_setting(conn, "ao3_cookies", db.json_dumps(client.cookies_for_storage()))
            if client.username:
                store.set_setting(conn, "ao3_username", client.username)
            else:
                store.delete_setting(conn, "ao3_username")

    @app.get("/api/auth/status")
    def auth_status():
        return _auth_status()

    @app.post("/api/auth/login")
    def auth_login(payload: LoginRequest):
        username = client.login(payload.username, payload.password)
        _persist_auth()
        return {"authenticated": True, "username": username}

    @app.post("/api/auth/cookie")
    def auth_cookie(payload: CookieRequest):
        username = client.login_with_cookie(payload.cookie)
        _persist_auth()
        return {"authenticated": True, "username": username}

    @app.post("/api/auth/verify")
    def auth_verify():
        if not client.cookies_for_storage():
            client.username = None
            _persist_auth()
            return _auth_status()
        try:
            client.verify_session()
        except AO3Error:
            raise
        if not client.username:
            client.clear_session()
        _persist_auth()
        return _auth_status()

    @app.post("/api/auth/logout")
    def auth_logout():
        client.clear_session()
        _persist_auth()
        return _auth_status()

    # --------------------------------------------------------------- search
    @app.post("/api/search")
    def search(filters: Annotated[dict | None, Body()] = None):
        return client.search(filters or {})

    @app.post("/api/search/parse-url")
    def search_parse_url(payload: UrlRequest):
        return parse_search_url(payload.url)

    @app.get("/api/autocomplete")
    def autocomplete(
        type: str = Query(default="fandom"),
        q: str = Query(default=""),
    ):
        return {"results": client.autocomplete(type, q)}

    @app.get("/api/ao3/work/{work_id}")
    def ao3_work(work_id: int):
        data = client.fetch_work(work_id)
        return {
            "work": data["work"],
            "formats": data["formats"],
            "ao3_url": data["ao3_url"],
        }

    # -------------------------------------------------------------- presets
    @app.get("/api/presets")
    def presets_list():
        with db.connect(settings.db_path) as conn:
            return {"presets": store.list_presets(conn)}

    @app.post("/api/presets")
    def presets_create(payload: PresetRequest):
        try:
            with db.connect(settings.db_path) as conn:
                preset = store.create_preset(conn, payload.name, payload.filters)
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
            return manager.submit_download(payload.work_ids, payload.formats, payload.titles)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    @app.post("/api/downloads/bulk", status_code=202)
    def downloads_bulk(payload: BulkDownloadRequest):
        limit = payload.limit if payload.limit is not None else settings.bulk_limit
        if limit < 1:
            raise HTTPException(status_code=400, detail="Limit must be at least 1.")
        if payload.offset < 0:
            raise HTTPException(status_code=400, detail="Offset cannot be negative.")
        return manager.submit_bulk(
            payload.filters,
            payload.formats,
            min(limit, settings.bulk_collect_max),
            offset=payload.offset,
            skip_existing=payload.skip_existing,
        )

    @app.post("/api/library/update", status_code=202)
    def library_update(payload: UpdateRequest):
        try:
            return manager.submit_update(payload.work_ids, payload.force)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    @app.get("/api/jobs")
    def jobs_list(limit: int = Query(default=20, ge=1, le=100)):
        # Job summaries only; fetch /api/jobs/{id} for the per-work item list.
        return {
            "jobs": list_jobs(settings.db_path, limit=limit, include_items=False),
            "paused": manager.queue_paused,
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

    @app.post("/api/jobs/{job_id}/move")
    def jobs_move(job_id: int, payload: MoveJobRequest):
        job = manager.move_job(job_id, payload.direction)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")
        return job

    # -------------------------------------------------------------- library
    @app.post("/api/library/search")
    def library_search(payload: LibrarySearchRequest):
        with db.connect(settings.db_path) as conn:
            result = store.list_works(
                conn, payload.filters, page=payload.page, per_page=payload.per_page
            )
        result["works"] = [_public_work(work) for work in result["works"]]
        return result

    @app.get("/api/library/facets")
    def library_facets():
        with db.connect(settings.db_path) as conn:
            return store.facets(conn)

    @app.get("/api/library/works/{work_id}")
    def library_work(work_id: int):
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, work_id)
        if work is None:
            raise HTTPException(status_code=404, detail="Work not found in library.")
        return _public_work(work)

    @app.get("/api/library/works/{work_id}/files/{fmt}")
    def library_file(work_id: int, fmt: str, download: bool = False):
        fmt = fmt.lower()
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, work_id)
            file = store.get_file(conn, work_id, fmt)
        if work is None or file is None:
            raise HTTPException(status_code=404, detail="File not found in library.")
        try:
            path = safe_join(settings.downloads_dir, file["relative_path"])
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Invalid file path.") from exc
        if not path.is_file():
            raise HTTPException(status_code=404, detail="File is missing from disk.")
        inline = fmt in INLINE_FORMATS and not download
        return FileResponse(
            path,
            media_type=MEDIA_TYPES.get(fmt, "application/octet-stream"),
            filename=path.name,
            content_disposition_type="inline" if inline else "attachment",
        )

    def _load_reader_book(work_id: int) -> tuple[dict, dict]:
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, work_id)
            file = store.get_file(conn, work_id, "html")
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
        if not path.is_file():
            raise HTTPException(status_code=404, detail="HTML file is missing from disk.")
        html_text = path.read_text(encoding="utf-8", errors="replace")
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

    @app.get("/api/library/works/{work_id}/reader")
    def library_reader(work_id: int):
        work, book = _load_reader_book(work_id)
        return {
            "work": _public_work(work),
            "title": book.title or work.get("title"),
            "authors": book.authors or work.get("authors") or [],
            "intro_html": book.intro_html,
            "chapters": [{"title": c.title, "html": c.html} for c in book.chapters],
            "progress": work.get("progress"),
            "source": book.source or work.get("url"),
        }

    @app.get("/api/library/works/{work_id}/reader/image")
    def library_reader_image(work_id: int, src: str = Query(default="")):
        _, book = _load_reader_book(work_id)
        src = src.strip()
        if not src or src not in collect_image_sources(book):
            raise HTTPException(status_code=404, detail="Image is not referenced by this work.")
        if src.lower().startswith("data:image/"):
            raise HTTPException(
                status_code=400, detail="Data URI images are handled by the client."
            )
        cache_dir = settings.data_dir / "reader_images"
        fetcher = EpubImageFetcher(settings.user_agent)
        try:
            cached = fetch_reader_image(cache_dir, src, fetcher)
        finally:
            fetcher.close()
        if cached is None:
            raise HTTPException(status_code=404, detail="Could not load this image.")
        path, mime = cached
        return FileResponse(path, media_type=mime)

    @app.post("/api/library/works/{work_id}/progress")
    def library_progress(work_id: int, payload: ProgressRequest):
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, work_id)
            if work is None:
                raise HTTPException(status_code=404, detail="Work not found in library.")
            chapter_index = max(0, int(payload.chapter_index))
            scroll_percent = max(0.0, min(100.0, float(payload.scroll_percent)))
            title = (payload.chapter_title or "").strip()[:300] or None
            progress = store.save_progress(conn, work_id, chapter_index, scroll_percent, title)
        return progress

    @app.post("/api/library/works/{work_id}/convert-epub")
    def library_convert_epub_one(work_id: int):
        try:
            work = convert_work_to_epub(settings, work_id)
        except EpubConversionError as exc:
            raise HTTPException(status_code=exc.status_code, detail=str(exc)) from exc
        return {"work": _public_work(work), "converted": True}

    @app.post("/api/library/convert-epub", status_code=202)
    def library_convert_epub_bulk(payload: ConvertRequest):
        with db.connect(settings.db_path) as conn:
            if payload.all:
                rows = conn.execute(
                    "SELECT w.id, w.title FROM works w "
                    "WHERE EXISTS (SELECT 1 FROM files f WHERE f.work_id = w.id AND f.format = 'html') "
                    "AND NOT EXISTS (SELECT 1 FROM files f WHERE f.work_id = w.id AND f.format = 'epub') "
                    "ORDER BY w.id"
                ).fetchall()
                if not rows:
                    raise HTTPException(
                        status_code=400,
                        detail="No works with HTML need EPUB conversion.",
                    )
                ids = [int(row["id"]) for row in rows]
                titles = {str(row["id"]): row["title"] for row in rows}
            else:
                ids = [int(wid) for wid in (payload.work_ids or [])]
                if not ids:
                    raise HTTPException(status_code=400, detail="No works selected.")
                titles = {}
        try:
            return manager.submit_convert(ids, titles)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    @app.delete("/api/library/works/{work_id}/files/{fmt}")
    def library_file_delete(work_id: int, fmt: str):
        fmt = fmt.lower()
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, work_id)
            file = store.delete_file_record(conn, work_id, fmt)
            if work is None or file is None:
                raise HTTPException(status_code=404, detail="File not found in library.")
            try:
                path = safe_join(settings.downloads_dir, file["relative_path"])
                path.unlink(missing_ok=True)
            except (OSError, ValueError):
                pass
            remaining = store.get_work(conn, work_id)
            if remaining is not None and not remaining["files"]:
                folder = remaining.get("folder")
                store.delete_work(conn, work_id)
                if folder:
                    try:
                        folder_path = safe_join(settings.downloads_dir, folder)
                        if folder_path.is_dir():
                            shutil.rmtree(folder_path, ignore_errors=True)
                    except ValueError:
                        pass
        return {"deleted": True}

    @app.delete("/api/library/works/{work_id}")
    def library_work_delete(work_id: int):
        with db.connect(settings.db_path) as conn:
            work = store.get_work(conn, work_id)
            if work is None:
                raise HTTPException(status_code=404, detail="Work not found in library.")
            store.delete_work(conn, work_id)
        folder = work.get("folder")
        if folder:
            try:
                folder_path = safe_join(settings.downloads_dir, folder)
                if folder_path.is_dir():
                    shutil.rmtree(folder_path, ignore_errors=True)
            except ValueError:
                logger.warning("Refusing to remove unsafe folder path: %s", folder)
        return {"deleted": True}

    # --------------------------------------------------------------- static
    app.mount("/static", StaticFiles(directory=STATIC_DIR), name="static")

    @app.get("/", include_in_schema=False)
    def index():
        return FileResponse(STATIC_DIR / "index.html")

    @app.get("/favicon.ico", include_in_schema=False)
    def favicon():
        icon = STATIC_DIR / "favicon.svg"
        if icon.is_file():
            return FileResponse(icon, media_type="image/svg+xml")
        raise HTTPException(status_code=404)

    return app
