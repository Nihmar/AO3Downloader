# AO3Downloader — Open Questions / Plan

Design-phase questions to resolve before implementation. Answer inline under each
item, or reply "use defaults" for all.

## 1. Authentication

- Support public works only, or also logged-in AO3 access (restricted works, subscriptions/bookmarks)?
- If login: paste a session cookie (recommended) vs username/password form?

**Default:** public works + optional pasted session cookie.

**Answer:**

## 2. Search & filters

- Do you want every filter field on AO3's work search (ratings, warnings, categories, crossover, completion, word count, updated date, language, fandom, characters, relationships, additional/excluded tags, sort)?
- Fandom picking via AO3 autocomplete?
- Also support pasting an AO3 search URL?
- Save filter presets?

**Default:** full filter form + fandom autocomplete + paste-URL support, no saved presets initially.

**Answer:**

## 3. Downloading scope

- Single work downloads only, or also bulk-download every result on a search results page (with safety limit)?
- For multi-chapter works, one combined file per format?
- Series support?

**Default:** single work + optional bulk with max-count limit; no series support initially.

**Answer:**

## 4. HTML meaning

- Use AO3's official `.html` download file (if available for the work) with fallback to the full-work page HTML?

**Default:** official HTML download link, fallback to full-work page.

**Answer:**

## 5. Available formats

- Confirm all of `html`, `epub`, `pdf`, `mobi`, `azw3`, detected per work.
- Should the UI default to HTML and let you pick one/multiple/all formats?

**Default:** detect available formats, HTML preselected, allow choosing multiple or all.

**Answer:**

## 6. File manager features

- Which manager capabilities matter? Proposed set:
  - list/search library
  - view metadata/tags
  - open/read file
  - re-download another format
  - delete work/all formats
  - update if AO3 work changed
- Also wanted: collections/tags/notes/read-status, importing an existing folder, or in-app reading?

**Default:** proposed set only, no in-app reader or import initially.

**Answer:**

## 7. Storage layout

- Where should downloads and SQLite DB live? Proposed: configurable data dir, default `~/.local/share/ao3downloader/` vs `./data/` inside project for easy portability?
- Any preferred filename/folder format (e.g., `Title - Author [id].ext`)?

**Default:** `./data/downloads/<work-id>/` + `./data/library.db`, configurable via env.

**Answer:**

## 8. UI/access

- Single-user localhost only, or LAN/multi-user?
- Preferred look: clean server-rendered pages with light JS, or more app-like SPA?
- Dark mode needed?

**Default:** localhost single-user, FastAPI + Jinja2 + vanilla JS/HTMX-style, responsive and dark-mode-friendly.

**Answer:**

## 9. Extra features

- Any needed now: subscription/update checking for AO3 works, in-app stats, export/import library, concurrent download controls, proxy support?

**Default:** none initially; configurable concurrency + rate limit only.

**Answer:**

## 10. Platform target

- Linux only is fine?
- Add Docker or a standalone packaged binary later?

**Default:** Linux/macOS via uv, no Docker initially.

**Answer:**
