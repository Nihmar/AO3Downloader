# AO3 Downloader — Android client

Flutter client for the local AO3 Downloader FastAPI server.

## Current status (Phases 1–2)

- Android 13+ app (`minSdk = 33`)
- Server URL onboarding with connection test (`GET /api/meta`)
- Material 3 light/dark theme
- Tabbed shell (Search, Library, Queue, Settings)
- Settings: server details, connection test, change/forget server, theme, cache summary/clear
- Typed API foundation and Drift/SQLite local cache foundation
- Local preferences for server URL and theme
- Search: full AO3 filter sheet (include/exclude/more/advanced), autocomplete
  token inputs, presets load/save/delete, paste AO3 URL/search URL/work ID,
  results with expandable cards, pagination, selection, single/batch/bulk
  download dialogs, offline cached search fallback

Library, Queue, notifications, offline files, and native readers are planned in
the next phases. All AO3 access stays on the Python server; the app only talks
HTTP to that server over private LAN/Tailscale.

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
