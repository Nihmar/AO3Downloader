from __future__ import annotations

import logging
import queue
import threading
from concurrent.futures import ThreadPoolExecutor, as_completed
from contextlib import contextmanager
from pathlib import Path

from . import db
from .ao3 import AO3Client, DownloadError, LoginRequiredError
from .ao3.errors import AO3Error
from .ao3.filters import FORMATS, normalize_filters
from .config import Settings
from .library import store
from .library.paths import filename_for_format, folder_for_work, safe_join

logger = logging.getLogger(__name__)


def _item_to_dict(row) -> dict:
    item = dict(row)
    item["formats"] = db.json_loads(item.get("formats"), ["html"])
    item["files_created"] = db.json_loads(item.get("files_created"), [])
    return item


def _job_to_dict(row, items: list[dict] | None = None) -> dict:
    job = dict(row)
    job["payload"] = db.json_loads(job.get("payload"), {})
    job["cancel_requested"] = bool(job.get("cancel_requested"))
    if items is not None:
        job["items"] = items
    return job


def get_job(db_path: Path, job_id: int, include_items: bool = True) -> dict | None:
    with db.connect(db_path) as conn:
        row = conn.execute("SELECT * FROM jobs WHERE id = ?", (job_id,)).fetchone()
        if row is None:
            return None
        items = None
        if include_items:
            item_rows = conn.execute(
                "SELECT * FROM job_items WHERE job_id = ? ORDER BY id", (job_id,)
            ).fetchall()
            items = [_item_to_dict(item) for item in item_rows]
        return _job_to_dict(row, items)


def list_jobs(db_path: Path, limit: int = 20, include_items: bool = False) -> list[dict]:
    with db.connect(db_path) as conn:
        rows = conn.execute(
            "SELECT * FROM jobs ORDER BY id DESC LIMIT ?", (max(1, min(100, limit)),)
        ).fetchall()
        jobs: list[dict] = []
        for row in rows:
            items = None
            if include_items:
                item_rows = conn.execute(
                    "SELECT * FROM job_items WHERE job_id = ? ORDER BY id", (row["id"],)
                ).fetchall()
                items = [_item_to_dict(item) for item in item_rows]
            jobs.append(_job_to_dict(row, items))
        return jobs


def cancel_job(db_path: Path, job_id: int) -> dict | None:
    now = db.utcnow()
    with db.connect(db_path) as conn:
        row = conn.execute("SELECT * FROM jobs WHERE id = ?", (job_id,)).fetchone()
        if row is None:
            return None
        status = row["status"]
        if status in {"queued", "running"}:
            conn.execute(
                "UPDATE jobs SET cancel_requested = 1, updated_at = ? WHERE id = ?",
                (now, job_id),
            )
            if status == "queued":
                conn.execute(
                    "UPDATE jobs SET status = 'cancelled', updated_at = ? WHERE id = ?",
                    (now, job_id),
                )
                conn.execute(
                    "UPDATE job_items SET status = 'cancelled', error = 'Cancelled', updated_at = ? "
                    "WHERE job_id = ? AND status = 'queued'",
                    (now, job_id),
                )
    return get_job(db_path, job_id)


def clear_finished_jobs(db_path: Path) -> int:
    with db.connect(db_path) as conn:
        cursor = conn.execute(
            "DELETE FROM jobs WHERE status IN ('completed', 'partial', 'failed', 'cancelled')"
        )
        return cursor.rowcount


def _normalize_formats(formats: list[str] | None) -> list[str]:
    result: list[str] = []
    for fmt in formats or []:
        fmt = str(fmt).strip().lower()
        if fmt in FORMATS and fmt not in result:
            result.append(fmt)
    return result or ["html"]


class DownloadManager:
    """Queues and executes download/update jobs in background threads."""

    def __init__(self, settings: Settings, client: AO3Client) -> None:
        self.settings = settings
        self.client = client
        self.db_path = settings.db_path
        self.settings.ensure_dirs()
        self._queue: queue.Queue[int | None] = queue.Queue()
        self._stop = threading.Event()
        self._work_locks: dict[int, threading.Lock] = {}
        self._work_locks_guard = threading.Lock()
        self._worker_lock = threading.Lock()
        self._worker_seq = 0
        self._threads: list[threading.Thread] = []
        self._target_workers = max(1, min(32, int(settings.job_workers)))
        self.set_job_workers(self._target_workers)
        self._requeue_pending_jobs()

    def _requeue_pending_jobs(self) -> None:
        with db.connect(self.db_path) as conn:
            rows = conn.execute(
                "SELECT id FROM jobs WHERE status = 'queued' ORDER BY id"
            ).fetchall()
        for row in rows:
            self._queue.put(int(row["id"]))

    def _alive_workers_locked(self) -> list[threading.Thread]:
        self._threads = [t for t in self._threads if t.is_alive()]
        return self._threads

    def set_job_workers(self, count: int) -> None:
        """Grow or shrink the background job worker pool without a restart."""
        count = max(1, min(32, int(count)))
        with self._worker_lock:
            self._target_workers = count
            alive = self._alive_workers_locked()
            if len(alive) < count:
                for _ in range(count - len(alive)):
                    self._worker_seq += 1
                    thread = threading.Thread(
                        target=self._job_loop, name=f"ao3-job-{self._worker_seq}", daemon=True
                    )
                    self._threads.append(thread)
                    thread.start()
            elif len(alive) > count:
                for _ in range(len(alive) - count):
                    self._queue.put(None)

    def stop(self) -> None:
        if self._stop.is_set():
            return
        self._stop.set()
        with self._worker_lock:
            alive = self._alive_workers_locked()
        for _ in alive:
            self._queue.put(None)
        for thread in alive:
            thread.join(timeout=0.5)

    def _work_lock(self, work_id: int) -> threading.Lock:
        with self._work_locks_guard:
            return self._work_locks.setdefault(int(work_id), threading.Lock())

    @contextmanager
    def _locked_work(self, work_id: int):
        with self._work_lock(work_id):
            yield

    # -------------------------------------------------------------- submitting
    def submit_download(
        self,
        work_ids: list[int],
        formats: list[str] | None = None,
        titles: dict[int, str] | None = None,
        meta: dict | None = None,
    ) -> dict:
        ids: list[int] = []
        for raw in work_ids:
            try:
                wid = int(raw)
            except (TypeError, ValueError):
                continue
            if wid not in ids:
                ids.append(wid)
        if not ids:
            raise ValueError("No works selected.")
        requested = _normalize_formats(formats)
        title_map: dict[int, str] = {}
        for key, value in (titles or {}).items():
            try:
                title_map[int(key)] = value
            except (TypeError, ValueError):
                continue
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            payload = {**(meta or {}), "formats": requested}
            cursor = conn.execute(
                "INSERT INTO jobs (kind, status, total, payload, message, created_at, updated_at) "
                "VALUES ('download', 'queued', ?, ?, NULL, ?, ?)",
                (len(ids), db.json_dumps(payload), now, now),
            )
            job_id = cursor.lastrowid
            conn.executemany(
                "INSERT INTO job_items (job_id, work_id, title, formats, status, updated_at) "
                "VALUES (?, ?, ?, ?, 'queued', ?)",
                [(job_id, wid, title_map.get(wid), db.json_dumps(requested), now) for wid in ids],
            )
        self._queue.put(job_id)
        return get_job(self.db_path, job_id)

    def submit_convert(self, work_ids: list[int], titles: dict[str, str] | None = None) -> dict:
        ids: list[int] = []
        for raw in work_ids:
            try:
                wid = int(raw)
            except (TypeError, ValueError):
                continue
            if wid not in ids:
                ids.append(wid)
        if not ids:
            raise ValueError("No works selected.")
        title_map: dict[int, str] = {}
        for key, value in (titles or {}).items():
            try:
                title_map[int(key)] = value
            except (TypeError, ValueError):
                continue
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            cursor = conn.execute(
                "INSERT INTO jobs (kind, status, total, payload, message, created_at, updated_at) "
                "VALUES ('convert', 'queued', ?, ?, NULL, ?, ?)",
                (len(ids), db.json_dumps({"formats": ["epub"]}), now, now),
            )
            job_id = cursor.lastrowid
            conn.executemany(
                "INSERT INTO job_items (job_id, work_id, title, formats, status, updated_at) "
                "VALUES (?, ?, ?, ?, 'queued', ?)",
                [(job_id, wid, title_map.get(wid), db.json_dumps(["epub"]), now) for wid in ids],
            )
        self._queue.put(job_id)
        return get_job(self.db_path, job_id)

    def submit_bulk(
        self, filters: dict, formats: list[str] | None, limit: int, offset: int = 0
    ) -> dict:
        requested = _normalize_formats(formats)
        limit = max(1, min(int(limit or self.settings.bulk_limit), self.settings.bulk_collect_max))
        offset = max(0, int(offset or 0))
        normalized = normalize_filters(filters)
        normalized["page"] = 1
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            cursor = conn.execute(
                "INSERT INTO jobs (kind, status, total, payload, message, created_at, updated_at) "
                "VALUES ('bulk', 'queued', 0, ?, 'Collecting search result IDs…', ?, ?)",
                (
                    db.json_dumps(
                        {
                            "filters": normalized,
                            "formats": requested,
                            "limit": limit,
                            "offset": offset,
                        }
                    ),
                    now,
                    now,
                ),
            )
            job_id = cursor.lastrowid
        self._queue.put(job_id)
        return get_job(self.db_path, job_id)

    def submit_update(self, work_ids: list[int], force: bool = False) -> dict:
        ids: list[int] = []
        for raw in work_ids:
            try:
                wid = int(raw)
            except (TypeError, ValueError):
                continue
            if wid not in ids:
                ids.append(wid)
        if not ids:
            raise ValueError("No works selected.")
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            items = []
            for wid in ids:
                work = store.get_work(conn, wid)
                if work is None:
                    continue
                formats = [f["format"] for f in work.get("files", [])] or ["html"]
                items.append((wid, work.get("title"), db.json_dumps(formats), now))
            if not items:
                raise ValueError("Selected works are not in the library.")
            cursor = conn.execute(
                "INSERT INTO jobs (kind, status, total, payload, created_at, updated_at) "
                "VALUES ('update', 'queued', ?, ?, ?, ?)",
                (len(items), db.json_dumps({"force": bool(force)}), now, now),
            )
            job_id = cursor.lastrowid
            conn.executemany(
                "INSERT INTO job_items (job_id, work_id, title, formats, status, updated_at) "
                "VALUES (?, ?, ?, ?, 'queued', ?)",
                [(job_id, wid, title, fmts, ts) for wid, title, fmts, ts in items],
            )
        self._queue.put(job_id)
        return get_job(self.db_path, job_id)

    # ---------------------------------------------------------------- runner
    def _worker_should_exit(self) -> bool:
        current = threading.current_thread()
        with self._worker_lock:
            alive = self._alive_workers_locked()
            if len(alive) > self._target_workers and current in alive:
                self._threads.remove(current)
                return True
        return False

    def _remove_current_worker(self) -> None:
        current = threading.current_thread()
        with self._worker_lock:
            if current in self._threads:
                self._threads.remove(current)

    def _job_loop(self) -> None:
        while not self._stop.is_set():
            if self._worker_should_exit():
                return
            try:
                job_id = self._queue.get(timeout=0.2)
            except queue.Empty:
                continue
            if job_id is None:
                self._queue.task_done()
                current = threading.current_thread()
                with self._worker_lock:
                    alive = self._alive_workers_locked()
                    should_exit = self._stop.is_set() or (
                        len(alive) > self._target_workers and current in alive
                    )
                    if should_exit and current in self._threads:
                        self._threads.remove(current)
                if should_exit:
                    return
                continue
            try:
                self._run_job(job_id)
            except Exception as exc:  # pragma: no cover - defensive outer guard
                logger.exception("Job %s crashed", job_id)
                with db.connect(self.db_path) as conn:
                    conn.execute(
                        "UPDATE jobs SET status = 'failed', error = ?, updated_at = ? WHERE id = ?",
                        (f"Unexpected error: {exc}", db.utcnow(), job_id),
                    )
            finally:
                self._queue.task_done()

    def _cancel_requested(self, job_id: int) -> bool:
        with db.connect(self.db_path) as conn:
            row = conn.execute(
                "SELECT cancel_requested, status FROM jobs WHERE id = ?", (job_id,)
            ).fetchone()
            return bool(row is None or row["cancel_requested"] or row["status"] == "cancelled")

    def _run_job(self, job_id: int) -> None:
        with db.connect(self.db_path) as conn:
            row = conn.execute("SELECT * FROM jobs WHERE id = ?", (job_id,)).fetchone()
            if row is None:
                return
            if row["status"] == "cancelled" or row["cancel_requested"]:
                conn.execute(
                    "UPDATE jobs SET status = 'cancelled', updated_at = ? WHERE id = ?",
                    (db.utcnow(), job_id),
                )
                return
            kind = row["kind"]
            payload = db.json_loads(row["payload"], {})
            conn.execute(
                "UPDATE jobs SET status = 'running', updated_at = ? WHERE id = ?",
                (db.utcnow(), job_id),
            )

        if kind == "bulk":
            self._run_bulk_collector(job_id, payload)
            return

        with db.connect(self.db_path) as conn:
            item_rows = conn.execute(
                "SELECT * FROM job_items WHERE job_id = ? AND status = 'queued' ORDER BY id",
                (job_id,),
            ).fetchall()
            items = [_item_to_dict(item) for item in item_rows]
            conn.execute(
                "UPDATE jobs SET total = (SELECT COUNT(*) FROM job_items WHERE job_id = ?), "
                "updated_at = ? WHERE id = ?",
                (job_id, db.utcnow(), job_id),
            )

        if items:
            workers = max(1, self.settings.concurrency)
            with ThreadPoolExecutor(max_workers=workers, thread_name_prefix="ao3-dl") as pool:
                futures = {
                    pool.submit(self._process_item, job_id, item, payload): item for item in items
                }
                for future in as_completed(futures):
                    try:
                        future.result()
                    except Exception as exc:  # pragma: no cover - defensive
                        logger.exception("Job item crashed: %s", exc)

        self._finalize_job(job_id, payload)

    def _run_bulk_collector(self, job_id: int, payload: dict) -> None:
        """Scrape result IDs once and queue download jobs by exact IDs as chunks fill."""
        filters = normalize_filters(payload.get("filters") or {})
        formats = _normalize_formats(payload.get("formats"))
        limit = max(
            1,
            min(
                int(payload.get("limit") or self.settings.bulk_limit),
                self.settings.bulk_collect_max,
            ),
        )
        offset = max(0, int(payload.get("offset") or 0))
        chunk_size = max(1, self.settings.bulk_max)
        page = offset // 20 + 1
        skip = offset % 20
        first_page = True
        collected: list[tuple[int, str | None]] = []
        pending: list[tuple[int, str | None]] = []
        seen: set[int] = set()
        queued_job_ids: list[int] = []
        queued_count = 0

        def finish_cancelled() -> None:
            with db.connect(self.db_path) as conn:
                conn.execute(
                    "UPDATE jobs SET status = 'cancelled', total = ?, completed = ?, failed = 0, "
                    "message = ?, error = NULL, updated_at = ? WHERE id = ?",
                    (
                        len(collected),
                        len(collected),
                        f"Cancelled after collecting {len(collected)} work ID(s) and queueing "
                        f"{len(queued_job_ids)} download job(s).",
                        db.utcnow(),
                        job_id,
                    ),
                )

        def flush_chunk(chunk: list[tuple[int, str | None]]) -> None:
            nonlocal queued_count
            if not chunk:
                return
            ids = [wid for wid, _title in chunk]
            titles = {str(wid): title for wid, title in chunk if title}
            meta = {
                "source": "bulk",
                "collector_job_id": job_id,
                "chunk_index": len(queued_job_ids) + 1,
                "results_start": offset + queued_count + 1,
                "results_end": offset + queued_count + len(chunk),
            }
            created = self.submit_download(ids, formats, titles, meta=meta)
            if created and created.get("id"):
                queued_job_ids.append(int(created["id"]))
            queued_count += len(chunk)

        with db.connect(self.db_path) as conn:
            conn.execute(
                "UPDATE jobs SET total = ?, completed = 0, failed = 0, message = ?, updated_at = ? "
                "WHERE id = ?",
                (limit, f"Collecting search result IDs (0 / {limit})…", db.utcnow(), job_id),
            )

        try:
            while len(collected) < limit:
                if self._cancel_requested(job_id):
                    finish_cancelled()
                    return
                page_filters = dict(filters)
                page_filters["page"] = page
                result = self.client.search(page_filters)
                works = result.get("works") or []
                was_first_page = first_page
                if was_first_page and skip:
                    works = works[skip:]
                first_page = False
                for work in works:
                    if len(collected) >= limit:
                        break
                    wid = int(work["id"])
                    if wid in seen:
                        continue
                    seen.add(wid)
                    item = (wid, work.get("title"))
                    collected.append(item)
                    pending.append(item)
                    while len(pending) >= chunk_size:
                        if self._cancel_requested(job_id):
                            finish_cancelled()
                            return
                        chunk = pending[:chunk_size]
                        pending = pending[chunk_size:]
                        flush_chunk(chunk)
                queued_note = (
                    f", {len(queued_job_ids)} download job(s) queued" if queued_job_ids else ""
                )
                with db.connect(self.db_path) as conn:
                    conn.execute(
                        "UPDATE jobs SET total = ?, completed = ?, failed = 0, message = ?, "
                        "updated_at = ? WHERE id = ?",
                        (
                            limit,
                            len(collected),
                            f"Collecting search result IDs ({len(collected)} / {limit}"
                            f"{queued_note}, page {page})…",
                            db.utcnow(),
                            job_id,
                        ),
                    )
                if len(collected) >= limit:
                    break
                pages = result.get("pages") or 0
                if not works and not (was_first_page and skip):
                    break
                if pages and page >= pages:
                    break
                page += 1
                skip = 0
        except AO3Error as exc:
            with db.connect(self.db_path) as conn:
                conn.execute(
                    "UPDATE jobs SET status = 'failed', error = ?, message = NULL, total = ?, "
                    "completed = ?, updated_at = ? WHERE id = ?",
                    (
                        f"{exc} (after collecting {len(collected)} work ID(s), queueing "
                        f"{len(queued_job_ids)} download job(s))",
                        len(collected),
                        len(collected),
                        db.utcnow(),
                        job_id,
                    ),
                )
            return
        except Exception as exc:  # pragma: no cover - defensive
            logger.exception("Bulk ID collection failed")
            with db.connect(self.db_path) as conn:
                conn.execute(
                    "UPDATE jobs SET status = 'failed', error = ?, message = NULL, total = ?, "
                    "completed = ?, updated_at = ? WHERE id = ?",
                    (
                        f"Search failed: {exc}",
                        len(collected),
                        len(collected),
                        db.utcnow(),
                        job_id,
                    ),
                )
            return

        if not collected:
            with db.connect(self.db_path) as conn:
                conn.execute(
                    "UPDATE jobs SET status = 'completed', total = 0, completed = 0, failed = 0, "
                    "message = ?, error = NULL, updated_at = ? WHERE id = ?",
                    ("No search results found.", db.utcnow(), job_id),
                )
            return

        if self._cancel_requested(job_id):
            finish_cancelled()
            return
        if pending:
            flush_chunk(pending)

        with db.connect(self.db_path) as conn:
            conn.execute(
                "UPDATE jobs SET status = 'completed', total = ?, completed = ?, failed = 0, "
                "message = ?, error = NULL, payload = ?, updated_at = ? WHERE id = ?",
                (
                    len(collected),
                    len(collected),
                    f"Collected {len(collected)} work ID(s); queued {len(queued_job_ids)} "
                    f"download job(s).",
                    db.json_dumps(
                        {
                            **payload,
                            "filters": filters,
                            "formats": formats,
                            "limit": limit,
                            "offset": offset,
                            "queued_job_ids": queued_job_ids,
                        }
                    ),
                    db.utcnow(),
                    job_id,
                ),
            )

    def _process_item(self, job_id: int, item: dict, payload: dict) -> None:
        now = db.utcnow()
        if self._cancel_requested(job_id):
            with db.connect(self.db_path) as conn:
                conn.execute(
                    "UPDATE job_items SET status = 'cancelled', error = 'Cancelled', updated_at = ? "
                    "WHERE id = ?",
                    (now, item["id"]),
                )
                self._update_job_counts(conn, job_id)
            return

        with db.connect(self.db_path) as conn:
            conn.execute(
                "UPDATE job_items SET status = 'running', updated_at = ? WHERE id = ?",
                (now, item["id"]),
            )

        kind_row = None
        with db.connect(self.db_path) as conn:
            kind_row = conn.execute("SELECT kind FROM jobs WHERE id = ?", (job_id,)).fetchone()
        kind = kind_row["kind"] if kind_row else "download"

        status = "done"
        error: str | None = None
        files: list[str] = []
        try:
            if kind == "update":
                result = self._update_one(item, payload)
            elif kind == "convert":
                result = self._convert_one(item)
            else:
                result = self._download_one(item["work_id"], item["formats"])
            status = result.get("status", "done")
            files = result.get("files", [])
            warnings = result.get("warnings") or []
            if warnings:
                error = "; ".join(warnings)
        except (AO3Error, ValueError) as exc:
            status = "failed"
            error = str(exc)
        except Exception as exc:
            logger.exception("Unexpected download error")
            status = "failed"
            error = f"Unexpected error: {exc}"

        with db.connect(self.db_path) as conn:
            conn.execute(
                "UPDATE job_items SET status = ?, error = ?, files_created = ?, updated_at = ? "
                "WHERE id = ?",
                (status, error, db.json_dumps(files), db.utcnow(), item["id"]),
            )
            self._update_job_counts(conn, job_id)

    def _update_job_counts(self, conn, job_id: int) -> None:
        rows = conn.execute(
            "SELECT status, COUNT(*) AS count FROM job_items WHERE job_id = ? GROUP BY status",
            (job_id,),
        ).fetchall()
        counts = {row["status"]: row["count"] for row in rows}
        total = sum(counts.values())
        completed = counts.get("done", 0) + counts.get("skipped", 0)
        failed = counts.get("failed", 0)
        conn.execute(
            "UPDATE jobs SET total = ?, completed = ?, failed = ?, updated_at = ? WHERE id = ?",
            (total, completed, failed, db.utcnow(), job_id),
        )

    def _finalize_job(self, job_id: int, payload: dict) -> None:
        with db.connect(self.db_path) as conn:
            self._update_job_counts(conn, job_id)
            job = conn.execute("SELECT * FROM jobs WHERE id = ?", (job_id,)).fetchone()
            if job is None:
                return
            if job["status"] in {"failed", "cancelled"}:
                return
            rows = conn.execute(
                "SELECT status, COUNT(*) AS count FROM job_items WHERE job_id = ? GROUP BY status",
                (job_id,),
            ).fetchall()
            counts = {row["status"]: row["count"] for row in rows}
            total = sum(counts.values())
            failed = counts.get("failed", 0)
            cancelled = counts.get("cancelled", 0)
            if self._cancel_requested(job_id):
                conn.execute(
                    "UPDATE job_items SET status = 'cancelled', error = COALESCE(error, 'Cancelled'), "
                    "updated_at = ? WHERE job_id = ? AND status = 'queued'",
                    (db.utcnow(), job_id),
                )
            if cancelled or (job["cancel_requested"] and cancelled):
                status = "cancelled"
            elif total == 0:
                status = "completed"
            elif failed == total:
                status = "failed"
            elif failed > 0:
                status = "partial"
            else:
                status = "completed"
            error = job["error"]
            if status == "failed" and not error:
                first_error = conn.execute(
                    "SELECT error FROM job_items WHERE job_id = ? AND status = 'failed' AND error IS NOT NULL LIMIT 1",
                    (job_id,),
                ).fetchone()
                if first_error:
                    error = first_error["error"]
            conn.execute(
                "UPDATE jobs SET status = ?, error = ?, message = NULL, updated_at = ? WHERE id = ?",
                (status, error, db.utcnow(), job_id),
            )
            self._update_job_counts(conn, job_id)

    # ------------------------------------------------------------- work logic
    def _download_one(
        self, work_id: int, formats: list[str] | None, prefetched: dict | None = None
    ) -> dict:
        with self._locked_work(work_id):
            return self._download_one_locked(work_id, formats, prefetched)

    def _download_one_locked(
        self, work_id: int, formats: list[str] | None, prefetched: dict | None = None
    ) -> dict:
        requested = _normalize_formats(formats)
        fetch = prefetched or self.client.fetch_work(work_id)
        work_meta = fetch["work"]
        available_urls: dict[str, str] = fetch.get("format_urls") or {}
        work_id = int(work_id)

        with db.connect(self.db_path) as conn:
            existing = store.get_work(conn, work_id)
        existing_folder = existing.get("folder") if existing else None
        folder = existing_folder or folder_for_work(work_meta)

        downloaded: list[tuple[str, str, int]] = []
        warnings: list[str] = []
        fatal_login: LoginRequiredError | None = None

        for fmt in requested:
            filename = filename_for_format(work_meta.get("title"), work_id, fmt)
            relative = f"{folder}/{filename}"
            destination = safe_join(self.settings.downloads_dir, relative)
            try:
                if fmt in available_urls:
                    size = self.client.download_to_path(
                        available_urls[fmt],
                        destination,
                        fmt,
                        referer=f"{self.client.base_url}/works/{work_id}",
                    )
                elif fmt == "html":
                    size = self.client.download_html_fallback(work_id, destination)
                else:
                    warnings.append(f"{fmt.upper()} is not available for this work")
                    continue
            except LoginRequiredError as exc:
                fatal_login = exc
                if not downloaded:
                    raise
                warnings.append(f"{fmt.upper()}: {exc}")
                break
            except AO3Error as exc:
                warnings.append(f"{fmt.upper()}: {exc}")
                continue
            downloaded.append((fmt, relative, size))

        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            existing = store.get_work(conn, work_id)
            old_files = {f["format"]: f for f in (existing or {}).get("files", [])}
            if existing or downloaded:
                store.upsert_work(conn, work_meta, folder=folder)
                for fmt, relative, size in downloaded:
                    store.set_work_folder(conn, work_id, folder)
                    store.record_file(conn, work_id, fmt, relative, size, now)
                    old = old_files.get(fmt)
                    if old and old["relative_path"] != relative:
                        try:
                            old_path = safe_join(self.settings.downloads_dir, old["relative_path"])
                            old_path.unlink(missing_ok=True)
                        except (OSError, ValueError):
                            pass
            if fatal_login and not downloaded:
                raise fatal_login
            if not downloaded:
                message = "; ".join(warnings) or "No requested formats could be downloaded."
                if existing and available_urls:
                    # Metadata was refreshed; report the per-format failures.
                    pass
                raise DownloadError(message)

        return {
            "status": "done",
            "files": [fmt for fmt, _, _ in downloaded],
            "warnings": warnings,
        }

    def _convert_one(self, item: dict) -> dict:
        from .library.epub import EpubConversionError, convert_work_to_epub

        work_id = int(item["work_id"])
        try:
            with self._locked_work(work_id):
                convert_work_to_epub(self.settings, work_id, skip_existing=True)
            return {"status": "done", "files": ["epub"], "warnings": []}
        except EpubConversionError as exc:
            if exc.skipped:
                return {"status": "skipped", "files": [], "warnings": [str(exc)]}
            raise

    def _update_one(self, item: dict, payload: dict) -> dict:
        work_id = int(item["work_id"])
        force = bool(payload.get("force"))
        fetch = self.client.fetch_work(work_id)
        work_meta = fetch["work"]
        with db.connect(self.db_path) as conn:
            existing = store.get_work(conn, work_id)
        if existing is None:
            raise DownloadError(f"Work {work_id} is not in the library. Download it first.")

        stored_ts = existing.get("ao3_updated_at")
        new_ts = work_meta.get("ao3_updated_at")
        content_changed = bool(new_ts is not None and stored_ts != new_ts)
        chapter_changed = existing.get("chapters_current") != work_meta.get("chapters_current")
        date_changed = existing.get("updated_at") != work_meta.get("updated_at")
        missing_files = False
        for file in existing.get("files", []):
            try:
                path = safe_join(self.settings.downloads_dir, file["relative_path"])
                if not path.is_file():
                    missing_files = True
            except ValueError:
                missing_files = True
        if (
            not force
            and not content_changed
            and not chapter_changed
            and not date_changed
            and not missing_files
        ):
            with db.connect(self.db_path) as conn:
                store.upsert_work(conn, work_meta, folder=existing.get("folder"))
            return {"status": "skipped", "files": [], "warnings": []}

        formats = [file["format"] for file in existing.get("files", [])] or ["html"]
        result = self._download_one(work_id, formats, prefetched=fetch)
        result["status"] = "done"
        return result
