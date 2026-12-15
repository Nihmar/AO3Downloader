# AO3Downloader — Open Questions / Plan

> **Implementation status:** Answered and implemented (search, full AO3 filters, presets, URL paste, single/bulk downloads with HTML default + available formats, login/cookie auth, local library with AO3-style filters, dark/light responsive desktop + mobile UI). See README.md.

Design-phase questions to resolve before implementation. Answer inline under each
item, or reply "use defaults" for all.

## 1. Authentication

- Support public works only, or also logged-in AO3 access (restricted works, subscriptions/bookmarks)? BOTH
- If login: paste a session cookie (recommended) vs username/password form? FORM

**Default:** public works + optional pasted session cookie.

**Answer:**

## 2. Search & filters

- Do you want every filter field on AO3's work search (ratings, warnings, categories, crossover, completion, word count, updated date, language, fandom, characters, relationships, additional/excluded tags, sort)? YES
- Fandom picking via AO3 autocomplete? IF POSSIBLE
- Also support pasting an AO3 search URL? YES
- Save filter presets? YES

**Default:** full filter form + fandom autocomplete + paste-URL support, no saved presets initially.

**Answer:**

## 3. Downloading scope

- Single work downloads only, or also bulk-download every result on a search results page (with safety limit)? EVERY WITH SAFETY LIMIT
- For multi-chapter works, one combined file per format? ONE FILE PER WORK, WITH ALL CHAPTERS IN ONE FILE
- Series support? NOT INITIALLY

**Default:** single work + optional bulk with max-count limit; no series support initially.

**Answer:**

## 4. HTML meaning

- Use AO3's official `.html` download file (if available for the work) with fallback to the full-work page HTML? YES

**Default:** official HTML download link, fallback to full-work page.

**Answer:**

## 5. Available formats

- Confirm all of `html`, `epub`, `pdf`, `mobi`, `azw3`, detected per work.
- Should the UI default to HTML and let you pick one/multiple/all formats? YES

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
- Also wanted: collections/tags/notes/read-status, importing an existing folder, or in-app reading? NOT THESE FOR NOW

**Default:** proposed set only, no in-app reader or import initially.

**Answer:**

## 7. Storage layout

- Where should downloads and SQLite DB live? Proposed: configurable data dir, default `~/.local/share/ao3downloader/` vs `./data/` inside project for easy portability? CONFIGURABLE DATA DIR, THE DEFAULT IS GOOD
- Any preferred filename/folder format (e.g., `Title - Author [id].ext`)? I WOULD LIKE: FANDOM/AUTHOR/TITLE/ActualFile.html BUT I'M OPEN TO MORE STRUCTURED OPTIONS

**Default:** `./data/downloads/<work-id>/` + `./data/library.db`, configurable via env.

**Answer:**

## 8. UI/access

- Single-user localhost only, or LAN/multi-user? LOCALHOST/LAN, SINGLE USER
- Preferred look: clean server-rendered pages with light JS, or more app-like SPA? MORE LIKE AN APP
- Dark mode needed? YES

**Default:** localhost single-user, FastAPI + Jinja2 + vanilla JS/HTMX-style, responsive and dark-mode-friendly.

**Answer:**

## 9. Extra features

- Any needed now: subscription/update checking for AO3 works, in-app stats, export/import library, concurrent download controls, proxy support? IT WOULD BE INTERESTING, NOT NOW

**Default:** none initially; configurable concurrency + rate limit only.

**Answer:**

## 10. Platform target

- Linux only is fine? YES
- Add Docker or a standalone packaged binary later? NOT FOR NOW

**Default:** Linux/macOS via uv, no Docker initially.

**Answer:**

EXTRA:

I would like to the filter the downloaded files in much a similar manner to the online counter-part of AO3
