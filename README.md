# AO3Downloader

A local web app for searching AO3 (Archive of Our Own), downloading works in any
format AO3 offers, and managing the downloaded library.

> **Status:** design phase. This README describes the intended product and the
> current proposal; it will be updated as the implementation lands.

## Goals

- Browse and filter AO3 works from a web UI: pick a fandom and use the full set
  of AO3 search filters (ratings, warnings, categories, completion status, word
  count, dates, language, characters, relationships, additional/excluded tags,
  sorting, crossovers, etc.).
- Download a work in any format AO3 exposes for it (`html`, `epub`, `pdf`,
  `mobi`, `azw3`), with **HTML as the default**.
- Manage downloaded works locally: list/search the library, inspect metadata,
  open or re-download files in other formats, and delete entries.
- Run entirely locally. All AO3 traffic is performed by the Python server; the
  browser never talks to AO3 directly.

## Proposed architecture

- **Dependency management & runtime:** [`uv`](https://docs.astral.sh/uv/)
  (`uv sync`, `uv run ao3downloader` or `uv run uvicorn ...`).
- **Server:** Python + FastAPI + Uvicorn.
- **AO3 client:** Python (`httpx`), responsible for fetching search/filter
  pages, tag suggestions, work metadata, and download files. Includes rate
  limiting, retries, and a configurable user agent.
- **Frontend:** Served by the Python app. Small Jinja2 templates plus vanilla
  JS/HTMX (or a minimal single-page UI) so no Node toolchain is required.
- **Library store:** SQLite database for work/file metadata plus a local
  downloads directory on disk.
- **Background jobs:** In-process download queue with status reporting to the
  UI (no external broker required).

### Planned layout

```text
pyproject.toml
src/ao3downloader/
  __main__.py        # entry point
  app.py             # FastAPI app + routes
  ao3/               # AO3 HTTP client, URL builders, HTML parsers
  library/           # SQLite models/repository + file storage
  jobs.py            # download queue/workers
  templates/         # UI templates
  static/            # CSS/JS assets
tests/
```

## Intended usage (to be finalized)

```bash
uv sync
uv run ao3downloader
# open http://127.0.0.1:8000
```

Configuration (AO3 session cookie, download directory, listen host/port, user
agent, concurrency) will live in environment variables and/or a local config
file, with sane defaults.

## Legal / etiquette notes

- This tool is for personal, respectful use of AO3.
- It should rate-limit requests and identify itself sensibly.
- Users are responsible for complying with AO3's Terms of Service and with the
  wishes of authors regarding their works.
- Downloading works that require an AO3 account requires the user to supply
  their own valid session.

## License

MIT — see [LICENSE](LICENSE).
