# Multi-Source Plan: FanFiction.Net + AO3 Refactor

Status: **Implemented** — multi-source backend + web UI + Android parity are in
place. FanFiction.Net remains opt-in (`FFN_ENABLED=true`, disabled by default)
until you confirm compliance/accessibility for your use. Optional release tags
remain a maintainer step.

Goal: add **FanFiction.Net (FF.net)** as a second download/search source alongside
Archive of Our Own (AO3), with **independent per-site rate limiters and worker
pools** so AO3 and FF.net jobs can genuinely run at the same time.

The existing AO3 app must keep working throughout the refactor. AO3-specific
behaviour, data, URLs, cookies, files, and old mobile clients should remain
backward compatible wherever practical.

---

## 1. Constraints and non-goals

- Keep the Python server + Python client architecture. The web and Android
  clients never contact AO3 or FF.net directly.
- One rate limiter **per source/site**, with the existing conservative
  behaviour (default 5s / source, configurable with a sensible minimum, retries
  and backoff). Different sites must not share one global limiter.
- **No anti-bot bypassing**: no CAPTCHA solving, proxy rotation, stealth browser
  automation, or behaviour that evades blocks/challenges. If FF.net serves a
  Cloudflare/robot challenge, fail with a clear error and stop.
- Check FF.net Terms of Service, robots.txt, and acceptable-use rules before
  enabling FF.net support. Update `ACCEPTABLE_USE.md` and make FF.net support
  opt-in/configurable if necessary.
- Personal, local-first, non-commercial offline reading only. No public
  deployment or app-level auth.
- Do **not** break existing local data. Migrate existing AO3 database rows and
  keep current download folders in place.

### FF.net unknowns to verify first (compliance + technical spike)

Before writing the FF.net adapter, verify manually and with a small throttled
probe:

1. Can the user's normal network/IP fetch FF.net search, story, and chapter
   pages with the app's `curl_cffi` browser profile? Is Cloudflare challenging
   or blocking?
2. Are the needed pages accessible without login for public works? What changes
   for mature/adult works or login-only content?
3. Which filters/sorts are actually available in FF.net search HTML, and what is
   the page size?
4. Does FF.net expose any official combined download link (HTML/EPUB/etc.)? If
   not, confirm chapter-by-chapter fetching and whether images need separate
   handling.
5. What exact URL shapes are needed for story, chapter, search, and fandom
   pages (e.g. `fanfiction.net/s/<id>/...`)?

This spike is a **go/no-go gate**. Do not build a bypass if FF.net blocks the
client; document the limitation instead.

### Phase 0 findings (recorded for this implementation)

- A manual, single-request probe with `curl_cffi` (browser HTTP/2 profile plus
  identifying User-Agent) reached public FF.net search, category, story, and
  chapter pages without a Cloudflare challenge on the tested network. Public
  works were readable without login; mature/login-gated works remain unsupported
  and are never bypassed.
- Confirmed URL shapes: story/chapter `/s/<story-id>/<chapter>/<slug>`,
  search `/search/?ready=1&keywords=...&categoryid=...&type=story&...`
  (50 results/page via `ppage`), category browse
  `/<section>/<slug>/?&srt=...&p=N` (25 results/page via `p`).
- Search filter parameters observed/confirmed: `keywords`, `categoryid`,
  `match` (any/title/summary), `genreid1`/`genreid2`, `languageid`, `censorid`
  (K/K+/T/M), `statusid` (1 in-progress, 2 complete), `words` buckets,
  `sort`, `characterid1..4`, `formatid`, `ppage`.
- No official combined download endpoint was found; each public chapter page
  must be fetched separately (`N` requests for `N` chapters). Chapter pages
  include stories text in `#storytext`; images/links are resolved to absolute
  URLs and sanitized.
- Metadata is available in search/category listings and the story `#profile_top`
  block (title, author, fandom breadcrumb, summary, rating, language, genres,
  chapter/word counts, stats, published/updated unix timestamps). Search pages
  omit total chapter counts for in-progress works (stored as unknown/None).
- FF.net ToS/robots review and the compliance decision (opt-in, 5-second default
  spacing, public pages only, stop on blocks/challenges, no account login) are
  documented in `ACCEPTABLE_USE.md`.

---

## 2. Target architecture

```text
src/ao3downloader/
  sources/
    base.py          SourceClient protocol / capabilities / normalized models
    registry.py      source registry + configured instances
    ao3_adapter.py   thin adapter around existing ao3/client.py + parsers
    ffn/
      client.py      FF.net HTTP session, limiter, search/fetch/chapter fetch
      parsers.py     FF.net HTML parsers (search, story/chapters, metadata)
      book.py        FF.net HTML -> shared book model for reader/EPUB
  ao3/               existing AO3 client/parsers/book (kept, isolated)
  library/
    store.py         source-aware library repository
    paths.py         source-aware folder layout
    epub.py          shared EPUB writer + source book dispatch
  jobs.py            source-aware DownloadManager + per-source worker pools
  app.py             source-aware API with AO3 backward-compatible aliases
```

### Source adapter interface

Define a small protocol that both AO3 and FF.net implement. The rest of the
server should depend on normalized results, not source-specific HTML.

```python
class SourceClient(Protocol):
    source: str  # "ao3" | "ffn"
    capabilities: SourceCapabilities  # search, bulk, autocomplete, auth, formats...
    limiter: RateLimiter  # independent per source
    autocomplete_limiter: RateLimiter

    def search(self, filters: dict, *, priority: str = "high") -> dict: ...
    def fetch_work(self, work_id: int, *, priority: str = "high") -> dict: ...
    def download_work_file(
        self, fetch: dict, fmt: str, destination: Path, *, priority: str = "low"
    ) -> int: ...
    def parse_url(self, url: str) -> dict: ...
    def autocomplete(self, kind: str, term: str) -> list[str]: ...
```

Normalized work shape (extends what AO3 already returns):

```python
{
    "source": "ao3" | "ffn",
    "id": 1001,  # source-native numeric ID
    "title": "...",
    "authors": [...],
    "fandoms": [...],
    "rating": "Explicit" | "M" | ...,
    "language": "...",
    "language_code": "...",
    "word_count": 12345,
    "chapters_current": 3,
    "chapters_total": 3,
    "complete": True,
    "summary": "...",
    "published_at": "...",
    "updated_at": "...",
    "source_updated_at": 1700000000,  # AO3 updated_at token / FFN equivalent
    "source_meta": {...},  # source-specific stats/tags/warnings
    "url": "...",
    "available_formats": ["html", ...],
}
```

AO3 keeps its existing fields (`archive_warnings`, `categories`, `characters`,
`relationships`, `additional_tags`, `kudos`, `hits`, `bookmarks`, `comments`,
`ao3_updated_at`, etc.) for compatibility. FF.net fills the common fields and
puts source-specific metadata (genres, favorites/follows/reviews, pairing
format, etc.) in `source_meta`; do not pretend AO3 fields have identical
meaning.

---

## 3. Database refactor (`db.py`, `library/store.py`)

### 3.1 Composite identity

FF.net story IDs and AO3 work IDs are both numeric and can collide. Every
source-scoped table must carry `source`.

Recommended logical keys:

- `works`: primary key `(source, id)` where `id` remains the source-native ID.
- `work_tags`: `(source, work_id, kind, name)`.
- `files`: `(source, work_id, format)` unique, plus existing `id`; store the
  source on every file row.
- `reading_progress`: `(source, work_id)`.
- `job_items`: add `source TEXT NOT NULL DEFAULT 'ao3'`; item identity includes
  `(source, work_id)` while keeping existing autoincrement `id`.
- `jobs`: `source` may be derived from `payload.source`; add a column if useful
  for filtering/claiming (otherwise index the payload key or add
  `source TEXT NOT NULL DEFAULT 'ao3'` to make worker claims simple).
- `presets`: add optional `source TEXT NOT NULL DEFAULT 'ao3'` so FF.net filters
  do not collide with AO3 presets.

Add `source_meta TEXT NOT NULL DEFAULT '{}'` to `works` (JSON) for source-specific
metadata that is not in the common columns.

### 3.2 Migration

Current databases have `works(id INTEGER PRIMARY KEY)` and related tables.
SQLite cannot change a primary key with `ALTER TABLE`; rebuild tables in one
transaction:

1. Introduce explicit `PRAGMA user_version` (or a schema metadata table) so
   migrations are versioned instead of relying only on `ALTER TABLE` probes.
2. Before migration, optionally make a one-time backup copy next to the DB
   (e.g. `library.db.bak-multisource`) for safety.
3. Create new tables with composite keys, copy existing rows with
   `source = 'ao3'` and `source_meta = '{}'`, preserve all existing IDs,
   relative paths, files, tags, progress, settings, presets, jobs, and job
   items.
4. Rebuild FKs with `PRAGMA foreign_keys = OFF` during the transaction and run
   `PRAGMA foreign_key_check` after.
5. Keep WAL mode (already enabled).
6. Update `job_items`/existing job payloads so in-flight jobs from an old DB
   default to `source = 'ao3'`.
7. Add tests that build an old-schema DB fixture, run `init_db`, and verify
   works/files/tags/progress/jobs still read identically.

### 3.3 Repository API

```python
get_work(conn, source, work_id)
upsert_work(conn, work)
record_file(conn, source, work_id, fmt, relative_path, size, downloaded_at)
list_works(conn, filters, page=..., per_page=...)
facets(conn, filters)  # includes source-aware facets/counts
```

- Keep thin compatibility wrappers or an explicit `source="ao3"` default for
  legacy call sites while migrating.
- `work_tags`/filtering: common filter fields (`source`, `fandoms`, authors,
  language, word count, complete, dates, title/text) work across sources;
  AO3-only fields (warnings/categories/relationships/freeform) only match AO3
  rows. FF.net genre/character filters map to source-scoped tag kinds or
  `source_meta` facets.
- `safe_join` remains mandatory for every path read/write.

### 3.4 Storage layout

- AO3 keeps its existing layout exactly:
  `<Fandom>/<Author>/<Title (id)>/<Title>.<fmt>`.
- FF.net uses a distinct root to avoid collisions, e.g.:
  `<FFN root>/<Fandom>/<Author>/<Title (id)>/...`, with a safe source folder
  name such as `FanFiction.net` (configurable/decided before release).
- `files.relative_path` already stores the full relative path, so library/file
  APIs work unchanged once source is carried through the record.
- EPUB `origin` continues to be `ao3`/`converted`; consider
  `origin = 'ffn'` or generic `source`/conversion metadata if needed.

---

## 4. API refactor (`app.py`)

### 4.1 Metadata and capabilities

`GET /api/meta`:

- Keep existing AO3 fields for old clients (`version`, `formats`, `ratings`,
  `warnings`, `categories`, `languages`, `bulk_*`, `min_interval`, ...).
- Add `sources`: per-source metadata/capabilities:

```json
{
  "sources": [
    {
      "id": "ao3",
      "name": "Archive of Our Own",
      "enabled": true,
      "formats": ["html", "epub", "pdf", "mobi", "azw3"],
      "capabilities": {"search": true, "bulk": true, "autocomplete": true, "auth": true},
      "min_interval": 5.0,
      "job_workers": 2,
      "concurrency": 2
    },
    {
      "id": "ffn",
      "name": "FanFiction.Net",
      "enabled": false,
      "formats": ["html", "epub"],
      "capabilities": {"search": true, "bulk": true, "autocomplete": false, "auth": false},
      "min_interval": 5.0,
      "job_workers": 2,
      "concurrency": 2
    }
  ]
}
```

### 4.2 Source-aware routes (backward compatible)

Add source to request bodies/query parameters, with AO3 as default for existing
endpoints:

- `POST /api/search` — body `{source?: "ao3", filters: {...}}`; response includes
  `source` and normalized works.
- `POST /api/search/parse-url` — detect host; return `{source, work_id}` or
  normalized filters.
- `GET /api/autocomplete?source=ao3&kind=...&term=...`.
- `GET /api/sources/{source}/work/{work_id}` — new generic route; keep
  `/api/ao3/work/{work_id}` as AO3 alias.
- Downloads:
  - `POST /api/downloads` — add `source` (default `ao3`) or support
    `items: [{source, id, title}]` for mixed-source batch/selection. Prefer an
    explicit `items` shape for new clients and keep `work_ids` + `source` for
    existing clients.
  - `POST /api/downloads/bulk` — add `source` (default `ao3`) and
    `skip_existing`; FF.net ignores/changes unsupported filter fields.
- Library routes: new source-aware form
  `/api/library/works/{source}/{work_id}` and nested files/reader/image/progress/
  convert/delete routes. Keep existing `/api/library/works/{work_id}...` routes
  mapped to `source='ao3'` so the deployed mobile app keeps working.
- Library search: accept optional `source` filter; work payloads include
  `source` and `source_meta`; files include `source` implicitly via work.
- Auth: `/api/auth/{source}/status|login|cookie|verify|logout`; keep old
  `/api/auth/...` as AO3 alias. Session cookies/settings are namespaced per
  source (`auth:ao3`, `auth:ffn`).
- Jobs: job/item payloads include `source`; queue endpoints remain global for
  pause/resume/order, with source shown in responses. Bulk collector jobs are
  source-scoped. Conversion jobs are local and source-aware per item.

---

## 5. Rate limiting, workers, and true cross-site concurrency

This is a core requirement: AO3 and FF.net must be independent queues/limiters
so work on one site does not throttle or block the other.

### 5.1 Per-source clients and limiters

- Each `SourceClient` owns its own HTTP session, cookies, caches, and
  `RateLimiter` instances (interactive high-priority lane + background low
  lane, separate autocomplete limiter where applicable).
- `AO3_MIN_INTERVAL` / existing `min_interval` remain AO3 settings for
  compatibility.
- Add per-source settings, e.g. env `FFN_MIN_INTERVAL` (default 5s),
  `FFN_JOB_WORKERS`, `FFN_CONCURRENCY`, `FFN_ENABLED`; runtime settings keyed
  generically (`source:<source>:min_interval`, etc.) or with legacy AO3 aliases.
- Do not share a single `RateLimiter` across hosts. The current global limiter
  would otherwise serialize AO3 and FF.net requests and destroy cross-site
  concurrency.

### 5.2 Worker pools

The current `DownloadManager` has one generic worker thread pool. A worker
blocked in `limiter.wait()` occupies a worker slot; if all slots are running
long AO3 jobs, FF.net jobs would wait even though FF.net's limiter is ready.

Refactor to **per-source worker pools** (recommended over a single pool with
non-blocking scheduling):

- One worker pool per source: AO3 gets `job_workers` (existing setting);
  FF.net gets `ffn_job_workers` (default 2).
- Each pool claims only queued jobs matching its source; job `total`,
  `completed`, `failed`, pause/resume/cancel, and startup recovery stay in the
  shared `jobs`/`job_items` tables.
- Global pause-all/resume-all still applies to all pools. Individual job
  pause/resume/cancel/move use existing job IDs; ordering can remain global
  `sort_order` while each pool claims only its source (document that moving a
  job only affects order within that source).
- Local `convert` jobs do not need an AO3 rate-limit slot; either run them in a
  small shared local pool or in a dedicated utility pool so large EPUB
  conversions do not block downloading.
- Within a download/update job, the existing `ThreadPoolExecutor` concurrency
  stays per source; every HTTP call still waits on that source's limiter.
- Interactive search/fetch/login in `app.py` uses the source's high-priority
  lane; background bulk collectors/work-page fetches use low priority.

### 5.3 SQLite concurrency

- WAL is already enabled; keep per-operation short connections and the 30s
  busy timeout.
- Test simultaneous AO3 + FF.net job writes and job/queue operations; add
  `PRAGMA busy_timeout` explicitly in `connect()` if needed for safety.
- Per-work locks become keyed by `(source, work_id)`.

---

## 6. FF.net client, parser, and download flow

Create `sources/ffn/` with its own session/limiter. Keep all site-specific
HTML assumptions isolated there.

### 6.1 Client (`sources/ffn/client.py`)

- HTTP session via `curl_cffi` with the configured identifying User-Agent;
  independent cookie jar and `RateLimiter`.
- Methods mirroring AO3 adapter:
  - `search(filters, priority)` — FF.net search URL + parser.
  - `fetch_work(work_id, priority)` — story metadata, chapter list, URL info.
  - `download_work_file(fetch, fmt, destination, priority)` — fetch needed
    chapter pages and assemble the stored file, or use an official download
    endpoint if the spike confirms one exists.
  - `parse_url(url)` — parse `/s/<id>/...` story/chapter URLs; ignore chapter
    suffix for work identity while preserving starting chapter if desired.
- Detect login/age/Cloudflare/challenge/HTML error pages and raise typed errors;
  never attempt bypass.
- Retries only on transient 429/5xx/network errors with backoff, same as AO3.

### 6.2 Metadata and tags (`sources/ffn/parsers.py`)

- Parse story title, author, fandom, summary, rating, language, status,
  word count, chapter count, published/updated dates, genres, characters,
  pairings, stats (favorites/follows/reviews, etc.).
- Normalize into the common work model:
  - `fandoms`, `authors`, `title`, `summary`, `rating`, `language`,
    `word_count`, `chapters_current/total`, `complete`, `published_at`,
    `updated_at`, `url`.
  - Map FF.net genres/characters/pairings into source-scoped tags/kinds;
    keep raw/source-specific values in `source_meta`.
- Support a documented subset of FF.net search filters for Phase 1 (e.g.
  fandom, genre, rating, language, status, word count, sort, maybe
  character/pairing if stable). Do not try to fake AO3-only filters.
- Autocomplete: FF.net has no AO3 tag autocomplete; either skip in Phase 1 or
  provide source-specific fandom lookup if a stable endpoint exists.

### 6.3 Fetching multi-chapter stories

- If FF.net has no combined official download:
  - One request for story page + one per chapter page (N+1 requests). This is
    inherently much slower than AO3's single HTML download; document it and
    show progress per chapter in job items if feasible.
  - Assemble a combined HTML file in the library (with metadata + chapters) or
    store a normalized document; reader/EPUB should not re-fetch chapters.
- Formats:
  - Phase 1: `html` (assembled from FF.net pages) and `epub` via local
    conversion (or official link if found).
  - Do not advertise PDF/MOBI/AZW3 unless FF.net provides them or conversion is
    implemented; keep format capability per source.
- Images: FF.net embedded images may be remote; keep conversion image fetching
  bounded and ideally routed through the source's polite rate limit / cache
  rather than unbounded parallel fetches.

### 6.4 Reader and EPUB

- Refactor `library/epub.py` and reader loading to dispatch on `source`:
  - AO3: existing `parse_ao3_html`/book model unchanged.
  - FF.net: new `sources/ffn/book.py` produces the same book/chapter model
    (title, authors, summary, chapters, notes/anchors if available).
- EPUB metadata/identifier should include source + ID (avoid AO3/FF.net ID
  collisions and stable UUID collisions).
- `POST /api/library/works/{source}/{work_id}/convert-epub` and library-wide
  conversion become source-aware.

---

## 7. Web UI changes

- **Search**: source switcher (`AO3` / `FanFiction.Net`) with source-specific
  filter panels; persist last source; source-aware URL paste; FF.net shows only
  supported filters/autocomplete; result cards include source badge.
- **Queue**: show source badge per job/file; keep global pause/resume; allow
  ordering; show FF.net chapter progress/messages if useful.
- **Library**: source filter/facet; cards show source badge; filters hide/match
  AO3-only fields appropriately; details show source-specific metadata/stats;
  open/read/convert/update/delete/add formats work with source-aware endpoints.
- **Settings**:
  - Per-source sections: request spacing (with safe presets), job workers,
    concurrency, bulk limits; AO3 settings labels remain recognizable.
  - Per-source auth/session UI: AO3 login/cookie as today; FF.net login/cookie
    only if supported after compliance/spike.
  - Show enabled sources; allow disabling FF.net if probe fails.
- Presets: save/load source-scoped; existing AO3 presets remain `source='ao3'`.
- Mobile API backward compatibility: web can switch to new source-aware
  endpoints, but server keeps AO3 legacy routes until mobile minimum version is
  updated.

---

## 8. Android client changes (`mobile/`)

- Models/API:
  - Add `source` to `Ao3Work`/library work/file/job payloads with AO3 default.
  - Add source-aware API URL builders; keep AO3 legacy route fallback if server
    version is older.
  - Add source to Drift cache keys: cached library works, offline files,
    pending progress, reader caches, offline file records; bump DB schema with
    a migration creating composite keys/columns and preserving existing AO3
    cache data.
  - Offline file cache keys become `(serverUrl, source, workId, format)` so
    same numeric IDs from two sources do not collide; local folder path includes
    source namespace.
  - History/notifications/queue snapshots include source.
- UI:
  - Search source selector; FF.net filter sheet subset; source-aware downloads.
  - Library cards/details source badge/filter; Reader/EPUB works for both.
  - Queue source badges and per-source progress; Settings per-source speed/auth.
- Export folder (SAF): filenames include source only if needed to avoid
  collisions, or keep `<Title> (<id>)` for AO3 and add source prefix for FF.net.
- Test with a fake server exposing both sources; widget/unit tests for source
  routing, cache key isolation, offline files, queue parsing.

---

## 9. Implementation phases (with acceptance criteria)

### Phase 0 — Compliance + accessibility spike (gate)

- [x] Review FF.net ToS/robots/acceptable-use and document in `ACCEPTABLE_USE.md`.
- [x] Manual throttled probe from user's network: search/story/chapter pages
      via `curl_cffi`; record response/Cloudflare/login/mature behaviour.
- [x] Confirm URL patterns, search filters/page size, official download links
      (if any), chapter fetch cost, image URLs.
- [x] Decide supported FF.net scope (public works, filters, formats, auth) and
      go/no-go for scraping.
- **Exit:** written findings and scope; stop if FF.net blocks normal polite
  access or ToS does not allow it.

### Phase 1 — Multi-source backend refactor (AO3 behaviour unchanged)

- [x] Versioned DB migration: `source` + composite keys + `source_meta`,
      rebuild tables, preserve AO3 rows/files/jobs/progress/settings.
- [x] Source-aware `library/store.py`, paths, locks, job payloads/items.
- [x] Source registry/adapter interface; existing AO3 client wrapped as
      `SourceClient` with unchanged AO3 search/fetch/download behaviour.
- [x] API source fields and new source-aware routes; keep AO3 legacy aliases.
- [x] `GET /api/meta` `sources` capability metadata.
- **Exit:** all existing Python/Flutter/API tests pass; migration test passes;
      existing AO3 web and mobile flows unchanged; FF.net still disabled.

### Phase 2 — Per-source rate limiters + concurrent worker pools

- [x] Separate per-source `RateLimiter` instances/settings; per-source priority
      lanes; no cross-site global bottleneck.
- [x] Per-source worker pools (AO3 workers + FF.net workers), source-aware job
      claiming/recovery/pause/resume/cancel/order; local conversion pool.
- [x] Per-source runtime settings/env validation/reset; settings persisted.
- [x] Concurrency tests: blocked/slow AO3 limiter does not block FF.net jobs;
      simultaneous writes are safe; interactive priority per source.
- **Exit:** unit/integration test proves AO3 and FF.net jobs run concurrently;
      existing AO3 single-source performance unchanged.

### Phase 3 — FF.net client + parsers + single-story downloads

- [x] `sources/ffn/client.py`, `parsers.py`, `book.py`; fixture HTML tests
      (hand-written fixtures, no copyrighted story content).
- [x] Search parsing and source-specific filter subset; URL parsing.
- [x] Story metadata + chapter fetching + assembled HTML file; polite limiter,
      retries/backoff, clear typed errors for blocks/login/missing work.
- [x] Reader/EPUB dispatch for FF.net; conversion test.
- [x] Mock HTTP server tests; manual smoke test against FF.net only when
      explicitly opted in (never in tests).
- **Exit:** can search (supported filters), paste a story URL/ID, queue and
      download public FF.net stories, read/convert EPUB, with source limiter.

### Phase 4 — FF.net bulk + library integration

- [x] FF.net bulk ID collector if search accessibility permits; otherwise
      document limited bulk support and focus on URL/ID lists.
- [x] `skip_existing` works per source.
- [x] Library source filters/facets, update/delete/convert, source-aware stats
      and filter UI.
- [x] Web UI source switcher, filters, queue badges, settings per source,
      auth/session only if approved in Phase 0.
- **Exit:** web UI supports both sources end-to-end without regressions.

### Phase 5 — Android client parity

- [x] Models/API/Drift migration with source-scoped cache/offline keys.
- [x] Search/library/queue/reader/settings UI source support.
- [x] Offline file export filename/cache isolation; notifications/snapshots.
- [x] Widget/unit tests + debug/release APK build checks.
- **Exit:** Android app works with both sources and preserves existing AO3
      offline cache/read progress.

### Phase 6 — Hardening + docs + release

- [x] README, `ACCEPTABLE_USE.md`, `mobile/README.md`, `mobile/PLAN.md`, and
      release notes updated.
- [x] Migration regression tests and backup instructions.
- [x] Full Python/Flutter test suites, lint, Node syntax check, APK build.
- [ ] (Optional maintainer step) Release tags (`server-v...`, `mobile-v...`) after review.

---

## 10. Testing strategy

- **Backend unit/API**:
  - old DB fixture → multi-source migration preserving AO3 data;
  - source-aware store/filter/facets with colliding AO3/FFN numeric IDs;
  - per-source limiter isolation (fake clock / mock client) and priority lanes;
  - concurrent AO3/FF.net jobs test (AO3 slow/blocked, FF.net completes);
  - job pause/resume/cancel/recovery across both sources;
  - API legacy AO3 route compatibility and new source routes;
  - FF.net parser/client tests against local mock HTTP server/fixtures.
- **Web**: `node --check`, manual multi-source UI checks (no JS framework).
- **Mobile**: existing + new unit/widget tests; Drift migration tests for
  source-scoped keys; `flutter analyze`, `flutter test`, debug APK build.
- **Never** make live AO3/FF.net requests in automated tests.

---

## 11. Open decisions / questions

1. **Enable FF.net by default** or require explicit opt-in (`FFN_ENABLED=true`)?
   Recommendation: opt-in until Phase 0 accessibility/ToS is confirmed.
2. **FF.net filter scope** for first release: minimal fandom/rating/status/word
   count/sort, or more?
3. **Mature/adult works**: public only initially, or add FF.net login/cookie
   support later? Never bypass age/login gates.
4. **FF.net formats**: assembled HTML + local EPUB only, or investigate any
   official download endpoint?
5. **Storage folder name** for FF.net (`FanFiction.net` vs `FFN`), and whether
   the app/branding stays `AO3Downloader` or becomes multi-source named.
6. **Job queue UX** with two pools: keep a single global queue list with source
   badges (recommended) or split Queue tabs per source?
7. **Conversion jobs**: separate local pool vs source pool; large whole-library
   EPUB conversion should not block downloads.

---

## 12. Rough effort estimate

Assuming Phase 0 confirms FF.net pages are reachable with plain polite HTTP and
no auth/Cloudflare work is needed:

- Phase 0 spike/compliance: 0.5–1 day
- Phases 1–2 (multi-source DB/API + per-source limiters/workers): 3–5 days
- Phase 3 (FF.net client/parser/download/EPUB): 2–4 days
- Phase 4 (bulk/library/web UI): 2–4 days
- Phase 5 (Android parity): 3–5 days
- Phase 6 (hardening/docs/release): 1–2 days

**Minimum usable FF.net vertical slice: ~1–2 weeks.**
**Solid web + Android integration: ~3–4 weeks**, with schedule risk driven
primarily by FF.net accessibility/anti-bot behaviour and filter/HTML complexity.
