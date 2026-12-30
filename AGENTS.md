# AGENTS.md

Guidance for AI coding agents working in this repository.

## Project

AO3 Downloader is a local web app that searches/filters AO3 and (opt-in,
`FFN_ENABLED=true`) FanFiction.Net, downloads works (HTML by default plus all
AO3 formats), and manages the downloaded multi-source library.

Stack:

- Python 3.12+ (`uv sync`, `uv run ...`, `uv run pytest`, `uv run ruff ...`)
- FastAPI + Uvicorn backend, SQLite (stdlib `sqlite3`), in-process job runner
- `curl_cffi` (HTTP/2/TLS compatibility) + BeautifulSoup for all AO3 access,
  isolated in `src/ao3downloader/ao3/`, and all FF.net access isolated in
  `src/ao3downloader/sources/ffn/`
- Vanilla JS/CSS SPA in `src/ao3downloader/static/` (no Node build step)

## Non-negotiable constraints

- **Python server + Python source clients.** All interactions with AO3 and
  FanFiction.Net (search, filters, autocomplete, metadata, login, downloads)
  happen in Python. Web and mobile clients must never call those sites directly.
- **`uv` is the package manager and runner.** Dependencies live in
  `pyproject.toml`/`uv.lock`; run commands with `uv sync` and `uv run ...`.
  Do not introduce Node/npm build requirements or external services.
- Keep the app local-first: SQLite + local files, no Redis/Postgres/Docker. It
  binds `0.0.0.0` by default for LAN/Tailscale phone access (configurable via
  `AO3_HOST`), and there is no app-level login, so do not expose it to the
  public internet.
- Be polite to each source and stay within site Terms of Service / robots
  rules (see `ACCEPTABLE_USE.md`): each source has its own `RateLimiter`
  (default 5s per source, minimum editable spacing 1s, per-source priority
  lanes), retries/backoff, and the shared identifiable User-Agent. FF.net is
  opt-in (`FFN_ENABLED=true`, default false), public pages only (no account
  login/cookie support), and uses 5s crawl-delay spacing; fail clearly on
  blocks/challenges. This is a personal, non-commercial offline reader: never
  add features that host/paywall/redistribute content, commercialize scraping,
  collect content for commercial generative AI, bypass logins/access
  controls/CAPTCHAs/proxies, or aggressively crawl sites. Keep the app
  private/local (no public deployment/auth).
- Do not commit secrets, AO3 session cookies, or downloaded works.
- Only commit/push when the user asks; keep commits focused.

## Layout

```text
src/ao3downloader/
  __main__.py        entry point (uv run ao3downloader)
  app.py             FastAPI app, API routes, file serving, static mount
  config.py          Settings (env defaults + runtime overrides)
  db.py              SQLite schema/connection helpers
  jobs.py            DownloadManager queue, pausing/resuming, ordering, items, cancellation, updates
  ao3/
    client.py        curl_cffi AO3 client (search/fetch/login/autocomplete/download)
    parsers.py       BeautifulSoup parsers for AO3 search and work pages
    book.py          AO3 HTML download -> sanitized book model (for reader/EPUB)
    filters.py       AO3 filter model, URL builder/parser, tag IDs, metadata
    errors.py        typed AO3 errors mapped to HTTP statuses
    languages.json   AO3 language codes/names
  library/
    store.py         SQLite repository + AO3-style local library filtering + reading progress
    paths.py         sanitization and Fandom/Author/Title (id) layout
    storage.py       zipped on-disk storage of HTML/EPUB files
    epub.py          AO3-detailed HTML -> EPUB 3 conversion + image fetching
  static/
    index.html, styles.css, app.js, favicon.svg
mobile/              Flutter Android client (Android 13+; talks only to this API,
                     plus GitHub releases for its own updates)
  PLAN.md            full mobile plan/status checklist
  lib/
    app/             router, shell, theme, Riverpod providers
    core/            API client, server URL, preferences
    data/            Drift cache database + models + repositories
    features/        setup, settings, search, queue, library, reader
    src/             ported Niman EPUB/Markdown reader stack (MIT)
  test/              unit + widget tests
tests/
  fixtures/          minimal AO3 HTML fixtures
  test_ao3.py        filters + parsers
  test_client.py     AO3 client against a local mock HTTP server
  test_library.py    store/filter/path tests
  test_app.py        API + job flow with fake AO3 client
```

## Conventions

- Python formatting/linting: `uv run ruff format .`, `uv run ruff check .`
  (E501 is intentionally ignored; target py312).
- Keep AO3 parsing in `ao3/parsers.py` and FF.net parsing in
  `sources/ffn/parsers.py`; cover changes with fixture tests (never live site
  requests in tests).
- API routes are sync `def` (FastAPI runs them in a threadpool). Map AO3 errors
  to HTTP statuses via the handlers in `app.py`.
- Filenames/folders are sanitized; any disk path built from DB/relative paths
  must go through `library.paths.safe_join`.
- Frontend has no bundler: edit `static/app.js`, `styles.css`, `index.html`
  directly. Keep it responsive/fluid for mobile + desktop, dark + light themes.
  `node --check src/ao3downloader/static/app.js` catches syntax errors.
- UI performance conventions: `api()` accepts an `AbortSignal`; `runSearch()`
  tracks an `AbortController` + `requestId` so Stop search/stale responses
  cannot overwrite newer state. Queue details are collapsed by default and
  fetched only when expanded; `refreshJobs()` polls every 4s while jobs are
  pending (15s when idle, paused when the tab is hidden) and only re-renders
  the queue via `queueRenderSignature()` when job/detail state actually
  changed. Mobile filter panels are created lazily on first open; the library
  renders cached results immediately and refreshes silently via
  `state.library.dirty` instead of flashing skeletons on every tab switch.
  Reader progress uses a cached scroll height, `ResizeObserver`, and rAF
  (`transform: scaleX(...)`) instead of per-scroll layout/DOM queries. Long
  card lists use `content-visibility: auto`; mobile cards use a lighter
  `--shadow`. Avoid `backdrop-filter` on scrolling or fixed UI regions (mobile
  topbar/bottom nav/sticky toolbars) as it causes jank on some phones.
- Tests use temporary data dirs and monkeypatched/fake AO3/FF.net clients;
  never make live AO3/FF.net requests in tests.
- Run `uv run pytest` and `uv run ruff check .` before finishing.
- Flutter client (`mobile/`): `flutter analyze`, `flutter test`, and
  `flutter build apk --debug`; Drift generated code is committed (regenerate
  after changing `app_database.dart` with `dart run build_runner build`). The
  Android client must never call AO3 directly; all AO3 access stays in Python.
  In-app updates (`lib/core/app_update.dart`) are the only non-server traffic:
  they read this repo's `mobile-v*` GitHub releases (never `releases/latest`,
  which may be a server release), depend on the APK asset names produced by
  `mobile-release.yml`, and verify GitHub's SHA-256 digest. arm64 phones must
  get the arm64 APK: its version code is higher than the universal one's.
  It targets Android 13+ (API 33) and connects to the server over LAN/Tailscale
  HTTP; cleartext traffic is enabled only for that private local use. Local
  release signing uses gitignored `mobile/android/key.properties` + `.jks`
  (falls back to debug signing when absent). The GitHub repository is
  public: never commit personal data, private hostnames/IPs, or signing keys.
  CI and releases run from the existing `.github/workflows/` (`ci.yml`, plus
  `server-release.yml`/`mobile-release.yml` on `server-v*`/`mobile-v*` tags,
  which publish GitHub Releases); do not add other workflows unless asked.
- Update `README.md` when user-facing behavior/config changes.

## Notes / known trade-offs

- The AO3 HTTP client is intentionally custom (`curl_cffi` + BeautifulSoup)
  rather than using `ao3-api`/`ao3downloader`/FanFicFare; see README "How it
  works". `curl_cffi` provides HTTP/2/TLS compatibility with AO3's web
  frontend; requests carry the configured identifying User-Agent, share a
  global rate limiter, and back off on 429/503. Do not add evasion,
  proxy-rotation, or CAPTCHA-bypass behavior.
- Autocomplete uses its own `curl_cffi` session and fast `0.25s` limiter so tag
  suggestions stay responsive even when download requests are throttled by the
  main limiter. Keep autocomplete failures non-blocking for users.
- `RateLimiter.wait(priority="high"|"low")` keeps global request spacing while
  letting interactive calls (search, fetch_work, login/session) take the next
  slot ahead of queued background download requests. Bulk ID collection and
  background job work-page fetches use `priority="low"` so interactive calls
  still preempt them and file downloads are not starved. `AO3Client.search()`
  caches identical normalized filter queries (including page) in memory for 60
  seconds (max 50 entries; cleared by `clear_session()`); responses include
  `cached: true/false`. Preserve request spacing; do not turn priority into
  extra request rate.
- Pending `queued`/`running` jobs are recovered on startup: `db.init_db()`
  resets interrupted `running` items to `queued`, recomputes job progress, and
  `DownloadManager` re-enqueues all `queued` jobs; `cancel_requested` jobs are
  finalized as cancelled. Do not go back to marking pending jobs failed on
  restart.
- AO3 currently exposes only the formats listed on each work's download menu;
  the app always offers HTML (with full-work-page fallback) and whatever else
  AO3 lists for that work.
- Jobs run in `AO3_JOB_WORKERS` daemon worker threads (default 2), each
  executing one job at a time; within a download/update job a
  `ThreadPoolExecutor` runs up to `AO3_CONCURRENCY` works in parallel. Per-work
  locks in `DownloadManager` prevent two concurrent jobs from writing the same
  work files at once. All HTTP requests share one global rate limiter
  (`AO3_MIN_INTERVAL`). Queued/paused/running jobs and unfinished items survive
  a server restart; paused jobs stay paused, globally paused queues stay paused,
  and other pending work resumes automatically.
- Bulk requests (`kind='bulk'`) are **collector** jobs: they carry
  `{filters, formats, limit, offset}` (`offset` maps to AO3 search pages via
  `offset // 20 + 1`, skipping `offset % 20` on the first page) and scrape the
  requested range once. As soon as a chunk of `AO3_BULK_MAX` IDs accumulates,
  the collector enqueues a `kind='download'` job **by exact IDs** (tagged with
  `payload.source='bulk'`, `collector_job_id`, `chunk_index`,
  `results_start`/`results_end`) and keeps collecting, so collection and
  downloads overlap when `AO3_JOB_WORKERS >= 2`. `AO3_BULK_COLLECT_MAX` caps
  results per bulk request. Do not re-run search per download chunk.
- `GET /api/jobs` returns summaries without `items`; `GET /api/jobs/{id}`
  returns the per-work list, and the queue UI loads it lazily to keep large
  batch queues light. Collector jobs have no per-work items; their `total` /
  `completed` track ID collection progress.
- Runtime-editable settings (`min_interval`, `timeout`, `retries`,
  `concurrency`, `job_workers`, `bulk_limit`, `bulk_max`, `bulk_collect_max`,
  `user_agent`) are validated in `config.merge_runtime_settings`, persisted in
  the `settings` table under `runtime_settings`, loaded at startup before
  creating the client/manager, and updated live via `PUT /api/settings`
  (limiter interval, client User-Agent, and `DownloadManager.set_job_workers`
  resize worker threads). `POST /api/settings/reset` restores env defaults and
  deletes the override. `min_interval` is validated to at least 1 second (5s
  recommended). `host`, `port`, `data_dir`, and `ao3_base_url` remain
  environment-only and require restart. If you change user-facing behavior or
  dependencies, keep `ACCEPTABLE_USE.md` and `README.md` accurate.
- Auth session cookies are persisted in the `settings` SQLite table; passwords
  are never stored.
- Reader/EPUB details: AO3 HTML downloads are parsed by `ao3/book.py` following
  Niman's AO3 profile (preface metadata, `div#chapters` headings/notes/endnotes,
  afterword appended to last chapter, dropped message/toc lines, sanitized
  XHTML). `reader` and `epub` share this model. Chapter notes stay above chapter
  text and endnotes stay with their chapter; internal `#endnotesN` links are
  preserved (reader switches chapters when needed; EPUB rewrites links to
  `chapter-NN.xhtml#id`). `reading_progress` stores one row per work
  (`chapter_index`, `scroll_percent`, `chapter_title`, `updated_at`), exposed in
  library work payloads as `progress`; the reader saves on scroll (debounced),
  chapter changes, tab hide, and navigation away.
- `files.origin` is `'ao3'` for downloaded files and `'converted'` for EPUBs
  created by `library/epub.py`; `db.init_db()` migrates old databases with
  `ALTER TABLE files ADD COLUMN origin`. Conversion never overwrites an
  official AO3 EPUB; per-book conversion may rebuild a converted EPUB.
  Single-book conversion is synchronous (`POST /api/library/works/{id}/convert-epub`);
  selected/whole-library conversion uses a background `kind='convert'` job
  (`POST /api/library/convert-epub` with `work_ids` or `all: true`, where `all`
  targets works with HTML and no EPUB). Remote images are best-effort and
  bounded (60 images/work, 15 MiB each, 10s timeout) and become links when they
  cannot be fetched; data-URI images are embedded. AO3 nests the work's end notes
  as `div.meta > div#endnotes` (chapter ones are `div.meta#endnotesN`). EPUB entries: stored `mimetype` first, well-formed XHTML (custom
  serializer), OPF/nav metadata, images stored uncompressed, stable UUID
  identifier derived from the AO3 work URL.
- HTML/EPUB files are zipped on disk (`library/storage.py`): the DB keeps the
  plain `relative_path` (`Title.html`) and logical `size`, the disk has
  `Title.html.zip`. Always go through `storage.read/write/exists/delete` for
  library files, never `Path.read_*`/`is_file`. Source clients still write plain
  files, which `DownloadManager` zips afterwards; if both exist the plain one is
  newer and wins. EPUBs are stored with uncompressed entries inside the zip and
  re-deflated when read, so clients always receive a normal EPUB (those that
  would not shrink by 1% are kept as they are, to open fast). At startup
  `DownloadManager.submit_compress` queues a local `kind='compress'` job when it
  finds plain files.
- Library UI now has selection checkboxes/select-all and per-card/selection/
  whole-library EPUB conversion; library work payloads include `progress` and
  files include `origin`. Reader hash route is `#/read/<work_id>`; it needs an
  HTML file record. Reader text is sanitized server-side; do not inject
  unsanitized HTML into the DOM.


## Multi-source notes (FF.net + source-aware tables)

- DB `PRAGMA user_version` is 2; composite keys `(source, id)` on works,
  `(source, work_id, ...)` on tags/files/progress, source columns on
  jobs/job_items/presets. `db.init_db()` migrates old AO3-only databases in a
  transaction (backup `library.db.bak-multisource`) preserving IDs/paths/data.
- Sources: `ao3` (always enabled, existing layout) and `ffn` (opt-in
  `FFN_ENABLED=true`; independent session/limiter/worker pool; public pages
  only; no challenge/login bypass). FF.net has no official combined download:
  the client fetches one page per chapter and stores a self-contained assembled
  HTML file; `sources/ffn/book.py` feeds the shared reader/EPUB model. FF.net
  files use root folder `FanFiction.net/`, `origin = ffn`; formats are HTML +
  local EPUB conversion. FF.net search requires keywords or a category URL
  path/ID; autocomplete/auth are disabled.
- Per-source runtime settings: AO3 legacy fields (`min_interval`,
  `job_workers`, `concurrency`, `timeout`, `retries`, bulk limits) plus
  `ffn_*` counterparts (also accepted as `source:ffn:<field>` aliases); User-Agent
  is shared. Environment-only: `FFN_ENABLED`, `FFN_BASE_URL`.
- API: `/api/meta` includes `sources` capability metadata; generic source-aware
  routes (`/api/sources/{source}/work/{id}`, source-aware downloads/update
  `source`/`items`, `/api/library/works/{source}/{work_id}...`, source-scoped
  presets/auth, `/api/auth/{source}/...`) while AO3 legacy aliases/routes keep
  the old response shapes. Job payloads keep legacy `payload.source = "bulk"`
  marker for bulk children; actual site source is the `source` column.
- Web/mobile source support: source switch, FF.net filter subset, source badges,
  settings per source, library source filter/facets, source-scoped cache keys
  (Drift schema v4; older AO3 cache rows migrate to `ao3`), reader route/source
  propagation. Keep AO3 legacy routes/cache keys working for older mobile
  clients.
- Reading state and retries: library payloads carry `reading_status`
  (`unread`/`reading`/`finished`, computed in `store.reading_status`), also a
  library filter next to the `last_read` sort; `DELETE .../progress` marks a work
  unread. `POST /api/jobs/{id}/retry` re-queues only failed/cancelled items,
  `POST /api/library/update` accepts `all_incomplete` + `only_source`, and
  `/api/search` works list `library_formats`. The web library selection is the
  `lib.selected` Map and survives page changes; "Select all" fills it with the
  light works (`source`, `id`, `title`, file formats) of `POST /api/library/select`.
  `GET /api/library/duplicates` (`store.duplicate_groups`) only suggests copies;
  deleting always goes through the user's review.
