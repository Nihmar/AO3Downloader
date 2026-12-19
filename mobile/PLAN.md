# AO3 Downloader — Flutter Android Client Plan

Status legend: **Done**, **In progress**, **Planned**.

## Goal

Build a native Flutter Android client for the existing local AO3 Downloader
Python server.

- **All AO3 access stays in Python.** The app never calls AO3 directly; it only
  talks HTTP/JSON to the AO3Downloader FastAPI server.
- **Full parity** with the web app for Search, Queue, Library, Reader,
  Settings, and AO3 account management.
- **Native Flutter widgets** for reading, not a WebView.
- **Local-first offline support** with a SQLite/Drift cache and bounded local
  file/image cache.
- **Android 13+** (`minSdk = 33`), private LAN or Tailscale HTTP only.
- **No GitHub Actions/CI** — the repository is private; checks are run locally.

## Locked decisions

1. Flutter project lives in [`mobile/`](README.md) inside this repository.
2. Full web-app parity is the goal.
3. Reader is native Flutter widgets. Niman's EPUB reader stack (same author,
   MIT) is ported/adapted directly into `mobile/lib/src/reader/niman/` with
   attribution.
4. Reader images are rendered natively and cached locally; the Python server
   supplies a bounded image proxy/cache endpoint for remote HTML images so the
   client still never accesses AO3 or external image hosts directly.
5. In-app reader formats: **HTML, EPUB, PDF**.
   **MOBI/AZW3** remain downloadable but have no in-app reader.
6. Offline cache covers visited searches/libraries/work details, explicit
   "Download for offline" files, reader data/images, and pending reading
   progress sync.
7. Networking: LAN/Tailscale `http://` only; Android cleartext enabled for that
   private use; server URL configurable at first run and later in Settings.
8. Background queue notifications: local notifications while the app is alive +
   `WorkManager` periodic check (Android 15-minute minimum) when backgrounded.
9. No CI workflows.

## App architecture

```text
mobile/
  lib/
    app/                  # MaterialApp, router, shell, theme, providers
    core/                 # API client, errors, server URL, preferences
    data/
      cache/              # Drift database + cache store
      models/             # typed API models
      repositories/       # search, jobs, library, reader, settings, auth
    features/
      setup/              # first-run server setup
      settings/           # server, theme, cache, runtime settings, AO3 auth
      search/             # filters, autocomplete, presets, results, downloads
      queue/              # job polling, controls, details
      library/            # library filters, details, actions, offline cache
      reader/             # reader shell, progress, contents, look settings
    reader/
      niman/              # ported Niman EPUB/Markdown reading modules (MIT)
      formats/            # html, epub, pdf adapters
  test/
  integration_test/
```

### Stack

- Flutter stable / Dart 3.13+
- Material 3
- `flutter_riverpod` for state and dependency injection
- `go_router` with a four-tab `StatefulShellRoute`
- `dio` for HTTP, cancellation, and future file downloads
- `drift` + `sqlite3` for the local cache database
- `shared_preferences` for server URL/theme/reader prefs
- `url_launcher` for external AO3 links
- Planned: `pdfrx` (PDF), `archive`/`html`/`xml`/`crypto`/`path` (ported Niman
  EPUB reader), `connectivity_plus`, `flutter_local_notifications`,
  `workmanager`, `path_provider`, `share_plus` if needed.

### Android configuration

- `applicationId = dev.nihmar.ao3downloader`
- `minSdk = 33`, current `targetSdk`
- `INTERNET` and `POST_NOTIFICATIONS` permissions
- `usesCleartextTraffic = true` for private LAN/Tailscale HTTP
- `allowBackup = false`

## Backend additions (small)

Most endpoints already exist. Planned additions:

- **Reader image proxy/cache**: `GET /api/library/works/{id}/reader/image?src=...`
  with per-work allowlisting, bounded size/timeout, disk cache, and integration
  into reader payloads. Keeps remote images off the client's network stack and
  enables offline image caching.
- **File change metadata**: ETag or `Last-Modified` headers on
  `/api/library/works/{id}/files/{fmt}` for cache validation/revalidation.
- Optional lazy reader chapter endpoint only if very large works require it.
- No progress/job/queue/library API changes needed; the Android client uses the
  existing endpoints including pause/resume/reorder job controls.

## Local caching design

- Drift tables:
  - `cached_responses`: namespaced by server URL + method + path/body; stale
    while revalidate and offline fallback.
  - `library_works_cache`: cached work details/snapshots for offline library.
  - `pending_progress`: reading progress saved locally when offline, synced on
    reconnect.
- File cache:
  - bounded LRU cache of downloaded HTML/EPUB/PDF files under app storage,
    keyed by server/work/format/change token.
  - explicit **Download for offline** plus lazy caching when opening a work.
  - cache management (size, clear) in Settings.
- Reader cache:
  - cached HTML reader payloads and parsed EPUB documents/pictures.
  - Niman-style bounded EPUB picture cache (size/folder limits, temp-file
    atomic writes).
- Offline behavior:
  - cached searches/library/details/files readable offline;
  - queue shows cached snapshot with controls disabled;
  - mutations require the server, except queued reading-progress sync.
- Cache is namespaced by server URL; changing server offers keep/clear cache.

## Native reader plan (Niman port)

Port/adapt the relevant MIT-licensed Niman modules into
`mobile/lib/src/reader/niman/`:

- bounded EPUB zip reader with size/entry limits and DRM rejection
- OPF/spine/nav/NCX parsing into chapters, contents, anchors, and links
- XHTML → Markdown conversion (`HtmlMarkdown`) with escaping and anchor map
- text encoding detection (UTF-8/UTF-16/Windows-1252)
- picture extraction/cache with bounds and atomic writes
- progress counts/positions, look settings (theme/font/text size), contents
  sheet, link handling
- windowed/sliver Markdown read view (only visible blocks laid out)

Strip Niman-specific editor/annotation/math/diagram/note-conversion/read-aloud
systems. Keep MIT license/attribution notices.

Format adapters under one native reader shell:

- **HTML**: backend `/api/library/works/{id}/reader` chapters →
  `HtmlMarkdown` → native read view; progress maps directly to backend
  `chapter_index` + `scroll_percent`.
- **EPUB**: download EPUB → parse on isolate with Niman pipeline → native read
  view; pictures local cache; map spine chapter + within-chapter progress to
  backend progress.
- **PDF**: `pdfrx` in-app viewer; local page progress cache.
- **MOBI/AZW3**: no in-app reader; download/share only.

## Notifications

- `flutter_local_notifications` for job completion/failure while the app is
  running.
- `WorkManager` periodic background task (15 minutes, Android minimum) that
  polls `/api/jobs`, diffs cached statuses, and posts local notifications for
  newly finished/failed jobs.
- No foreground service.

## Feature parity checklist

### Foundation
- [x] Android 13+ Flutter project under `mobile/`
- [x] Server URL onboarding + connection test
- [x] Material 3 light/dark theme
- [x] Four-tab shell
- [x] Typed API client + error mapping
- [x] Drift/SQLite cache foundation
- [x] Local preferences
- [x] Settings: server details, test/change/forget, theme, cache summary/clear

### Search
- [x] Full filter sheet (sort, include, exclude, more, advanced)
- [x] Autocomplete token fields
- [x] Presets load/save/delete
- [x] Paste AO3 search URL / work URL / work ID
- [x] Results cards, pagination, selection, expandable tags/summary
- [x] Single/batch/bulk download dialogs with format selection
- [x] Bulk "Skip works already in library with all selected formats" option
- [x] Politeness-aware spacing presets in runtime settings (5s/2s/1s + warning)
- [x] Cached search results fallback

### Queue
- [x] Adaptive polling (4s pending / 15s idle; paused when backgrounded)
- [x] Cached queue snapshot fallback
- [x] Pause all / Resume all
- [x] Per-job pause / resume / cancel / reorder up-down
- [x] Lazy expandable per-work details
- [x] Status/progress UI and finished-job notifications in-app
- [x] Local notifications + WorkManager background checks (15-minute periodic, shared status snapshot)

### Library
- [x] Library search with full AO3-style filters and facets
- [x] Library list/cards, selection, pagination, progress display
- [x] Work details, files, update, delete file/work, add/re-download formats
- [x] Single/selected/whole-library EPUB conversion
- [x] Explicit "Save offline" file download into local cache
- [x] Cached library search/work/facets fallback when offline
- [x] Cache summary includes offline files; clear cache removes them
- [x] Export files to user-chosen Android folder via SAF (persisted folder setting + per-file "Save to folder")

### Native Reader
- [x] Port Niman EPUB/HTML→Markdown reader subset (MIT attribution)
- [x] HTML reader adapter + progress sync/offline queue
- [x] EPUB reader adapter + local picture cache/mapping progress
- [x] PDF adapter via `pdfrx`
- [x] Reader look settings (theme, font size), contents, links, anchor/endnote scrolling
- [x] Backend reader image proxy/cache endpoint + client image cache
- [x] HTML reader payload prefetch + image cache + offline progress queue; EPUB/PDF files cached locally with version revalidation and bounded LRU eviction
- [x] HTML conversion isolated off the UI isolate; local per-format progress for EPUB/PDF
- [ ] Windowed/block-sliver reader renderer (current renderer lays out a whole chapter at a time; large single-chapter works may need optimization)
- [x] Job detail work lists paginated (100 items/page) and lazily rendered; queue detail polling throttled for large jobs
- [x] App launcher icon (legacy mipmaps + adaptive icon)

### Settings & account
- [x] Runtime settings get/update/reset (AO3 + FanFiction.Net sections)
- [x] AO3 login, cookie import, verify, logout
- [x] Full cache management UI (offline files, reader images, EPUB picture cache cleared)

### Multi-source (FF.net + source-scoped cache)
- [x] Models parse `source`, `source_meta`, source capabilities, and FF.net filters
- [x] Source-aware API routing with AO3 legacy-route compatibility
- [x] Search source switcher + FF.net filter sheet + source-aware downloads
- [x] Library source filter/badges, source metadata, source-aware selection/actions
- [x] Reader route/source-aware progress, HTML/EPUB/PDF paths, image proxy paths
- [x] Queue source badges and source-scoped move ordering
- [x] Per-source runtime settings (spacing/workers/concurrency/timeout/retries)
- [x] Drift schema v4 source-scoped cache/offline keys with v3 AO3 migration
- [x] Offline export filename/cache isolation and local progress source isolation
- [x] Widget/unit tests for source models, routing, cache isolation, and migration

### Polish & release
- [x] Pending reading-progress sync queue + local per-format EPUB/PDF progress
- [x] Widget/unit tests for existing features
- [x] Debug and release APK build verification
- [ ] Android 13+ device QA over LAN/Tailscale
- [x] Remote HTML reader image proxy/cache

## Implementation phases

1. **Scaffold + setup** — Done.
2. **Search + presets + download dialogs** — Done.
3. **Queue** — Done (including local notifications + WorkManager 15-minute checks).
4. **Library + offline file cache** — Done.
5. **Native reader (Niman port + HTML/EPUB/PDF)** — Done (remote HTML image proxy/cache remains).
6. **Offline polish, pending progress sync, remaining settings/account parity** — Done.
7. **Full test pass, device QA, release APK build** — Debug and signed release APK verified; Android device QA remains.

## Signing

Local release signing is configured through `android/key.properties` and
`android/app/ao3downloader-release.jks` (both gitignored). Without
`key.properties`, the Gradle config falls back to debug signing. The generated
local release APK is signed with this local key.

## Verification commands

Python server:

```bash
uv run pytest
uv run ruff check .
uv run ruff format --check .
node --check src/ao3downloader/static/app.js
```

Flutter client:

```bash
cd mobile
flutter analyze
flutter test
flutter build apk --debug
```

Drift code generation (after changing `app_database.dart`):

```bash
cd mobile
dart run build_runner build
```

No GitHub Actions/CI workflows are used; all checks run locally.
