from __future__ import annotations

import logging
import os
import threading
from concurrent.futures import ThreadPoolExecutor, as_completed
from contextlib import contextmanager
from pathlib import Path

from . import db
from .ao3 import AO3Client, DownloadError, LoginRequiredError
from .ao3.errors import AO3Error
from .ao3.filters import FORMATS, normalize_filters
from .config import Settings
from .library import storage, store
from .library.paths import filename_for_format, folder_for_work, safe_join
from .sources.ffn.filters import normalize_filters as normalize_ffn_filters
from .sources.wattpad.filters import normalize_filters as normalize_wattpad_filters

logger = logging.getLogger(__name__)


def _item_to_dict(row) -> dict:
    item = dict(row)
    item["formats"] = db.json_loads(item.get("formats"), ["html"])
    item["files_created"] = db.json_loads(item.get("files_created"), [])
    return item


QUEUE_PAUSED_SETTING = "jobs_paused"


def _job_to_dict(row, items: list[dict] | None = None) -> dict:
    job = dict(row)
    job["payload"] = db.json_loads(job.get("payload"), {})
    job["cancel_requested"] = bool(job.get("cancel_requested"))
    job["pause_requested"] = bool(job.get("pause_requested"))
    if items is not None:
        job["items"] = items
    return job


def get_job(
    db_path: Path,
    job_id: int,
    include_items: bool = True,
    item_limit: int | None = None,
    item_offset: int = 0,
) -> dict | None:
    with db.connect(db_path) as conn:
        row = conn.execute("SELECT * FROM jobs WHERE id = ?", (job_id,)).fetchone()
        if row is None:
            return None
        items = None
        items_total = None
        if include_items:
            sql = "SELECT * FROM job_items WHERE job_id = ? ORDER BY id"
            params: list[object] = [job_id]
            if item_limit is not None:
                sql += " LIMIT ? OFFSET ?"
                params.extend((max(1, int(item_limit)), max(0, int(item_offset))))
            item_rows = conn.execute(sql, params).fetchall()
            items = [_item_to_dict(item) for item in item_rows]
            count_row = conn.execute(
                "SELECT COUNT(*) AS c FROM job_items WHERE job_id = ?", (job_id,)
            ).fetchone()
            items_total = int(count_row["c"]) if count_row else 0
        job = _job_to_dict(row, items)
        if items_total is not None:
            job["items_total"] = items_total
        return job


def list_jobs(
    db_path: Path,
    limit: int = 20,
    include_items: bool = False,
    offset: int = 0,
) -> list[dict]:
    with db.connect(db_path) as conn:
        rows = conn.execute(
            "SELECT * FROM jobs "
            "ORDER BY "
            "CASE status WHEN 'running' THEN 0 "
            "WHEN 'queued' THEN 1 WHEN 'paused' THEN 1 ELSE 2 END, "
            "CASE WHEN status IN ('queued', 'paused') "
            "THEN CASE WHEN sort_order > 0 THEN sort_order ELSE id END ELSE 0 END, "
            "CASE WHEN status = 'running' THEN id ELSE 0 END, "
            "id DESC LIMIT ? OFFSET ?",
            (max(1, min(500, limit)), max(0, int(offset))),
        ).fetchall()
        jobs: list[dict] = []
        for row in rows:
            items = None
            if include_items:
                item_rows = conn.execute(
                    "SELECT * FROM job_items WHERE job_id = ? ORDER BY id", (row["id"],)
                ).fetchall()
                items = [_item_to_dict(item) for item in item_rows]
            job = _job_to_dict(row, items)
            # Internal collector resume state: up to thousands of IDs per poll.
            job["payload"].pop("bulk_state", None)
            jobs.append(job)
        return jobs


def count_jobs(db_path: Path) -> int:
    with db.connect(db_path) as conn:
        row = conn.execute("SELECT COUNT(*) AS c FROM jobs").fetchone()
        return int(row["c"]) if row else 0


def cancel_job(db_path: Path, job_id: int) -> dict | None:
    now = db.utcnow()
    with db.connect(db_path) as conn:
        # Lock before reading so a worker cannot claim the job in between.
        conn.execute("BEGIN IMMEDIATE")
        row = conn.execute("SELECT * FROM jobs WHERE id = ?", (job_id,)).fetchone()
        if row is None:
            return None
        status = row["status"]
        if status in {"queued", "running", "paused"}:
            conn.execute(
                "UPDATE jobs SET cancel_requested = 1, pause_requested = 0, updated_at = ? "
                "WHERE id = ?",
                (now, job_id),
            )
            if status in {"queued", "paused"}:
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


def cancel_all_jobs(db_path: Path) -> int:
    """Cancel every queued, running, and paused job and their pending items.

    Queued and paused jobs are finalized immediately. Running jobs get a
    cancellation flag so their current work can finish and their worker will
    finalize them as cancelled; their queued items are marked cancelled now so
    callers get immediate feedback.
    """
    now = db.utcnow()
    with db.connect(db_path) as conn:
        conn.execute("BEGIN IMMEDIATE")
        rows = conn.execute(
            "SELECT id, status FROM jobs WHERE status IN ('queued', 'running', 'paused')"
        ).fetchall()
        if not rows:
            return 0
        job_ids = [int(row["id"]) for row in rows]
        placeholders = ",".join("?" for _ in job_ids)
        conn.execute(
            "UPDATE jobs SET cancel_requested = 1, pause_requested = 0, updated_at = ? "
            f"WHERE id IN ({placeholders})",
            (now, *job_ids),
        )
        immediate = [int(row["id"]) for row in rows if row["status"] in {"queued", "paused"}]
        if immediate:
            immediate_placeholders = ",".join("?" for _ in immediate)
            conn.execute(
                "UPDATE jobs SET status = 'cancelled', error = NULL, updated_at = ? "
                f"WHERE id IN ({immediate_placeholders})",
                (now, *immediate),
            )
        conn.execute(
            "UPDATE job_items SET status = 'cancelled', error = 'Cancelled', updated_at = ? "
            f"WHERE job_id IN ({placeholders}) AND status = 'queued'",
            (now, *job_ids),
        )
        return len(job_ids)


def clear_finished_jobs(db_path: Path) -> int:
    with db.connect(db_path) as conn:
        cursor = conn.execute(
            "DELETE FROM jobs WHERE status IN ('completed', 'partial', 'failed', 'cancelled')"
        )
        return cursor.rowcount


def _normalize_formats(formats: list[str] | None, source: str = "ao3") -> list[str]:
    result: list[str] = []
    allowed = {"html"} if str(source or "ao3").lower() in {"ffn", "wattpad"} else set(FORMATS)
    for fmt in formats or []:
        fmt = str(fmt).strip().lower()
        if fmt in allowed and fmt not in result:
            result.append(fmt)
    return result or ["html"]


class DownloadManager:
    """Queues and executes source-scoped jobs in independent worker pools."""

    def __init__(
        self,
        settings: Settings,
        client: AO3Client | None = None,
        clients: dict | None = None,
    ) -> None:
        self.settings = settings
        if clients is None:
            clients = {}
            if client is not None:
                source = str(getattr(client, "source", "ao3") or "ao3")
                clients[source] = client
        if clients is None:
            clients = {}
        self.clients: dict = clients if isinstance(clients, dict) else dict(clients)
        # Legacy attribute used by tests and single-source callers.
        self.client = self.clients.get("ao3") or client
        self.db_path = settings.db_path
        self.settings.ensure_dirs()
        self._wake = threading.Condition()
        self._stop = threading.Event()
        self._work_locks: dict[tuple[str, int], threading.Lock] = {}
        self._work_locks_guard = threading.Lock()
        self._worker_lock = threading.Lock()
        self._worker_seq = 0
        # ``_threads`` remains the AO3 pool for backwards compatibility;
        # additional pools are tracked separately.
        self._threads: list[threading.Thread] = []
        self._extra_threads: dict[str, list[threading.Thread]] = {}
        self._pool_targets: dict[str, int] = {"ao3": max(1, min(32, int(settings.job_workers)))}
        for source in self.clients:
            if source == "ao3":
                continue
            if source == "ffn":
                workers = settings.ffn_job_workers
            elif source == "wattpad":
                workers = getattr(settings, "wattpad_job_workers", 1)
            else:
                workers = 1
            self._pool_targets[source] = max(1, min(32, int(workers)))
            self._spawn_pool_threads(source, self._pool_targets[source])
        # EPUB conversion runs in its own always-available utility pool so it
        # is not blocked by download/update workers or the global queue pause.
        self._pool_targets["local"] = 1
        self._spawn_pool_threads("local", 1)
        self._queue_paused = self._read_queue_paused()
        self._prepare_pending_jobs()
        self._target_workers = max(1, min(32, int(settings.job_workers)))
        self.set_job_workers(self._target_workers)

    @property
    def queue_paused(self) -> bool:
        return self._queue_paused

    def _read_queue_paused(self) -> bool:
        with db.connect(self.db_path) as conn:
            return store.get_setting(conn, QUEUE_PAUSED_SETTING) == "1"

    def _prepare_pending_jobs(self) -> None:
        # Workers pull runnable jobs from SQLite by sort_order. When the queue
        # was globally paused before a restart, keep recovered queued jobs paused.
        if not self._queue_paused:
            return
        with db.connect(self.db_path) as conn:
            conn.execute(
                "UPDATE jobs SET status = 'paused', pause_requested = 0, updated_at = ? "
                "WHERE status = 'queued' AND cancel_requested = 0 AND source != 'local'",
                (db.utcnow(),),
            )

    def _notify_workers(self) -> None:
        with self._wake:
            self._wake.notify_all()

    def _alive_workers_locked(self) -> list[threading.Thread]:
        self._threads = [t for t in self._threads if t.is_alive()]
        return self._threads

    def _pool_threads(self, source: str) -> list[threading.Thread]:
        if source == "ao3":
            self._threads = [t for t in self._threads if t.is_alive()]
            return self._threads
        threads = [t for t in self._extra_threads.get(source, []) if t.is_alive()]
        self._extra_threads[source] = threads
        return threads

    def _spawn_pool_threads(self, source: str, count: int) -> None:
        if source == "local":
            # The local utility pool is created lazily when a convert job exists.
            if count <= 0:
                return
        threads = self._pool_threads(source)
        if len(threads) >= count:
            return
        for _ in range(count - len(threads)):
            self._worker_seq += 1
            thread = threading.Thread(
                target=self._job_loop,
                args=(source,),
                name=f"{source}-job-{self._worker_seq}",
                daemon=True,
            )
            if source == "ao3":
                self._threads.append(thread)
            else:
                self._extra_threads.setdefault(source, []).append(thread)
            thread.start()

    def set_job_workers(self, count: int) -> None:
        """Grow or shrink the AO3 background job worker pool without a restart."""
        count = max(1, min(32, int(count)))
        with self._worker_lock:
            self._target_workers = count
            self._pool_targets["ao3"] = count
            self._spawn_pool_threads("ao3", count)
        self._notify_workers()

    def set_source_job_workers(self, source: str, count: int) -> None:
        source = str(source or "ao3").lower()
        count = max(1, min(32, int(count)))
        with self._worker_lock:
            if source == "ao3":
                self._target_workers = count
            self._pool_targets[source] = count
            if source in self.clients or source == "local":
                self._spawn_pool_threads(source, count)
        self._notify_workers()

    def stop(self) -> None:
        if self._stop.is_set():
            return
        self._stop.set()
        self._notify_workers()
        with self._worker_lock:
            alive = list(self._alive_workers_locked())
            for _source, threads in self._extra_threads.items():
                alive.extend(thread for thread in threads if thread.is_alive())
        for thread in alive:
            thread.join(timeout=0.5)

    def _work_lock(self, source: str, work_id: int) -> threading.Lock:
        key = (str(source or "ao3"), int(work_id))
        with self._work_locks_guard:
            return self._work_locks.setdefault(key, threading.Lock())

    @contextmanager
    def locked_work(self, source: str, work_id: int):
        with self._work_lock(source, work_id):
            yield

    def source_client(self, source: str | None):
        source = str(source or "ao3").lower()
        client = self.clients.get(source)
        if client is None:
            if source == "ao3" and self.client is not None:
                return self.client
            if source == "wattpad":
                raise ValueError(
                    "Wattpad support is disabled. Set WATTPAD_ENABLED=true to enable it."
                )
            raise ValueError(
                f"The {source} source is not enabled. Set FFN_ENABLED=true to enable "
                "FanFiction.Net."
            )
        return client

    def _source_concurrency(self, source: str) -> int:
        source = str(source or "ao3").lower()
        if source == "ffn":
            return max(1, min(32, int(self.settings.ffn_concurrency)))
        if source == "wattpad":
            return max(1, min(32, int(getattr(self.settings, "wattpad_concurrency", 1))))
        if source == "local":
            return 1
        return max(1, min(32, int(self.settings.concurrency)))

    def _source_per_page(self, source: str, filters: dict | None = None) -> int:
        source = str(source or "ao3").lower()
        if source == "ffn":
            filters = filters or {}
            query = filters.get("query") or filters.get("keywords")
            return 25 if filters.get("category_path") and not query else 50
        return 20

    def _finish_job_insert(self, conn, job_id: int, source: str = "ao3") -> bool:
        """Assign queue order and paused state to a newly inserted job."""
        conn.execute("UPDATE jobs SET sort_order = ? WHERE id = ?", (job_id, job_id))
        # Local conversion jobs are independent from the download queue pause.
        paused = source != "local" and (
            self._queue_paused or store.get_setting(conn, QUEUE_PAUSED_SETTING) == "1"
        )
        if paused:
            conn.execute(
                "UPDATE jobs SET status = 'paused', updated_at = ? WHERE id = ?",
                (db.utcnow(), job_id),
            )
            return False
        return True

    # -------------------------------------------------------------- submitting
    def _validate_source(self, source: str | None) -> str:
        source = str(source or "ao3").strip().lower()
        if source not in self.clients and not (source == "ao3" and self.client is not None):
            if source == "ffn":
                raise ValueError(
                    "FanFiction.Net support is disabled. Set FFN_ENABLED=true to enable it."
                )
            if source == "wattpad":
                raise ValueError(
                    "Wattpad support is disabled. Set WATTPAD_ENABLED=true to enable it."
                )
            raise ValueError(f"Unknown source: {source}")
        return source

    def submit_download(
        self,
        work_ids: list[int],
        formats: list[str] | None = None,
        titles: dict[int, str] | None = None,
        meta: dict | None = None,
        source: str = "ao3",
    ) -> dict:
        source = self._validate_source(source)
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
        requested = _normalize_formats(formats, source)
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
                "INSERT INTO jobs (source, kind, status, total, payload, message, created_at, updated_at) "
                "VALUES (?, 'download', 'queued', ?, ?, NULL, ?, ?)",
                (source, len(ids), db.json_dumps(payload), now, now),
            )
            job_id = cursor.lastrowid
            conn.executemany(
                "INSERT INTO job_items (job_id, source, work_id, title, formats, status, updated_at) "
                "VALUES (?, ?, ?, ?, ?, 'queued', ?)",
                [
                    (job_id, source, wid, title_map.get(wid), db.json_dumps(requested), now)
                    for wid in ids
                ],
            )
            queued = self._finish_job_insert(conn, job_id, source)
        if queued:
            self._notify_workers()
        return get_job(self.db_path, job_id)

    def submit_download_items(
        self,
        items: list[dict],
        formats: list[str] | None = None,
        meta: dict | None = None,
    ) -> list[dict]:
        """Submit an explicit ``[{source, id/work_id, title}]`` selection.

        Mixed-source selections are split into one job per source so per-source
        worker pools and limiters stay independent.
        """
        grouped: dict[str, tuple[list[int], dict[str, str]]] = {}
        order: list[str] = []
        for entry in items or []:
            source = str(entry.get("source") or "ao3").strip().lower()
            raw_id = entry.get("id", entry.get("work_id"))
            try:
                wid = int(raw_id)
            except (TypeError, ValueError):
                continue
            if source not in grouped:
                grouped[source] = ([], {})
                order.append(source)
            ids, titles = grouped[source]
            if wid not in ids:
                ids.append(wid)
            if entry.get("title"):
                titles[str(wid)] = str(entry["title"])
        if not order:
            raise ValueError("No works selected.")
        jobs: list[dict] = []
        for source in order:
            ids, titles = grouped[source]
            if not ids:
                continue
            jobs.append(
                self.submit_download(
                    ids,
                    formats=formats,
                    titles=titles,
                    meta=meta,
                    source=source,
                )
            )
        if not jobs:
            raise ValueError("No works selected.")
        return jobs

    def submit_convert_items(
        self,
        items: list[dict],
        titles: dict[str, str] | None = None,
        force: bool = False,
        kind: str = "convert",
        formats: tuple[str, ...] = ("epub",),
    ) -> dict:
        entry_rows: list[tuple[int, str, str | None]] = []
        seen: set[tuple[str, int]] = set()
        title_map = titles or {}
        for entry in items or []:
            source = str(entry.get("source") or "ao3").strip().lower()
            raw_id = entry.get("id", entry.get("work_id"))
            try:
                wid = int(raw_id)
            except (TypeError, ValueError):
                continue
            if (source, wid) in seen:
                continue
            seen.add((source, wid))
            title = (
                entry.get("title") or title_map.get(f"{source}:{wid}") or title_map.get(str(wid))
            )
            entry_rows.append((wid, source, str(title) if title else None))
        if not entry_rows:
            raise ValueError("No works selected.")
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            filled: list[tuple[int, str, str | None, str, str]] = []
            for wid, source, title in entry_rows:
                if not title:
                    work = store.get_work(conn, source=source, work_id=wid)
                    if work is not None:
                        title = work.get("title")
                filled.append((wid, source, title, db.json_dumps(formats), now))
            cursor = conn.execute(
                "INSERT INTO jobs (source, kind, status, total, payload, message, created_at, updated_at) "
                "VALUES ('local', ?, 'queued', ?, ?, NULL, ?, ?)",
                (
                    kind,
                    len(filled),
                    db.json_dumps({"formats": formats, "force": bool(force)}),
                    now,
                    now,
                ),
            )
            job_id = cursor.lastrowid
            conn.executemany(
                "INSERT INTO job_items (job_id, source, work_id, title, formats, status, updated_at) "
                "VALUES (?, ?, ?, ?, ?, 'queued', ?)",
                [(job_id, source, wid, title, fmts, ts) for wid, source, title, fmts, ts in filled],
            )
            queued = self._finish_job_insert(conn, job_id, "local")
        if queued:
            with self._worker_lock:
                self._pool_targets.setdefault("local", 1)
                self._spawn_pool_threads("local", 1)
            self._notify_workers()
        return get_job(self.db_path, job_id)

    def submit_compress(self) -> dict | None:
        """Queue a job that zips the library files still stored plain, if any."""
        with db.connect(self.db_path) as conn:
            if conn.execute(
                "SELECT 1 FROM jobs WHERE kind = 'compress' "
                "AND status IN ('queued', 'running', 'paused')"
            ).fetchone():
                return None  # an earlier one resumes by itself
            rows = conn.execute(
                "SELECT f.source, f.work_id AS id, w.title, f.relative_path FROM files f "
                "JOIN works w ON w.source = f.source AND w.id = f.work_id "
                "WHERE f.format IN ('html', 'epub')"
            ).fetchall()
        # os.path instead of safe_join: only a check, and much faster on big libraries.
        base = str(self.settings.downloads_dir)
        plain = [dict(r) for r in rows if os.path.isfile(os.path.join(base, r["relative_path"]))]
        if not plain or self._stop.is_set():
            return None
        return self.submit_convert_items(plain, kind="compress", formats=("html", "epub"))

    def submit_convert(
        self,
        work_ids: list[int],
        titles: dict[str, str] | None = None,
        source: str | None = None,
        force: bool = False,
    ) -> dict:
        ids: dict[int, None] = {}  # ordered set: selections can be huge
        for raw in work_ids:
            try:
                wid = int(raw)
            except (TypeError, ValueError):
                continue
            ids[wid] = None
        if not ids:
            raise ValueError("No works selected.")
        title_map: dict[str, str] = {}
        for key, value in (titles or {}).items():
            title_map[str(key)] = value
        items: list[dict] = []
        with db.connect(self.db_path) as conn:
            for wid in ids:
                work_source = source
                if not work_source:
                    # Library-wide conversion can include both sources; infer
                    # the source for each work when the caller omitted it.
                    if store.get_work(conn, source="ao3", work_id=wid) is not None:
                        work_source = "ao3"
                    elif store.get_work(conn, source="ffn", work_id=wid) is not None:
                        work_source = "ffn"
                    elif store.get_work(conn, source="wattpad", work_id=wid) is not None:
                        work_source = "wattpad"
                work_source = (work_source or "ao3").lower()
                items.append(
                    {
                        "source": work_source,
                        "id": wid,
                        "title": title_map.get(str(wid)),
                    }
                )
        return self.submit_convert_items(items, force=force)

    def submit_bulk(
        self,
        filters: dict,
        formats: list[str] | None,
        limit: int,
        offset: int = 0,
        skip_existing: bool = False,
        source: str = "ao3",
    ) -> dict:
        source = self._validate_source(source)
        requested = _normalize_formats(formats, source)
        limit = max(1, min(int(limit or self.settings.bulk_limit), self.settings.bulk_collect_max))
        offset = max(0, int(offset or 0))
        if source == "ffn":
            normalized = normalize_ffn_filters(filters)
        elif source == "wattpad":
            normalized = normalize_wattpad_filters(filters)
        else:
            normalized = normalize_filters(filters)
        normalized["page"] = 1
        if source != "ao3":
            normalized["source"] = source
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            cursor = conn.execute(
                "INSERT INTO jobs (source, kind, status, total, payload, message, created_at, updated_at) "
                "VALUES (?, 'bulk', 'queued', 0, ?, 'Collecting search result IDs…', ?, ?)",
                (
                    source,
                    db.json_dumps(
                        {
                            "filters": normalized,
                            "formats": requested,
                            "limit": limit,
                            "offset": offset,
                            "skip_existing": bool(skip_existing),
                            "site_source": source,
                        }
                    ),
                    now,
                    now,
                ),
            )
            job_id = cursor.lastrowid
            queued = self._finish_job_insert(conn, job_id, source)
        if queued:
            self._notify_workers()
        return get_job(self.db_path, job_id)

    def submit_update(self, work_ids: list[int], force: bool = False, source: str = "ao3") -> dict:
        source = self._validate_source(source)
        ids: dict[int, None] = {}  # ordered set: selections can be huge
        for raw in work_ids:
            try:
                wid = int(raw)
            except (TypeError, ValueError):
                continue
            ids[wid] = None
        if not ids:
            raise ValueError("No works selected.")
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            items = []
            for wid in ids:
                work = store.get_work(conn, source=source, work_id=wid)
                if work is None:
                    continue
                formats = [f["format"] for f in work.get("files", [])] or ["html"]
                items.append((wid, work.get("title"), db.json_dumps(formats), now))
            if not items:
                raise ValueError("Selected works are not in the library.")
            cursor = conn.execute(
                "INSERT INTO jobs (source, kind, status, total, payload, created_at, updated_at) "
                "VALUES (?, 'update', 'queued', ?, ?, ?, ?)",
                (source, len(items), db.json_dumps({"force": bool(force)}), now, now),
            )
            job_id = cursor.lastrowid
            conn.executemany(
                "INSERT INTO job_items (job_id, source, work_id, title, formats, status, updated_at) "
                "VALUES (?, ?, ?, ?, ?, 'queued', ?)",
                [(job_id, source, wid, title, fmts, ts) for wid, title, fmts, ts in items],
            )
            queued = self._finish_job_insert(conn, job_id, source)
        if queued:
            self._notify_workers()
        return get_job(self.db_path, job_id)

    def submit_update_items(self, items: list[dict], force: bool = False) -> list[dict]:
        grouped: dict[str, dict[int, None]] = {}
        order: list[str] = []
        for entry in items or []:
            source = str(entry.get("source") or "ao3").strip().lower()
            raw_id = entry.get("id", entry.get("work_id"))
            try:
                wid = int(raw_id)
            except (TypeError, ValueError):
                continue
            if source not in grouped:
                grouped[source] = {}
                order.append(source)
            grouped[source][wid] = None
        jobs = []
        for source in order:
            if grouped[source]:
                jobs.append(self.submit_update(list(grouped[source]), force=force, source=source))
        if not jobs:
            raise ValueError("Selected works are not in the library.")
        return jobs

    # -------------------------------------------------------------- job controls
    def cancel_all(self) -> int:
        """Cancel all queued, running, and paused jobs."""
        cancelled = cancel_all_jobs(self.db_path)
        if cancelled:
            self._notify_workers()
        return cancelled

    def pause_all(self) -> bool:
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            store.set_setting(conn, QUEUE_PAUSED_SETTING, "1")
            conn.execute(
                "UPDATE jobs SET status = 'paused', pause_requested = 0, updated_at = ? "
                "WHERE status = 'queued' AND cancel_requested = 0 AND source != 'local'",
                (now,),
            )
            conn.execute(
                "UPDATE jobs SET pause_requested = 1, updated_at = ? "
                "WHERE status = 'running' AND cancel_requested = 0 AND source != 'local'",
                (now,),
            )
        self._queue_paused = True
        return self._queue_paused

    def resume_all(self) -> bool:
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            store.set_setting(conn, QUEUE_PAUSED_SETTING, "0")
            conn.execute(
                "UPDATE jobs SET pause_requested = 0, updated_at = ? "
                "WHERE status = 'running' AND pause_requested = 1 AND cancel_requested = 0",
                (now,),
            )
            conn.execute(
                "UPDATE jobs SET status = 'queued', pause_requested = 0, updated_at = ? "
                "WHERE status = 'paused' AND cancel_requested = 0",
                (now,),
            )
        self._queue_paused = False
        self._notify_workers()
        return self._queue_paused

    def pause_job(self, job_id: int) -> dict | None:
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            # Conditional UPDATEs avoid clobbering a job a worker just claimed.
            conn.execute(
                "UPDATE jobs SET status = 'paused', pause_requested = 0, updated_at = ? "
                "WHERE id = ? AND status = 'queued' AND cancel_requested = 0",
                (now, job_id),
            )
            conn.execute(
                "UPDATE jobs SET pause_requested = 1, updated_at = ? "
                "WHERE id = ? AND status = 'running' AND cancel_requested = 0",
                (now, job_id),
            )
            row = conn.execute("SELECT id FROM jobs WHERE id = ?", (job_id,)).fetchone()
            if row is None:
                return None
        return get_job(self.db_path, job_id)

    def resume_job(self, job_id: int) -> dict | None:
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            queued = conn.execute(
                "UPDATE jobs SET status = 'queued', pause_requested = 0, updated_at = ? "
                "WHERE id = ? AND status = 'paused' AND cancel_requested = 0",
                (now, job_id),
            ).rowcount
            conn.execute(
                "UPDATE jobs SET pause_requested = 0, updated_at = ? "
                "WHERE id = ? AND status = 'running' AND pause_requested = 1 "
                "AND cancel_requested = 0",
                (now, job_id),
            )
            row = conn.execute("SELECT id FROM jobs WHERE id = ?", (job_id,)).fetchone()
            if row is None:
                return None
        if queued:
            self._notify_workers()
        return get_job(self.db_path, job_id)

    def retry_job(self, job_id: int) -> dict | None:
        """Queue the failed and cancelled works of a finished job again."""
        now = db.utcnow()
        with db.connect(self.db_path) as conn:
            conn.execute("BEGIN IMMEDIATE")
            row = conn.execute("SELECT * FROM jobs WHERE id = ?", (job_id,)).fetchone()
            if row is None:
                return None
            if row["status"] not in {"partial", "failed", "cancelled"}:
                raise ValueError("Only finished jobs can be retried.")
            source = row["source"] or "ao3"
            if source != "local":
                self._validate_source(source)
            items = conn.execute(
                "UPDATE job_items SET status = 'queued', error = NULL, message = NULL, "
                "updated_at = ? WHERE job_id = ? AND status IN ('failed', 'cancelled')",
                (now, job_id),
            ).rowcount
            if not items:
                raise ValueError("This job has no failed works to retry.")
            conn.execute(
                "UPDATE jobs SET status = 'queued', error = NULL, message = NULL, "
                "cancel_requested = 0, pause_requested = 0, updated_at = ? WHERE id = ?",
                (now, job_id),
            )
            self._update_job_counts(conn, job_id)
            queued = self._finish_job_insert(conn, job_id, source)
        if queued:
            self._notify_workers()
        return get_job(self.db_path, job_id)

    def move_job(self, job_id: int, direction: str) -> dict | None:
        if direction not in {"up", "down"}:
            raise ValueError("Direction must be 'up' or 'down'.")
        moved = False
        with db.connect(self.db_path) as conn:
            row = conn.execute("SELECT status, source FROM jobs WHERE id = ?", (job_id,)).fetchone()
            if row is None:
                return None
            if row["status"] in {"queued", "paused"}:
                # Each source pool claims its own queue, so reordering only
                # needs to affect jobs belonging to the same source.
                rows = conn.execute(
                    "SELECT id FROM jobs WHERE status IN ('queued', 'paused') AND source = ? "
                    "ORDER BY CASE WHEN sort_order > 0 THEN sort_order ELSE id END, id",
                    (row["source"] or "ao3",),
                ).fetchall()
                ids = [int(item["id"]) for item in rows]
                index = ids.index(job_id)
                target = index - 1 if direction == "up" else index + 1
                if 0 <= target < len(ids):
                    ids[index], ids[target] = ids[target], ids[index]
                    for position, current_id in enumerate(ids, start=1):
                        conn.execute(
                            "UPDATE jobs SET sort_order = ? WHERE id = ?",
                            (position, current_id),
                        )
                    moved = True
        if moved:
            self._notify_workers()
        return get_job(self.db_path, job_id)

    # ---------------------------------------------------------------- runner
    def _worker_should_exit(self, source: str = "ao3") -> bool:
        current = threading.current_thread()
        with self._worker_lock:
            if source == "ao3":
                alive = self._alive_workers_locked()
                target = self._target_workers
                if len(alive) > target and current in alive:
                    self._threads.remove(current)
                    return True
            else:
                threads = self._extra_threads.setdefault(source, [])
                alive = [thread for thread in threads if thread.is_alive()]
                self._extra_threads[source] = alive
                target = self._pool_targets.get(source, 1)
                if len(alive) > target and current in alive:
                    alive.remove(current)
                    return True
        return False

    def _remove_current_worker(self, source: str = "ao3") -> None:
        current = threading.current_thread()
        with self._worker_lock:
            if source == "ao3":
                if current in self._threads:
                    self._threads.remove(current)
            elif current in self._extra_threads.get(source, []):
                self._extra_threads[source].remove(current)

    def _job_loop(self, source: str = "ao3") -> None:
        while not self._stop.is_set():
            if self._worker_should_exit(source):
                return
            try:
                job_id = self._claim_next_job(source)
            except Exception:  # e.g. "database is locked": retry, don't lose the worker
                logger.exception("Could not claim the next %s job", source)
                job_id = None
            if job_id is None:
                with self._wake:
                    if self._stop.is_set():
                        return
                    self._wake.wait(timeout=1.0)
                continue
            try:
                self._run_job(job_id)
            except Exception as exc:  # pragma: no cover - defensive outer guard
                logger.exception("Job %s crashed", job_id)
                with db.connect(self.db_path) as conn:
                    conn.execute(
                        "UPDATE jobs SET status = 'failed', error = ?, pause_requested = 0, "
                        "updated_at = ? WHERE id = ?",
                        (f"Unexpected error: {exc}", db.utcnow(), job_id),
                    )

    def _claim_next_job(self, source: str = "ao3") -> int | None:
        """Atomically claim the next runnable queued job for one source pool."""
        source = str(source or "ao3").lower()
        while not self._stop.is_set():
            with db.connect(self.db_path) as conn:
                row = conn.execute(
                    "SELECT id FROM jobs WHERE status = 'queued' AND source = ? "
                    "ORDER BY CASE WHEN sort_order > 0 THEN sort_order ELSE id END, id "
                    "LIMIT 1",
                    (source,),
                ).fetchone()
                if row is None:
                    return None
                job_id = int(row["id"])
                cursor = conn.execute(
                    "UPDATE jobs SET status = 'running', pause_requested = 0, updated_at = ? "
                    "WHERE id = ? AND status = 'queued' AND source = ?",
                    (db.utcnow(), job_id, source),
                )
                if cursor.rowcount == 1:
                    return job_id
        return None

    def _job_controls(self, job_id: int) -> tuple[bool, bool]:
        """Return (cancel_requested, pause_requested) for a job."""
        with db.connect(self.db_path) as conn:
            row = conn.execute(
                "SELECT cancel_requested, pause_requested, status FROM jobs WHERE id = ?",
                (job_id,),
            ).fetchone()
            if row is None:
                return True, False
            cancel = bool(row["cancel_requested"]) or row["status"] == "cancelled"
            paused = row["status"] == "paused" or (
                row["status"] == "running" and bool(row["pause_requested"])
            )
            return cancel, paused

    def _run_job(self, job_id: int) -> None:
        with db.connect(self.db_path) as conn:
            row = conn.execute("SELECT * FROM jobs WHERE id = ?", (job_id,)).fetchone()
            if row is None:
                return
            if row["status"] == "cancelled" or row["cancel_requested"]:
                conn.execute(
                    "UPDATE jobs SET status = 'cancelled', pause_requested = 0, updated_at = ? "
                    "WHERE id = ?",
                    (db.utcnow(), job_id),
                )
                return
            if row["status"] != "running":
                return
            kind = row["kind"]
            source = row["source"] or "ao3"
            payload = db.json_loads(row["payload"], {})

        if kind == "bulk":
            self._run_bulk_collector(job_id, payload, source)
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
            workers = self._source_concurrency(source)
            if kind == "compress":  # CPU-bound, and zlib/bz2/lzma release the GIL
                workers = max(1, min(4, (os.cpu_count() or 2) // 2))
            with ThreadPoolExecutor(max_workers=workers, thread_name_prefix=f"{source}-dl") as pool:
                futures = {
                    pool.submit(self._process_item, job_id, item, payload): item for item in items
                }
                for future in as_completed(futures):
                    try:
                        future.result()
                    except Exception as exc:  # pragma: no cover - defensive
                        logger.exception("Job item crashed: %s", exc)

        self._finalize_job(job_id, payload)

    def _ready_library_ids(self, formats: list[str], source: str = "ao3") -> set[int]:
        """Return work IDs in the library that have all requested formats on disk."""
        wanted = set(formats)
        if not wanted:
            return set()
        placeholders = ",".join("?" for _ in wanted)
        with db.connect(self.db_path) as conn:
            rows = conn.execute(
                f"SELECT source, work_id, format, relative_path FROM files "
                f"WHERE source = ? AND format IN ({placeholders})",
                (source, *tuple(sorted(wanted))),
            ).fetchall()
        by_work: dict[int, dict[str, str]] = {}
        for row in rows:
            by_work.setdefault(int(row["work_id"]), {})[row["format"]] = row["relative_path"]
        ready: set[int] = set()
        for work_id, files in by_work.items():
            if set(files) != wanted:
                continue
            present = True
            for relative in files.values():
                try:
                    if not storage.exists(safe_join(self.settings.downloads_dir, relative)):
                        present = False
                        break
                except ValueError:
                    present = False
                    break
            if present:
                ready.add(work_id)
        return ready

    def _run_bulk_collector(self, job_id: int, payload: dict, source: str = "ao3") -> None:
        """Scrape result IDs once and queue download jobs by exact IDs as chunks fill."""
        source = str(source or "ao3").lower()
        if source == "ffn":
            filters = normalize_ffn_filters(payload.get("filters") or {})
        elif source == "wattpad":
            filters = normalize_wattpad_filters(payload.get("filters") or {})
        else:
            filters = normalize_filters(payload.get("filters") or {})
        formats = _normalize_formats(payload.get("formats"), source)
        skip_existing = bool(payload.get("skip_existing"))
        client = self.source_client(source)
        limit = max(
            1,
            min(
                int(payload.get("limit") or self.settings.bulk_limit),
                self.settings.bulk_collect_max,
            ),
        )
        offset = max(0, int(payload.get("offset") or 0))
        chunk_size = max(1, self.settings.bulk_max)
        base_payload = {k: v for k, v in payload.items() if k != "bulk_state"}
        saved = payload.get("bulk_state") if isinstance(payload.get("bulk_state"), dict) else {}

        def load_items(key: str) -> list[tuple[int, str | None]]:
            loaded: list[tuple[int, str | None]] = []
            for entry in saved.get(key) or []:
                if not isinstance(entry, (list, tuple)) or not entry:
                    continue
                try:
                    wid = int(entry[0])
                except (TypeError, ValueError):
                    continue
                title = entry[1] if len(entry) > 1 else None
                loaded.append((wid, title if title is None else str(title)))
            return loaded

        collected = load_items("collected")
        pending = load_items("pending")
        seen = {wid for wid, _title in collected}
        try:
            skipped = max(0, int(saved.get("skipped") or 0))
        except (TypeError, ValueError):
            skipped = 0
        ready_existing = self._ready_library_ids(formats, source) if skip_existing else set()
        try:
            queued_job_ids = [int(value) for value in (saved.get("queued_job_ids") or [])]
        except (TypeError, ValueError):
            queued_job_ids = []
        queued_count = max(0, len(collected) - len(pending))
        default_per_page = self._source_per_page(source, filters)
        try:
            page = max(1, int(saved.get("page") or (offset // default_per_page + 1)))
        except (TypeError, ValueError):
            page = offset // default_per_page + 1
        try:
            skip = max(0, int(saved.get("skip", offset % default_per_page)))
        except (TypeError, ValueError):
            skip = offset % default_per_page
        first_page = bool(saved.get("first_page", True))

        def finish_cancelled() -> None:
            with db.connect(self.db_path) as conn:
                conn.execute(
                    "UPDATE jobs SET status = 'cancelled', pause_requested = 0, total = ?, "
                    "completed = ?, failed = 0, message = ?, error = NULL, updated_at = ? "
                    "WHERE id = ?",
                    (
                        len(collected),
                        len(collected),
                        f"Cancelled after collecting {len(collected)} work ID(s) and queueing "
                        f"{len(queued_job_ids)} download job(s).",
                        db.utcnow(),
                        job_id,
                    ),
                )

        def resumable_payload() -> str:
            return db.json_dumps(
                {
                    **base_payload,
                    "bulk_state": {
                        "collected": [[wid, title] for wid, title in collected],
                        "pending": [[wid, title] for wid, title in pending],
                        "queued_job_ids": list(queued_job_ids),
                        "page": page,
                        "skip": skip,
                        "first_page": first_page,
                        "skipped": skipped,
                    },
                }
            )

        def persist_stopped(status: str = "paused") -> None:
            """Save the collector state so a resume or a restart continues from here."""
            queued_note = (
                f"; {len(queued_job_ids)} download job(s) queued" if queued_job_ids else ""
            )
            if skipped:
                queued_note += f"; {skipped} skipped (already in library)"
            now = db.utcnow()
            with db.connect(self.db_path) as conn:
                current = conn.execute(
                    "SELECT cancel_requested, status FROM jobs WHERE id = ?", (job_id,)
                ).fetchone()
                if current is not None and (
                    current["cancel_requested"] or current["status"] == "cancelled"
                ):
                    conn.execute(
                        "UPDATE jobs SET status = 'cancelled', pause_requested = 0, total = ?, "
                        "completed = ?, failed = 0, message = ?, error = NULL, updated_at = ? "
                        "WHERE id = ?",
                        (
                            len(collected),
                            len(collected),
                            f"Cancelled after collecting {len(collected)} work ID(s) and queueing "
                            f"{len(queued_job_ids)} download job(s).",
                            now,
                            job_id,
                        ),
                    )
                    return
                conn.execute(
                    "UPDATE jobs SET status = ?, pause_requested = 0, total = ?, "
                    "completed = ?, failed = 0, message = ?, error = NULL, payload = ?, "
                    "updated_at = ? WHERE id = ?",
                    (
                        status,
                        limit,
                        len(collected),
                        f"Paused after collecting {len(collected)} / {limit} ID(s){queued_note}.",
                        resumable_payload(),
                        now,
                        job_id,
                    ),
                )

        def flush_chunk(chunk: list[tuple[int, str | None]]) -> None:
            nonlocal queued_count
            if not chunk:
                return
            ids = [wid for wid, _title in chunk]
            titles = {str(wid): title for wid, title in chunk if title}
            scanned_before = queued_count + skipped
            meta = {
                "source": "bulk",
                "site_source": source,
                "collector_job_id": job_id,
                "chunk_index": len(queued_job_ids) + 1,
                "results_start": offset + scanned_before + 1,
                "results_end": offset + scanned_before + len(chunk),
            }
            created = self.submit_download(ids, formats, titles, meta=meta, source=source)
            if created and created.get("id"):
                queued_job_ids.append(int(created["id"]))
            queued_count += len(chunk)
            # An abrupt restart must not queue this chunk a second time.
            with db.connect(self.db_path) as conn:
                conn.execute(
                    "UPDATE jobs SET payload = ? WHERE id = ?", (resumable_payload(), job_id)
                )

        with db.connect(self.db_path) as conn:
            conn.execute(
                "UPDATE jobs SET total = ?, completed = ?, failed = 0, message = ?, updated_at = ? "
                "WHERE id = ?",
                (
                    limit,
                    len(collected),
                    f"Collecting search result IDs ({len(collected)} / {limit})…",
                    db.utcnow(),
                    job_id,
                ),
            )

        try:
            while len(collected) < limit:
                cancel, paused = self._job_controls(job_id)
                if cancel:
                    finish_cancelled()
                    return
                if paused or self._stop.is_set():
                    persist_stopped("paused" if paused else "queued")
                    return
                page_filters = dict(filters)
                page_filters["page"] = page
                result = client.search(page_filters, priority="low")
                cancel, paused = self._job_controls(job_id)
                if cancel:
                    finish_cancelled()
                    return
                if paused or self._stop.is_set():
                    persist_stopped("paused" if paused else "queued")
                    return
                works = result.get("works") or []
                was_first_page = first_page
                if was_first_page and skip:
                    works = works[skip:]
                for work in works:
                    if len(collected) >= limit:
                        break
                    wid = int(work["id"])
                    if wid in seen:
                        continue
                    seen.add(wid)
                    if skip_existing and wid in ready_existing:
                        skipped += 1
                        continue
                    item = (wid, work.get("title"))
                    collected.append(item)
                    pending.append(item)
                    while len(pending) >= chunk_size:
                        cancel, _paused = self._job_controls(job_id)
                        if cancel:
                            finish_cancelled()
                            return
                        chunk = pending[:chunk_size]
                        pending = pending[chunk_size:]
                        flush_chunk(chunk)
                queued_note = (
                    f", {len(queued_job_ids)} download job(s) queued" if queued_job_ids else ""
                )
                skipped_note = f", {skipped} skipped (already in library)" if skipped else ""
                with db.connect(self.db_path) as conn:
                    conn.execute(
                        "UPDATE jobs SET total = ?, completed = ?, failed = 0, message = ?, "
                        "updated_at = ? WHERE id = ?",
                        (
                            limit,
                            len(collected),
                            f"Collecting search result IDs ({len(collected)} / {limit}"
                            f"{queued_note}{skipped_note}, page {page})…",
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
                first_page = False
        except Exception as exc:
            if self._stop.is_set():
                # The client was closed under us by a shutdown: resume next start.
                persist_stopped("queued")
                return
            if not isinstance(exc, AO3Error):
                logger.exception("Bulk ID collection failed")
                exc = AO3Error(f"Search failed: {exc}")
            with db.connect(self.db_path) as conn:
                conn.execute(
                    "UPDATE jobs SET status = 'failed', error = ?, message = NULL, total = ?, "
                    "completed = ?, pause_requested = 0, updated_at = ? WHERE id = ?",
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

        if not collected:
            message = (
                f"No new works to download; {skipped} already in library."
                if skipped
                else "No search results found."
            )
            with db.connect(self.db_path) as conn:
                conn.execute(
                    "UPDATE jobs SET status = 'completed', pause_requested = 0, total = 0, "
                    "completed = 0, failed = 0, message = ?, error = NULL, updated_at = ? "
                    "WHERE id = ?",
                    (message, db.utcnow(), job_id),
                )
            return

        cancel, _paused = self._job_controls(job_id)
        if cancel:
            finish_cancelled()
            return
        if pending:
            flush_chunk(pending)

        if skipped:
            completion = (
                f"Collected {len(collected)} work ID(s); queued {len(queued_job_ids)} "
                f"download job(s). Skipped {skipped} already in library."
            )
        else:
            completion = (
                f"Collected {len(collected)} work ID(s); queued {len(queued_job_ids)} "
                f"download job(s)."
            )
        with db.connect(self.db_path) as conn:
            conn.execute(
                "UPDATE jobs SET status = 'completed', pause_requested = 0, total = ?, "
                "completed = ?, failed = 0, message = ?, error = NULL, payload = ?, "
                "updated_at = ? WHERE id = ?",
                (
                    len(collected),
                    len(collected),
                    completion,
                    db.json_dumps(
                        {
                            **base_payload,
                            "filters": filters,
                            "formats": formats,
                            "limit": limit,
                            "offset": offset,
                            "skip_existing": skip_existing,
                            "queued_job_ids": queued_job_ids,
                        }
                    ),
                    db.utcnow(),
                    job_id,
                ),
            )

    def _set_item_message(self, item_id: int, message: str | None) -> None:
        with db.connect(self.db_path) as conn:
            conn.execute(
                "UPDATE job_items SET message = ?, updated_at = ? WHERE id = ?",
                (message, db.utcnow(), item_id),
            )

    def _process_item(self, job_id: int, item: dict, payload: dict) -> None:
        now = db.utcnow()
        cancel, paused = self._job_controls(job_id)
        if cancel:
            with db.connect(self.db_path) as conn:
                conn.execute(
                    "UPDATE job_items SET status = 'cancelled', error = 'Cancelled', updated_at = ? "
                    "WHERE id = ?",
                    (now, item["id"]),
                )
                self._update_job_counts(conn, job_id)
            return
        if paused or self._stop.is_set():
            # Leave this item queued so a later resume or restart picks it up.
            return

        with db.connect(self.db_path) as conn:
            conn.execute(
                "UPDATE job_items SET status = 'running', message = NULL, updated_at = ? "
                "WHERE id = ?",
                (now, item["id"]),
            )

        kind_row = None
        with db.connect(self.db_path) as conn:
            kind_row = conn.execute(
                "SELECT kind, source FROM jobs WHERE id = ?", (job_id,)
            ).fetchone()
        kind = kind_row["kind"] if kind_row else "download"
        job_source = (kind_row["source"] if kind_row else None) or "ao3"
        item_source = str(item.get("source") or job_source or "ao3").lower()

        status = "done"
        error: str | None = None
        files: list[str] = []

        def report_progress(done, total, label=None) -> None:
            try:
                if not total or int(total) <= 1:
                    return
                text = f"Chapter {int(done)}/{int(total)}"
                if label:
                    text += f": {label}"
                self._set_item_message(item["id"], text[:500])
            except Exception:  # pragma: no cover - progress is best-effort
                pass

        try:
            if kind == "update":
                result = self._update_one(item_source, item, payload, progress=report_progress)
            elif kind == "convert":
                result = self._convert_one(item, payload)
            elif kind == "compress":
                result = self._compress_one(item)
            else:
                result = self._download_one(
                    item_source, item["work_id"], item["formats"], progress=report_progress
                )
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

        if status == "failed" and self._stop.is_set():
            # Shutdown closes the source clients mid-download; retry on next start.
            status, error = "queued", None

        with db.connect(self.db_path) as conn:
            conn.execute(
                "UPDATE job_items SET status = ?, error = ?, files_created = ?, "
                "message = CASE WHEN ? IN ('done', 'skipped') THEN message ELSE NULL END, "
                "updated_at = ? WHERE id = ?",
                (status, error, db.json_dumps(files), status, db.utcnow(), item["id"]),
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
            if job["status"] in {"failed", "cancelled", "paused"}:
                return
            now = db.utcnow()
            if job["cancel_requested"]:
                conn.execute(
                    "UPDATE job_items SET status = 'cancelled', "
                    "error = COALESCE(error, 'Cancelled'), updated_at = ? "
                    "WHERE job_id = ? AND status IN ('queued', 'running')",
                    (now, job_id),
                )
            rows = conn.execute(
                "SELECT status, COUNT(*) AS count FROM job_items WHERE job_id = ? GROUP BY status",
                (job_id,),
            ).fetchall()
            counts = {row["status"]: row["count"] for row in rows}
            total = sum(counts.values())
            failed = counts.get("failed", 0)
            cancelled = counts.get("cancelled", 0)
            remaining = counts.get("queued", 0) + counts.get("running", 0)
            requeue = False
            if remaining > 0 and not job["cancel_requested"]:
                # A run paused (or was resumed while skipping queued items): stop
                # here and let a worker pick up the remaining items later.
                next_status = "paused" if job["pause_requested"] else "queued"
                conn.execute(
                    "UPDATE jobs SET status = ?, pause_requested = 0, updated_at = ? WHERE id = ?",
                    (next_status, now, job_id),
                )
                requeue = next_status == "queued"
            else:
                if job["cancel_requested"] or cancelled:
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
                        "SELECT error FROM job_items WHERE job_id = ? AND status = 'failed' "
                        "AND error IS NOT NULL LIMIT 1",
                        (job_id,),
                    ).fetchone()
                    if first_error:
                        error = first_error["error"]
                conn.execute(
                    "UPDATE jobs SET status = ?, error = ?, message = NULL, pause_requested = 0, "
                    "updated_at = ? WHERE id = ?",
                    (status, error, now, job_id),
                )
                self._update_job_counts(conn, job_id)
        if requeue:
            self._notify_workers()

    # ------------------------------------------------------------- work logic
    def _download_with_client(
        self,
        client,
        source: str,
        fetch: dict,
        fmt: str,
        destination: Path,
        work_id: int,
        progress=None,
    ) -> int:
        # Prefer the progressive download method unless a fake/legacy client
        # overrode download_work_file on the instance (as tests do).
        overrides = getattr(client, "__dict__", {})
        if progress is not None and (
            "download_work_file_with_progress" in overrides
            or (
                hasattr(client, "download_work_file_with_progress")
                and "download_work_file" not in overrides
            )
        ):
            return client.download_work_file_with_progress(
                fetch, fmt, destination, priority="low", progress=progress
            )
        if hasattr(client, "download_work_file"):
            return client.download_work_file(fetch, fmt, destination, priority="low")
        # Backwards-compatible path for minimal fake/legacy AO3 clients.
        available_urls = fetch.get("format_urls") or {}
        if fmt in available_urls:
            return client.download_to_path(
                available_urls[fmt],
                destination,
                fmt,
                referer=f"{client.base_url}/works/{work_id}",
            )
        if fmt == "html":
            return client.download_html_fallback(work_id, destination)
        raise DownloadError(f"{fmt.upper()} is not available for this work.")

    def _download_one(
        self,
        source: str,
        work_id: int,
        formats: list[str] | None,
        prefetched: dict | None = None,
        progress=None,
    ) -> dict:
        with self.locked_work(source, work_id):
            return self._download_one_locked(
                source, work_id, formats, prefetched, progress=progress
            )

    def _download_one_locked(
        self,
        source: str,
        work_id: int,
        formats: list[str] | None,
        prefetched: dict | None = None,
        progress=None,
    ) -> dict:
        source = str(source or "ao3").lower()
        client = self.source_client(source)
        requested = _normalize_formats(formats, source)
        fetch = prefetched or client.fetch_work(work_id, priority="low")
        work_meta = dict(fetch["work"])
        work_meta["source"] = work_meta.get("source") or source
        available_urls: dict[str, str] = fetch.get("format_urls") or {}
        available_formats = {str(fmt).strip().lower() for fmt in (fetch.get("formats") or [])}
        if not available_formats and available_urls:
            available_formats = set(available_urls)
        work_id = int(work_id)

        with db.connect(self.db_path) as conn:
            existing = store.get_work(conn, source=source, work_id=work_id)
        existing_folder = existing.get("folder") if existing else None
        folder = existing_folder or folder_for_work(work_meta, source)

        downloaded: list[tuple[str, str, int]] = []
        warnings: list[str] = []
        fatal_login: LoginRequiredError | None = None

        for fmt in requested:
            filename = filename_for_format(work_meta.get("title"), work_id, fmt)
            relative = f"{folder}/{filename}"
            destination = safe_join(self.settings.downloads_dir, relative)
            if fmt not in available_formats and not (fmt == "html" and source == "ao3"):
                warnings.append(f"{fmt.upper()} is not available for this work")
                continue
            try:
                size = self._download_with_client(
                    client,
                    source,
                    fetch,
                    fmt,
                    destination,
                    work_id,
                    progress=progress,
                )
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
            existing = store.get_work(conn, source=source, work_id=work_id)
            old_files = {f["format"]: f for f in (existing or {}).get("files", [])}
            if existing or downloaded:
                store.upsert_work(conn, work_meta, folder=folder)
                for fmt, relative, size in downloaded:
                    store.set_work_folder(conn, source=source, work_id=work_id, folder=folder)
                    store.record_file(
                        conn,
                        source=source,
                        work_id=work_id,
                        fmt=fmt,
                        relative_path=relative,
                        size=size,
                        downloaded_at=now,
                        origin=source,
                    )
                    old = old_files.get(fmt)
                    if old and old["relative_path"] != relative:
                        try:
                            old_path = safe_join(self.settings.downloads_dir, old["relative_path"])
                            storage.delete(old_path)
                        except (OSError, ValueError):
                            pass
            if fatal_login and not downloaded:
                raise fatal_login
            if not downloaded:
                message = "; ".join(warnings) or "No requested formats could be downloaded."
                raise DownloadError(message)

        for _, relative, _ in downloaded:
            try:
                storage.compress(safe_join(self.settings.downloads_dir, relative))
            except OSError:  # still readable as it is; the next start tries again
                logger.warning("Could not zip %s", relative, exc_info=True)

        fresh = {fmt for fmt, _, _ in downloaded}
        old_epub = old_files.get("epub")
        if "html" in fresh and "epub" not in fresh and old_epub:
            if old_epub.get("origin") == "converted":
                # Keep the locally converted EPUB in step with the new HTML.
                from .library.epub import EpubConversionError, convert_work_to_epub

                try:
                    convert_work_to_epub(self.settings, work_id, source=source, force=True)
                except EpubConversionError as exc:
                    warnings.append(f"EPUB: {exc}")

        return {
            "status": "done",
            "files": [fmt for fmt, _, _ in downloaded],
            "warnings": warnings,
        }

    def _convert_one(self, item: dict, payload: dict | None = None) -> dict:
        from .library.epub import EpubConversionError, convert_work_to_epub

        work_id = int(item["work_id"])
        source = str(item.get("source") or "ao3").lower()
        force = bool((payload or {}).get("force"))
        try:
            with self.locked_work(source, work_id):
                convert_work_to_epub(
                    self.settings,
                    work_id,
                    source=source,
                    skip_existing=True,
                    force=force,
                )
            return {"status": "done", "files": ["epub"], "warnings": []}
        except EpubConversionError as exc:
            if exc.skipped:
                return {"status": "skipped", "files": [], "warnings": [str(exc)]}
            raise DownloadError(str(exc)) from exc

    def _compress_one(self, item: dict) -> dict:
        source, work_id = item["source"], int(item["work_id"])
        zipped = []
        with self.locked_work(source, work_id):
            with db.connect(self.db_path) as conn:
                work = store.get_work(conn, source=source, work_id=work_id)
            for file in (work or {}).get("files", []):
                if storage.compress(safe_join(self.settings.downloads_dir, file["relative_path"])):
                    zipped.append(file["format"])
        return {"status": "done" if zipped else "skipped", "files": zipped}

    def _update_one(self, source: str, item: dict, payload: dict, progress=None) -> dict:
        source = str(source or item.get("source") or "ao3").lower()
        client = self.source_client(source)
        work_id = int(item["work_id"])
        force = bool(payload.get("force"))
        fetch = client.fetch_work(work_id, priority="low")
        work_meta = dict(fetch["work"])
        work_meta["source"] = work_meta.get("source") or source
        with db.connect(self.db_path) as conn:
            existing = store.get_work(conn, source=source, work_id=work_id)
        if existing is None:
            raise DownloadError(f"Work {work_id} is not in the library. Download it first.")

        if source in {"ffn", "wattpad"}:
            stored_ts = existing.get("source_updated_at")
            new_ts = work_meta.get("source_updated_at")
            if new_ts is None:
                new_ts = (work_meta.get("source_meta") or {}).get("updated_ts")
        else:
            stored_ts = existing.get("ao3_updated_at") or existing.get("source_updated_at")
            new_ts = work_meta.get("ao3_updated_at") or work_meta.get("source_updated_at")
        content_changed = bool(new_ts is not None and stored_ts != new_ts)
        chapter_changed = existing.get("chapters_current") != work_meta.get("chapters_current")
        # The displayed date is only a fallback: the timestamp above is authoritative.
        date_changed = new_ts is None and existing.get("updated_at") != work_meta.get("updated_at")
        missing_files = False
        for file in existing.get("files", []):
            try:
                path = safe_join(self.settings.downloads_dir, file["relative_path"])
                if not storage.exists(path):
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
        result = self._download_one(source, work_id, formats, prefetched=fetch, progress=progress)
        result["status"] = "done"
        return result
