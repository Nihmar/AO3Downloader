# AO3 Downloader

A local web app for searching [Archive of Our Own (AO3)](https://archiveofourown.org),
[FanFiction.Net](https://www.fanfiction.net) (opt-in), and [Wattpad](https://www.wattpad.com),
downloading works (HTML by default, plus every format AO3 offers), and managing
a local library with AO3-style filters. Each source has its own polite rate
limiter and worker pool so jobs from different sites can run concurrently.

Built with Python + FastAPI, managed and run with [`uv`](https://docs.astral.sh/uv/).
The UI is responsive (desktop and mobile) with dark and light themes.

> **Unofficial project:** not affiliated with or endorsed by AO3, the OTW,
> FanFiction.Net, or Wattpad. Intended for personal, non-commercial offline
> reading only; do not deploy it publicly or use it to host, redistribute, or
> commercialize content. See [ACCEPTABLE_USE.md](ACCEPTABLE_USE.md) and each
> site's Terms of Service before use. FanFiction.Net support is opt-in
> (`FFN_ENABLED=true`) and disabled by default; Wattpad support can be disabled
> with `WATTPAD_ENABLED=false`.

## Features

- **Search AO3 with the full work-filter set**
  - Fandoms (with AO3 tag autocomplete), characters, relationships, additional
    tags, other tags to include/exclude
  - Ratings, archive warnings, categories, and exclusions
  - Completion status, crossovers, single-chapter filter, word count range,
    date updated range, language, stats (hits/kudos/comments/bookmarks), title,
    creator, advanced word count/date expressions
  - Sorting on every AO3 sort column + direction, pagination
  - Paste an AO3 **search URL**, **tag works URL**, **work URL**, or **work ID**
- **Downloads**
  - HTML is always selected by default (official AO3 HTML download, falling
    back to the full-work page HTML if the work doesn't list an HTML download)
  - Detects and offers all formats AO3 makes available for a work: EPUB, PDF,
    MOBI, AZW3, HTML
  - One combined file per work/format (multi-chapter works are not split by
    chapter)
  - Single work download, download selected search results, or bulk download
    any range of results from the current search (e.g. results 1–4,000)
  - Bulk downloads first scrape the selected result range once to collect the
    AO3 work IDs, then queue download jobs **by those exact IDs** in chunks of
    `AO3_BULK_MAX` (default 200 works), so the batch stays stable even if search
    results change while it runs
  - **Skip works already in library** is checked by default for bulk
    collection: works that already have all selected formats on disk are
    skipped during ID collection, without fetching their work page or files
    (uncheck it to re-download/refresh existing works)
  - Each ID chunk is queued as soon as it is collected, and the default two
    job workers let ID collection and download jobs run concurrently
  - Background queue with progress, per-work status, pause/resume all or
    individual jobs, **Cancel all** for every queued/running/paused job,
    reordering of queued jobs, cancellation, history, and on-demand work lists;
    large queues are paged from the server so more than 100 pending jobs are
    shown; paused/running jobs resume automatically after a server restart
- **Library manager**
  - Every downloaded work is stored with metadata (authors, fandoms, tags,
    ratings, warnings, categories, stats, summary, timestamps)
  - Filter your local library much like AO3: fandom/character/relationship/tag
    include and exclude, source filter, FF.net genres (include/exclude), ratings,
    warnings, categories, completion, crossovers, word count, date updated,
    language, stats, title/author, text search, format
  - Open or save files, view full details, add/re-download formats from AO3,
    check for/update changed works, delete individual files or whole works
  - Select works in the library for bulk actions, including **Save selected**
    in a chosen format: downloads a ZIP archive keeping the library folder
    structure on the web, or saves one ZIP archive into the chosen Android
    folder (works missing that format are skipped and reported). A **Flat files
    (no subfolders)** option stores every file at the root of the ZIP with
    unique work names instead of recreating the library tree. The save can be
    cancelled from the client, and the server builds large exports as a
    temporary ZIP on disk, streams it to the client, then removes the temporary
    file; **Select all** (**Select all filtered** on Android) selects every work
    matching the current filters, not just the visible page
  - **Remove duplicates** (web, in Library actions): lists stories with the same
    title, author and language, such as one posted on both AO3 and FF.net. Copies
    that also match in chapters and length are ticked; you review the list and
    confirm before anything is deleted, and one copy of each always stays
- **In-app reader**
  - Reads downloaded HTML works (AO3 download HTML, or the full-work-page
    fallback) chapter by chapter with a contents list, previous/next navigation,
    summary/notes panel, and persistent text-size controls
  - Tracks reading position per work (chapter + scroll percentage) in SQLite;
    reopening a work resumes where you stopped, and library cards show
    “Continue reading” with a progress bar
  - Internal endnote links, chapter notes above the text, endnotes after the
    chapter, images, and formatted text are preserved; unsafe markup is stripped
- **Reading and queue shortcuts (web app and Android)**
  - "Continue reading" shelf, All / Unread / Reading / Finished switch, "Last
    read" sort, and mark as finished/unread in the work details
  - Quick library search (press `/` on the web), clickable tags and authors, and
    "Update works in progress" in Library actions; the web selection is kept
    across pages
  - "In library" badge on search results you already downloaded
  - "Retry failed" / "Resume cancelled" on finished queue jobs
  - Reader display options (page colour, font, line spacing, width/margins); on
    the web ←/→ change chapter
- **Convert to EPUB**
  - Per book, for selected library works, or for the whole library (all works
    that have HTML but no EPUB yet), with background jobs for selection/library
    conversions; **Force reconvert** actions rebuild already-converted EPUBs
    from HTML for selected or all works
  - Tuned specifically for AO3 HTML downloads and matched to Niman's EPUB writer
    (the reference export): a work without chapter headings is one page
    (`note.xhtml`); otherwise `note-1.xhtml` is a title page (`<h1>` with slug
    id), each chapter is a subsequent `note-N.xhtml` with an `<h2 id="chapter-N">`
    heading, `<article class="note">` bodies, Niman's CSS plus an empty
    `fonts.css`, OPF metadata/nav, and well-formed XHTML; `<br>` splits
    paragraphs, layout divs/spans are unwrapped, whitespace is normalized,
    quotes are escaped as `&quot;`, and chapter notes/endnotes stay with their
    chapter (summary/notes front matter and internal endnote links are
    rewritten across XHTML files)
  - Produces EPUB 3 (stored `mimetype`, `container.xml`, OPF metadata, nav, CSS,
    well-formed XHTML, embedded images); data-URI images are embedded, remote
    images are fetched best-effort (bounded) and become links if unavailable
  - Converted EPUBs are marked with `origin = converted`; official AO3 EPUB
    files are never overwritten even with force. Background conversion jobs run
    in their own local utility pool independently of download/update jobs and
    are not paused by the global download-queue pause
- **FanFiction.Net search and downloads (opt-in)**
  - Disabled by default; enable with `FFN_ENABLED=true` and restart. Public
    works only (no FF.net account login/cookie support and no bypass of age,
    login, CAPTCHA, or Cloudflare challenges).
  - Search by keywords (match any/title/summary) with or without a fandom
    (autocomplete backed by FF.net's public category picker, plus manual
    category ID/path for advanced use), plus genre, rating, language, status,
    length, sort, crossover, and character ID filters; paste a FanFiction.Net
    story/category/search URL or story ID to open/download directly.
  - Stories are fetched chapter by chapter with polite spacing (no official
    combined download exists) and stored as one self-contained HTML file; the
    reader and local EPUB conversion work on the assembled file without
    re-fetching chapters.
  - Bulk search-range collection queues FF.net download jobs by story ID with
    per-source skip-existing support, separate request limiter, and independent
    worker pool/concurrency settings; queue details show chapter-by-chapter
    fetch progress for multi-chapter stories.
  - Library records store the source and source-specific metadata (genres,
    favorites/follows/reviews, pairing format, etc.); FF.net files live under
    `downloads/FanFiction.net/...` and numeric ID collisions with AO3 are safe.
- **Wattpad search and downloads**
  - Search public Wattpad stories by keywords or one of Wattpad's categories
    (`Romance`, `Fantasy`, `Fanfiction`, etc.), with presets and source-aware
    library filters; paste a Wattpad story URL or story ID to open/download it.
  - Chapters are fetched one API request at a time with polite spacing and
    assembled into one self-contained HTML file. The story cover and inline
    chapter images are preserved in the HTML, shown in the in-app reader (via
    the server-side image cache), and embedded in converted EPUBs.
  - Wattpad files live under `downloads/Wattpad/...`; per-source limiter,
    worker pool, runtime settings, bulk collection, updates, and EPUB
    conversion work like the other sources. Account login and challenge bypass
    are not supported.
- **Saved filter presets** scoped to their source (AO3 presets remain AO3)
- **Editable settings in the web app** (Settings → Download & AO3 settings):
  request spacing (with 5s/2s/1s presets and rate-limit warning), workers,
  concurrency, timeout, retries, bulk limits, and User-Agent apply immediately
  and persist locally; one click resets them to environment defaults
- **Library source filter:** a compact segmented source switch (`All`, `AO3`,
  `FanFiction.Net`/`FFN`, `Wattpad`) instead of a cramped dropdown.
- **AO3 account support**
  - Log in with username/email + password (form) for restricted works
  - Or paste a browser `Cookie` header from a logged-in AO3 session
  - Passwords are never stored; session cookies are stored locally in SQLite
- **Politeness built in:** requests are spaced out (default 5 seconds between
  requests, concurrency 2) with retries/backoff for rate limiting and server
  errors.

## Requirements

- **Prebuilt server binaries:** Linux x64 or Windows x64 (no Python install needed)
- **Running from source:** Linux (or macOS) with [`uv`](https://docs.astral.sh/uv/getting-started/installation/)
- **Android client:** Android 13+ (prebuilt APK)
- Internet access to `archiveofourown.org` (plus `fanfiction.net` if enabled, and
  `wattpad.com` unless disabled)

## Using the GitHub Releases

Prebuilt releases are published on the
[GitHub Releases page](https://github.com/Nihmar/AO3Downloader/releases).
There are two independent release lines:

- `server-v*` — the AO3Downloader server for **Linux x64** and **Windows x64**.
- `mobile-v*` — the **Android** client APK (Android 13+).

Releases are **not** built automatically from `main`. The maintainer bumps the
version and pushes a matching tag; the GitHub Actions workflows run tests,
build/test the artifacts, and publish the release. Continuous integration runs
tests for both the server and mobile app on every push/PR to `main`.

### Server release (Linux and Windows)

The server archives are standalone executables: Python and all dependencies are
bundled, so you do **not** need Python or `uv` on the machine running the
release.

1. Open the latest **Server** release on the Releases page and download the
   archive for your OS (and optionally `SHA256SUMS.txt`):
   - Linux: `ao3downloader-server-<version>-linux-x64.tar.gz`
   - Windows: `ao3downloader-server-<version>-windows-x64.zip`
2. Optionally verify the download:
   - Linux:
     ```bash
     grep 'linux-x64' SHA256SUMS.txt | sha256sum -c -
     ```
   - Windows PowerShell (compare the printed hash with the matching line in
     `SHA256SUMS.txt`):
     ```powershell
     Get-ChildItem .\ao3downloader-server-*-windows-x64.zip | Get-FileHash -Algorithm SHA256
     ```
3. Extract and start the server:
   - **Linux:**
     ```bash
     tar -xzf ao3downloader-server-<version>-linux-x64.tar.gz
     cd ao3downloader-server-<version>
     ./ao3downloader
     ```
     If the executable bit was lost while downloading, run
     `chmod +x ao3downloader` first.
   - **Windows:** extract the zip, open the extracted folder, and double-click
     `ao3downloader.exe` (or run `.\ao3downloader.exe` from PowerShell). If
     SmartScreen appears, choose **More info → Run anyway** — the binaries are
     unsigned, so verify the checksum first if you prefer.
4. Open the printed URL in your browser, usually
   `http://127.0.0.1:8000`. Keep the server terminal window open while using
   the app. At startup it also prints LAN and Tailscale URLs for your phone.
5. To connect the Android app, keep the server running and make sure the phone
   is on the same Wi-Fi/LAN or connected to the same Tailscale network. On
   Windows, allow the server through the firewall for **private networks** if
   prompted (or if the phone cannot connect). Enter the printed LAN/Tailscale
   URL in the app. Do not expose the server to the public internet.
6. Server data (SQLite database and downloads) is stored outside the extracted
   folder: `~/.local/share/ao3downloader` on Linux/macOS and
   `%LOCALAPPDATA%\ao3downloader` on Windows. Override it with `AO3_DATA_DIR`
   if desired. To upgrade, stop the server (`Ctrl+C`), download/extract the
   new release, and start it again; your library and queue are preserved in the
   data directory.
7. Environment overrides work the same way as running from source, for example:
   - Linux: `AO3_HOST=127.0.0.1 AO3_PORT=8000 ./ao3downloader`
   - Windows PowerShell: `$env:AO3_PORT=8000; .\ao3downloader.exe`

### Android app release

1. On an Android 13+ phone, open the latest **Mobile** release on the Releases
   page and download:
   - `ao3downloader-mobile-<version>-arm64-v8a.apk` — recommended for almost
     all modern phones (smaller download).
   - `ao3downloader-mobile-<version>-universal.apk` — works on any supported
     ABI if you are unsure.
   - Optionally verify the APK with the SHA-256 hash in `SHA256SUMS.txt`
     (`sha256sum` on Linux, `Get-FileHash` in PowerShell, or any Android
     checksum app).
2. Open the downloaded APK. Android will ask you to allow installing from that
   source/app; enable it for your browser or file manager, then confirm
   installation. The APK is signed with the project release key.
   Google Play Protect may still warn that it has not seen the app before: that
   is about the app not being on Google Play, not about its signature.
3. Start your AO3Downloader server first (see above), then open the app. Enter
   your server URL — the **LAN** URL if the phone is on the same Wi-Fi, or the
   **Tailscale** URL if using Tailscale — and use **Test connection** / save.
   The app never contacts AO3 directly.
4. To update the app, tap **Update** when it offers a new version (or use
   **Settings → About → Check for updates**), or install a newer APK over the
   existing installation; app settings and signed-in server state are
   preserved. The server must be
   running for new searches/downloads; files already saved offline in the app
   remain readable without the server.

## Run from source

```bash
uv sync
uv run ao3downloader
# open http://127.0.0.1:8000
```

By default the app listens on all interfaces (`0.0.0.0`) and prints the local,
LAN, and Tailscale URLs at startup, so you can open it from your phone over
Tailscale (keep Tailscale connected on the phone and use the printed
`http://100.x.x.x:8000` URL). Restrict it to this machine only with:

```bash
AO3_HOST=127.0.0.1 uv run ao3downloader
```

There is no Node/npm build step; the frontend is plain HTML/CSS/JS served by
the Python server.

## Configuration

Most download, worker, bulk, timeout, and User-Agent settings can be changed at
runtime in the web app under **Settings → Download & source settings**, with
separate sections for AO3, FanFiction.Net, and Wattpad. Changes are saved in
`library.db`, apply immediately to new requests/jobs, and override the
environment values below; **Reset to env defaults** restores the environment
values. Request spacing is editable from 1 to 300 seconds per source (default
and recommended: 5 seconds; minimum 1 second). Listener address, port, data
directory, source base URLs, `FFN_ENABLED`, and `WATTPAD_ENABLED` are read-only
in the UI and still require editing the environment and restarting.

Set environment variables before running (all optional):

| Variable | Default | Description |
| --- | --- | --- |
| `AO3_DATA_DIR` | Linux/macOS: `~/.local/share/ao3downloader` (or `$XDG_DATA_HOME/ao3downloader`); Windows: `%LOCALAPPDATA%\ao3downloader` | SQLite DB and downloads live here |
| `AO3_HOST` | `0.0.0.0` | Listen address (set `127.0.0.1` for localhost only) |
| `AO3_PORT` | `8000` | Listen port |
| `AO3_MIN_INTERVAL` | `5.0` | Minimum seconds between AO3 requests (global; minimum 1.0) |
| `AO3_JOB_WORKERS` | `2` | Background jobs processed simultaneously (collector + download jobs overlap when ≥ 2) |
| `AO3_CONCURRENCY` | `2` | Works downloaded in parallel inside each download job |
| `AO3_TIMEOUT` | `40.0` | HTTP timeout in seconds |
| `AO3_RETRIES` | `2` | Retries for rate limits/transient errors |
| `AO3_BULK_LIMIT` | `50` | Default works per bulk request in the modal |
| `AO3_BULK_MAX` | `200` | Max works per download job; collected IDs are split into download jobs of this size |
| `AO3_BULK_COLLECT_MAX` | `10000` | Max results that one bulk request can collect IDs for |
| `AO3_USER_AGENT` | Browser-like UA with app name and repo URL | Identifiable User-Agent sent to AO3 |
| `AO3_BASE_URL` | `https://archiveofourown.org` | AO3 base URL (for tests/mirrors) |
| `FFN_ENABLED` | `false` | Enable FanFiction.Net support (opt-in; restart required) |
| `FFN_MIN_INTERVAL` | `5.0` | Minimum seconds between FanFiction.Net requests (independent limiter; minimum 1.0) |
| `FFN_JOB_WORKERS` | `2` | FanFiction.Net background jobs processed simultaneously |
| `FFN_CONCURRENCY` | `2` | FanFiction.Net stories downloaded in parallel inside each job |
| `FFN_TIMEOUT` | `40.0` | FanFiction.Net HTTP timeout in seconds |
| `FFN_RETRIES` | `2` | FanFiction.Net retries for rate limits/transient errors |
| `FFN_BASE_URL` | `https://www.fanfiction.net` | FanFiction.Net base URL (for tests/mirrors) |
| `WATTPAD_ENABLED` | `true` | Enable Wattpad support (set `false` to hide/disable) |
| `WATTPAD_MIN_INTERVAL` | `5.0` | Minimum seconds between Wattpad requests (independent limiter; minimum 1.0) |
| `WATTPAD_JOB_WORKERS` | `2` | Wattpad background jobs processed simultaneously |
| `WATTPAD_CONCURRENCY` | `2` | Wattpad stories downloaded in parallel inside each job |
| `WATTPAD_TIMEOUT` | `40.0` | Wattpad HTTP timeout in seconds |
| `WATTPAD_RETRIES` | `2` | Wattpad retries for rate limits/transient errors |
| `WATTPAD_BASE_URL` | `https://www.wattpad.com` | Wattpad base URL (for tests/mirrors) |

Editable in the web app: per-source request spacing, timeout, retries,
background jobs, works per job (plus AO3 bulk default/max/collect limits), and
the shared User-Agent. Environment-only (requires restart): `AO3_HOST`,
`AO3_PORT`, `AO3_DATA_DIR`, `AO3_BASE_URL`, `FFN_BASE_URL`, and `FFN_ENABLED`.

## Data layout

```text
<AO3_DATA_DIR>/
  library.db
  downloads/
    <Fandom>/                    # AO3 (unchanged layout)
      <Author(s)>/
        <Title> (<work-id>)/
          <Title>.html.zip
          <Title>.epub.zip
          ...
    FanFiction.net/              # FF.net (distinct root to avoid collisions)
      <Fandom>/
        <Author(s)>/
          <Title> (<story-id>)/
            <Title>.html.zip
            <Title>.epub.zip
    Wattpad/                     # Wattpad
      <Category>/
        <Author>/
          <Title> (<story-id>)/
            <Title>.html.zip
            <Title>.epub.zip
```

HTML and EPUB files are stored zipped to save space: each `.zip` holds the one
file it is named after. Opening, reading, downloading and exporting always give
the normal `.html`/`.epub`; only the files inside the data folder are zipped (use
7-Zip or `unzip` if you open them by hand, as they use bzip2/LZMA). When the
server starts and finds files that are still unzipped, for example after
updating from an older version, it queues a **Library compression** job that zips
them in the background; the library stays usable meanwhile. Server versions up to
0.3.9 cannot read a zipped library.

File and folder names are sanitized. Multi-author works appear as
`Author One, Author Two`; the primary (first) fandom is used for the top folder.
AO3 keeps its exact existing folder layout. On upgrade from an older
single-source database, the server creates a one-time backup
`library.db.bak-multisource` next to `library.db`, migrates all AO3 rows,
files, tags, progress, presets, jobs, and items with composite `(source, id)`
keys, and verifies foreign keys; existing AO3 data and paths are preserved.

## How it works

- **Backend:** FastAPI + Uvicorn. SQLite stores works, normalized tags, files,
  jobs, presets, settings (including AO3 session cookies), with downloads and
  background jobs managed in-process. Works/files/tags/progress/presets/jobs
  carry a `source` column with composite keys so AO3 and FF.net numeric IDs can
  coexist. Each enabled source has its own client, limiter, and worker pool;
  local EPUB conversion uses its own always-available utility pool/queue, so
  conversion jobs run independently from source download/update jobs and are
  not paused by the global download-queue pause.
- **AO3 client:** `src/ao3downloader/ao3/` uses `curl_cffi` for HTTP/2/TLS
  compatibility with AO3's web frontend and BeautifulSoup for parsing. It
  builds AO3 search URLs directly from the filter object, parses AO3
  result/work HTML, uses AO3's tag autocomplete endpoints (with a separate
  fast session so suggestions stay responsive during downloads), logs in with
  the AO3 login form, and streams official download links. Requests identify
  the app in the User-Agent and share a conservative global rate limiter with
  retries/backoff; it does not bypass authentication, access controls, or
  explicit blocks.
- **Why not a third-party AO3 package?** Ready-made Python packages were
  evaluated: `ao3-api` lacks full work-search filters (warnings, categories,
  dates, exclusions, etc.), its `Work` wrapper loads full chapter text
  unnecessarily, and it didn't match current download metadata reliably;
  `ao3downloader` is GPL-3.0 and requires Python < 3.13; FanFicFare is a
  heavy ebook converter rather than a filter/search/library backend. Keeping a
  small dedicated client lets the app support every filter, the current
  download menu, and our auth/queue needs without unused dependencies.
- **Source adapters:** `src/ao3downloader/sources/` defines the shared source
  registry/capability metadata and AO3 adapter; `sources/ffn/` contains the
  independent FF.net HTTP client, HTML parsers, filter/URL helpers, and
  assembled-HTML book parser. FF.net has no official combined download, so the
  client fetches the story/chapter pages with its own limiter and assembles one
  self-contained HTML file; reader/EPUB dispatch parses that file without
  re-fetching. The Wattpad adapter uses Wattpad's public v3 story/search
  endpoints and `apiv2/storytext` chapter HTML with its own limiter/backoff,
  preserving cover and inline `<img>` URLs; the shared reader image cache and
  EPUB image fetcher download them (bounded) for display/embedding.
- **AO3 HTML book model and EPUB:** `src/ao3downloader/ao3/book.py` parses AO3
  HTML downloads into sanitized chapters/metadata (AO3 preface/chapters/
  afterword shape, chapter notes/endnotes placement, chapter headings, internal
  anchors), and `src/ao3downloader/library/epub.py` builds the EPUB container.
  This follows the AO3-specific approach in Niman's `html_book_ao3.dart` and
  EPUB writer (verified against Niman's reference export: `note-N.xhtml`
  layout, title/chapter headings, `.note` article, CSS/fonts, whitespace/BR
  normalization, quoted-text escaping, OPF metadata and nav).
- **Frontend:** vanilla JS single-page app in `src/ao3downloader/static/`
  (hash routing, token inputs with autocomplete, modals, toasts, polling queue,
  reader and library selection). No external CDN or build toolchain.

## FanFiction.Net support (opt-in)

Set `FFN_ENABLED=true` before starting the server (see the configuration table)
to show FanFiction.Net in the web and Android source switchers. It is disabled
by default because FF.net's Terms of Service restrict automated clients that
exceed human-like request rates; the app complies by using 5-second default
spacing, public pages only, and stopping on blocks/challenges.

- **Public works only:** no FF.net login/cookie support, no bypass of mature
  gates, CAPTCHAs, or Cloudflare. Challenges/403/429 produce a clear error; wait
  and retry later rather than trying to evade them. See
  [ACCEPTABLE_USE.md](ACCEPTABLE_USE.md).
- **Search scope:** keywords with match any/title/summary; category URL path or
  category ID; genre (up to two), rating (K/K+/T/M/MA), language (FF.net language
  IDs from its own filter list), completion status, word-count buckets, sort
  (relevance/update/publish for keyword search; category URLs also accept the
  numeric category sort IDs), crossovers filter, and character IDs. FF.net search
  needs keywords or a category URL; a category URL is resolved to its numeric
  category ID once and cached. Tag autocomplete is not available for FF.net.
- **Downloads:** public story pages + one request per chapter; chapters are
  sanitized and assembled into `<Title>.html` with metadata, then converted to
  EPUB locally on request. Multi-chapter progress (`Chapter N/M`) is shown in
  the queue item details. Format support is HTML (and locally converted EPUB);
  PDF/MOBI/AZW3 are not advertised for FF.net. Note that multi-chapter works can
  take substantial time at polite spacing.
- **Library/migration:** FF.net works use a separate `FanFiction.Net/` folder
  root, `origin = ffn` for downloaded files, `source = ffn` in DB/API payloads,
  and source-scoped presets/tags/cache keys. AO3 legacy API routes remain
  unchanged; source-aware routes live under `/api/sources/{source}/...` and
  `/api/library/works/{source}/{work_id}...`.

## AO3 behaviour and troubleshooting

- **HTML default:** if a work lists an official HTML download, that file is
  saved. If it does not, HTML is downloaded from the full-work page
  (`?view_full_work=true`) as a fallback. Other formats are only downloaded when
  AO3 offers them for that work.
- **Faster search:** interactive requests (AO3 search, work lookups, login)
  use a **high-priority fast lane** in the shared rate limiter, so a search
  doesn't queue behind several queued download requests — it waits only for the
  next normal spacing slot (if downloads are active; otherwise immediately).
  The global default spacing (5s) is still respected. Identical searches/pages
  are also cached in memory for 60 seconds per server process (cleared on
  login/logout and restart), so pressing Search again or revisiting a page is
  instant and makes no AO3 request. Tag autocomplete uses its own fast session
  and limiter as well. Response time still depends on AO3 itself; using a
  specific fandom/tags rather than very broad queries generally helps, and the
  cache only applies to unchanged filters + page. While a search is loading, a
  **Stop search** button appears in the results toolbar to cancel waiting and
  keep the previous results.
- **429 / 503 "Page Responding Too Slowly" / rate limits:** AO3 sometimes rate
  limits or restricts automated clients, especially on busy or shared/VPN IPs.
  The app backs off and surfaces a clear error. Wait before retrying, raise
  request spacing, and keep usage personal and low-volume. Do not attempt to
  evade AO3's restrictions; if AO3 asks you to stop, stop and review
  [ACCEPTABLE_USE.md](ACCEPTABLE_USE.md).
- **Downloading more than 200 works:** in the bulk dialog set *Start at result #*
  and *How many results*, or press *Use all N results* (up to
  `AO3_BULK_COLLECT_MAX`, default 10,000 per request). A background collection
  job scrapes the selected range **once**, records the work IDs, and then queues
  download jobs by exact ID in chunks of `AO3_BULK_MAX` works (for example, all
  4,000 results become one collection job followed by 20 download jobs of 200).
  Use the result range to resume or split larger collections manually.
- **ID collection and downloads overlap:** when `AO3_JOB_WORKERS` is at least 2
  (the default), the collector posts download jobs as chunks fill and another
  worker starts downloading while collection continues. Background ID
  collection and background work-page fetches use the low-priority limiter lane
  so interactive searches/login/autocomplete (high priority) still jump ahead
  and file downloads aren't starved by collection. A collector occupies one job
  worker until it finishes; set `AO3_JOB_WORKERS=1` if you want strictly
  sequential jobs.
- **Skipping already-downloaded works:** **Skip works already in library** is
  enabled by default in the bulk download dialog. It avoids re-fetching work
  pages and files for works that already have every selected format on disk;
  works missing a selected format are still queued. Uncheck it if you want to
  re-download or refresh existing works in the range.
- **Spacing quickly:** Settings → Download & AO3 settings shows safe presets for
  AO3 request spacing. Lower spacing speeds up both ID collection and downloads
  proportionally (all AO3 requests still share the global limiter), but raises
  the request rate to AO3; keep the default 5s unless you have a reason and
  lower it only if AO3 is not rate-limiting you (minimum 1s).
- **Increasing parallelism:** effective simultaneous work slots are roughly
  `AO3_JOB_WORKERS × AO3_CONCURRENCY` (default `2 × 2 = 4`), plus the collector
  in its own worker. You can raise both in Settings (or with
  `AO3_JOB_WORKERS=4 AO3_CONCURRENCY=4 uv run ao3downloader`) to overlap
  parsing/disk I/O and keep jobs busy. Note that all HTTP requests share one
  global limiter, so `AO3_MIN_INTERVAL` caps the total request rate regardless
  of worker count; keep the default 5 seconds unless you have a specific reason
  to change it (the minimum is 1 second).
- **Time and rate limits for large batches:** with the default 5-second request
  spacing, collecting 4,000 result IDs takes ~17 minutes (200 search pages) and
  downloads begin after the first 200 IDs are collected; each work needs at
  least two AO3 requests (work page + file), so expect roughly 10 seconds per
  work overall (~11 hours for 4,000 works). Jobs can be paused (all at once or
  individually), reordered, or cancelled in the Queue. Pausing a running job
  lets its current work finish, keeps remaining work queued, and a paused bulk
  ID collector saves its progress so it resumes without re-collecting results.
  Large bulk downloads are intentionally slow to be considerate of AO3; please
  keep the conservative defaults and review [ACCEPTABLE_USE.md](ACCEPTABLE_USE.md).
- **Restricted works:** log in under Settings (or import a session cookie) and
  then retry the work or download.
- **Session cookies:** stored in `library.db` on your machine; use Log out to
  clear them.

## Android client

A Flutter Android client (Android 13+) lives in [`mobile/`](mobile/README.md).
It talks to the local Python server over LAN or Tailscale HTTP and keeps
AO3 sessions, downloads, jobs, and the library on the server. The only other
host it contacts is GitHub, to look for new versions of the app itself.

**App updates:** the app checks the project's GitHub releases when it opens
(at most every 6 hours) and offers a newer version in a banner. **Update**
downloads the APK, verifies its SHA-256 digest, and opens Android's installer,
which always asks for confirmation (the first time also to allow installs from
AO3 Downloader). **Settings → About** has a manual check and a switch for the
automatic one. The server is not updated by the app.

Implemented so far: server URL setup/connection test, Material 3 light/dark
theme, tabbed shell, typed API + Drift/SQLite cache foundation, settings
(server/theme/cache/per-source runtime), full Search (AO3 filters +
autocomplete + presets, FanFiction.Net filter subset when enabled, source
switcher, URL/work-ID parsing, results, pagination, selection, single/batch/
bulk downloads, cached fallback), Queue (adaptive polling, pause/resume all,
per-job pause/resume/cancel/reorder, source badges, lazy work details, cached
offline snapshot), and Library (source filter/badges, filters/facets, work
details with source metadata, offline file downloads, add formats,
update/delete, EPUB conversion, cached fallback), queue notifications with
WorkManager background checks, and the native reader (HTML, EPUB via the
ported Niman MIT EPUB/Markdown stack, and PDF via pdfrx) with contents, font
controls, progress sync, and offline progress queue.

Drift cache schema v4 stores source alongside works, reading progress, and
offline files so same numeric AO3/FF.net IDs never collide; older cached AO3
rows migrate automatically as `source = ao3`. Source selectors, per-source
download flows, and FF.net metadata/reader support are included.

Also implemented: runtime settings and AO3 auth screens, global foreground job
polling/queue badge, reader image proxy/cache, offline HTML reader prefetch,
bounded/versioned offline file cache, local EPUB/PDF reader progress, local
release signing configuration (gitignored keystore), and exporting library
files to a user-chosen device folder via Android's Storage Access Framework
("Save to folder" on each library file; no broad storage permission required,
persisted folder access, cached offline copies can be exported without the
server). Remaining: Android device QA over LAN/Tailscale. See
[`mobile/PLAN.md`](mobile/PLAN.md) for the detailed plan and status checklist.

```bash
cd mobile
flutter pub get
flutter run
```

## Development

```bash
uv sync
uv run pytest
uv run ruff check .
uv run ruff format --check .
```

CI (`.github/workflows/ci.yml`) runs Python lint/tests on 3.12 and 3.13 plus
`flutter analyze`/`flutter test`. Release workflows:

- **Server release** (`server-v*` tag): tests, builds standalone Linux/Windows
  executables with PyInstaller, smoke-tests them, and publishes a GitHub Release.
- **Mobile release** (`mobile-v*` tag): tests, builds signed universal and
  arm64 release APKs, verifies signatures, and publishes a GitHub Release. The
  workflow requires repository secrets `ANDROID_KEYSTORE_BASE64`,
  `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD`.

Build the server executable locally with:

```bash
uv run python packaging/build_server.py
uv run python packaging/smoke_test_server.py
```

To cut a release, bump the matching version (`pyproject.toml` or
`mobile/pubspec.yaml`), then push a matching tag (`server-vX.Y.Z` or
`mobile-vX.Y.Z`); the workflow validates tag versions and creates the GitHub
Release.

See [`FFN_PLAN.md`](FFN_PLAN.md) for the multi-source refactor and
FanFiction.Net implementation plan/checklist (per-site limiters, concurrent
worker pools, database/API/mobile migration, phased rollout).

Tests cover filter URL building/parsing, HTML parsers (search results, work
pages, restricted works), SQLite library filtering, background jobs/downloads
with fake AO3 and FF.net clients, the HTTP clients (search, fetch, login,
downloads, cookies, retries, FF.net challenge/rate-limit errors), legacy DB
migration preserving AO3 rows, FF.net fixtures and assembled HTML/EPUB
conversion, per-source API/worker/settings flows, reader progress API,
single/selection/whole-library conversion endpoints, and UI-facing API flows.

## Terms of Service and acceptable use

This is an unofficial personal-use client. AO3's FAQ says bots/scripts for
purposes that do not violate their policies are generally allowed, but scraping
for commercial activity, advertising, commercial generative AI, or apps that
host/paywall AO3 content is forbidden, and AO3 may restrict bots via
robots.txt/rate limits or ban abusive programs. FanFiction.Net's Terms of
Service restrict automated systems that exceed human-reasonable request rates
and robots.txt asks for a 5-second crawl delay; FF.net support is therefore
opt-in with conservative per-source spacing and no challenge/login bypass. Both
sites disallow AI training use. Please use this tool only for personal offline
reading, keep request rates conservative, do not expose it publicly, do not
host/redistribute/paywall downloaded works, do not bypass logins or access
controls, and stop if a site restricts or asks you to stop.

See [ACCEPTABLE_USE.md](ACCEPTABLE_USE.md) for the full acceptable-use notes and
links to official policies (AO3 Terms/Content/FAQ/robots and FF.net
Terms/robots). This project is not affiliated with AO3, the OTW, or
FanFiction.Net, is not legal advice, and comes with no warranty.

## Credits

- AO3 language names/codes in `src/ao3downloader/ao3/languages.json` are
  factual language metadata adapted via the MIT-licensed lnreader-plugins AO3
  plugin list; they correspond to AO3's language selector.
- Python dependencies are listed in `pyproject.toml`/`uv.lock` with their own
  licenses (FastAPI, Uvicorn, curl_cffi, BeautifulSoup/lxml, and others).
- Test fixtures are small hand-written HTML snippets; no AO3 works, user
  cookies, or credentials are included in this repository.
- The AO3 HTML book parser and EPUB container structure follow the approach of
  [Niman](https://github.com/Nihmar/Niman) (MIT, same author), especially its
  AO3-specific HTML profile (`html_book_ao3.dart`) and EPUB writer conventions.

## License

MIT — see [LICENSE](LICENSE). The license applies to this project's source code
only, not to any AO3 content you download or to AO3's trademarks/content.
