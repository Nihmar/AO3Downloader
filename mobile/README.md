# AO3 Downloader — Android client

Flutter client for the local AO3 Downloader FastAPI server.

## Current status (Phases 1–5 + review fixes)

- Android 13+ app (`minSdk = 33`)
- Server URL onboarding with connection test (`GET /api/meta`)
- Material 3 light/dark theme
- Tabbed shell (Search, Library, Queue, Settings)
- Settings: server details, connection test, change/forget server, theme,
  download folder picker, cache summary/clear
- Typed API foundation and Drift/SQLite local cache foundation
- Local preferences for server URL and theme
- Search: full AO3 filter sheet (include/exclude/more/advanced), autocomplete
  token inputs, source-scoped presets load/save/delete, paste AO3 or
  FanFiction.Net URL/search-recipe/work ID, source switcher (FanFiction.Net
  shown when enabled on the server, with an FF.net keyword/category/genre/
  rating/status/length/sort filter sheet), source badges, results with
  expandable cards, pagination, selection, single/batch/bulk download dialogs
  (bulk includes **Skip works already in library**), offline cached search
  fallback
- Queue: adaptive polling, cached offline snapshot, pause/resume all, per-job
  pause/resume/cancel/reorder, lazy expandable per-work details with FF.net
  chapter progress messages
- Library: source filter and badges, full AO3-style filters/facets (including
  FF.net genres/source facets), source-aware mixed selection, pagination, work
  details with source metadata (FF.net genres/favs/follows/reviews), files,
  offline file download, update/delete, add formats, EPUB conversion, cached
  library fallback when offline, and **Save to folder** export to a
  user-chosen Android folder via the Storage Access Framework (SAF); FF.net
  exports use an `FFN - ` prefix and source-isolated cache folders
- Queue notifications: local notifications for finished jobs + WorkManager
  15-minute background checks; shared status snapshot avoids duplicates
- Native reader (no WebView):
  - HTML from the backend reader API converted through Niman's MIT-licensed
    `HtmlMarkdown` pipeline
  - EPUB parsed with the ported Niman EPUB stack (bounded zip reader, OPF/nav
    parsing, picture extraction/cache, XHTML→Markdown) in a background isolate
  - PDF via bundled `pdfrx` (PDFium)
  - chapters/contents sheet, prev/next, font-size controls, progress restore
    and debounced save, offline progress queue
  - theme-aware native Markdown rendering with images and external/internal
    link handling

- App launcher icon (red/open-book branding, adaptive + legacy PNGs)
- Paginated/lazy-rendered job detail work lists for very large jobs
- Runtime settings editor with separate AO3 and FanFiction.Net sections
  (polite 5s/2s/1s request-spacing presets per source, workers, concurrency,
  retries, timeout, shared User-Agent) and AO3 account login/cookie/verify/
  logout in Settings
- Reader image proxy/cache through the server, local reader image cache, offline
  HTML reader prefetch, anchor/endnote navigation improvements
- Bounded/versioned offline file cache with LRU eviction, bounded response
  cache, local per-format reader progress for EPUB/PDF, isolated HTML
  conversion, global foreground job polling with queue badge, notification tap
  routing, and signed local release builds (gitignored `android/key.properties`
  + `.jks`)
- User-chosen download folder: pick a folder in **Settings → Download folder**
  (or on first **Save to folder**), then export any library file there from its
  details sheet. Uses Android's system folder picker with persisted read/write
  permission (no broad storage permission), overwrites same-name exports,
  derives safe `<Title> (<work id>).<format>` filenames, and works offline for
  files already cached in the app or for cached/older offline copies if the
  server is unreachable. Exported files live outside the app cache and are not
  removed by **Clear cache** or uninstalling the app.

Multi-source foundation: server metadata exposes source capabilities; models
parse `source`/`source_meta`; source-aware API routes are used for FF.net while
AO3 keeps legacy routes; Drift schema v4 stores source in cached works, pending
progress, and offline files (existing AO3 cache rows migrate to `ao3`); the
reader route accepts a `source` query/path; FF.net `/api/library/works/ffn/...`
reader/image/files/progress routes and cache folders are source-scoped.

Remaining: Android device QA over LAN/Tailscale and optional future polish
(windowed reader renderer, smaller ABI-split release APKs). See
[`PLAN.md`](PLAN.md) for the full phased plan and status.

All AO3 access stays on the Python server; the app only talks HTTP to that
server over private LAN/Tailscale. The one exception is the in-app updater,
which reads this repository's GitHub releases and opens a verified APK in
Android's installer (banner on launch, manual check in **Settings → About**).

## Run

Start the Python server first:

```bash
cd ..
uv run ao3downloader
```

Then run the Android app:

```bash
flutter pub get
flutter run
```

Enter the LAN or Tailscale URL printed by the server, for example
`http://100.x.x.x:8000`. Plain HTTP is enabled for private LAN/Tailscale use;
do not expose the server publicly.

## Development

```bash
flutter analyze
flutter test
flutter build apk --debug
```

Drift generated code (`lib/data/cache/app_database.g.dart`) is committed; after
changing tables in `app_database.dart`, regenerate with:

```bash
dart run build_runner build
```
