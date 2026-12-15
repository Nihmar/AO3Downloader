# AGENTS.md

Guidance for AI coding agents working in this repository.

## Project

AO3Downloader is a local web app that searches/filters AO3, downloads works in
AO3's available formats (HTML by default), and manages the downloaded library.

## Non-negotiable constraints

- **Python server + Python AO3 client.** All interactions with AO3 (searching,
  filters, autocomplete, metadata, downloads) must happen in Python. The
  frontend must never call AO3 directly.
- **`uv` is the package manager and runner.** Manage dependencies in
  `pyproject.toml`/`uv.lock` and document/run commands with `uv sync` and
  `uv run ...`. Do not introduce a Node/npm build requirement.
- Keep the app local-first and runnable without external services (no Redis,
  Postgres, etc.). Use SQLite + local files as needed.
- Be polite to AO3: centralized HTTP client with rate limiting, retries, and a
  configurable/identifiable user agent. Never add aggressive scraping.
- Do not commit secrets, AO3 session cookies, or downloaded works.

## Conventions

- Python `>=3.12`, type hints where practical, formatting/linting via `ruff`.
- Keep AO3 HTML parsing isolated in `src/ao3downloader/ao3/` and cover parsers
  with fixture-based tests.
- Store library metadata in SQLite and files under a configurable data
  directory; never store absolute paths in the DB when relative paths suffice.
- All user-supplied filenames must be sanitized; serve files only from the
  configured library directory (avoid path traversal).
- Add/update tests for meaningful behavior changes; run `uv run pytest` and
  `uv run ruff check .` before finishing.
- Update `README.md` when user-facing behavior or configuration changes.

## Current status

Design phase: the product questions in the README/issue discussion must be
resolved before implementing the full app. Check this section for updates.
