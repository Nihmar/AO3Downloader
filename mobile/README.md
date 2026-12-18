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
  token inputs, presets load/save/delete, paste AO3 URL/search URL/work ID,
  results with expandable cards, pagination, selection, single/batch/bulk
  download dialogs (bulk includes **Skip works already in library**), offline
  cached search fallback
- Queue: adaptive polling, cached offline snapshot, pause/resume all, per-job
  pause/resume/cancel/reorder, lazy expandable per-work details
- Library: full AO3-style filters/facets, pagination, selection, work details,
  files, offline file download, update/delete, add formats, EPUB conversion,
  cached library fallback when offline, and **Save to folder** export to a
  user-chosen Android folder via the Storage Access Framework (SAF)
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
- Runtime settings editor (with polite 5s/2s/1s request-spacing presets and
  rate-limit warning) and AO3 account login/cookie/verify/logout in Settings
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

Remaining: Android device QA over LAN/Tailscale and optional future polish
(windowed reader renderer, smaller ABI-split release APKs). See
[`PLAN.md`](PLAN.md) for the full phased plan and status.

All AO3 access stays on the Python server; the app only talks HTTP to that
server over private LAN/Tailscale.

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
