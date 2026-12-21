# Acceptable Use and Source Terms

AO3Downloader is an **unofficial**, personal-use offline reader for Archive of
Our Own (AO3), FanFiction.Net (FF.net, opt-in), and Wattpad. It is not
affiliated with, endorsed by, or sponsored by AO3, the Organization for
Transformative Works (OTW), FanFiction.Net, or Wattpad. Site names are used
only to refer to the services this tool works with.

This document is a practical summary, **not legal advice**. Site policies can
change, and you are responsible for reading and following the current official
documents before using or publishing this project.

## What AO3's policies say

Official references:

- Terms of Service: <https://archiveofourown.org/tos>
- Content Policy: <https://archiveofourown.org/content>
- Terms of Service FAQ (including bots/scraping and technical integrity):
  <https://archiveofourown.org/tos_faq>
- Downloading Fanworks FAQ:
  <https://archiveofourown.org/faq/downloading-fanworks>
- robots.txt: <https://archiveofourown.org/robots.txt>

Key points relevant to this project:

- AO3's ToS prohibits commercial activity, spam, scraping Content in order to
  commercialize it, interfering with or disrupting AO3, and undermining or
  evading compliance with the ToS through technical means.
- AO3's ToS FAQ says bots or scraping for purposes that do not violate their
  policies are **generally allowed**, but they are forbidden for spam,
  commercial promotion, or other violations — including scraping AO3 to obtain
  material for commercial generative AI, or creating an app that hosts or
  paywalls AO3 content. AO3 reserves the right to use robots.txt or other
  protocols to limit bots, ask operators to stop, and ban bots/programs that
  cause problems.
- AO3's Downloading Fanworks FAQ says downloading works for offline access is
  supported, and scripts/external services may download works; restricted or
  adult works require cookies or session login.

## What FanFiction.Net's policies say (Phase 0 review)

Official references:

- Terms of Service: <https://www.fanfiction.net/tos/>
- robots.txt: <https://www.fanfiction.net/robots.txt>
- Cookies/Privacy policies linked from the FF.net footer:
  <https://www.fanfiction.net/cookies/> and
  <https://www.fanfiction.net/privacy/>

Key points relevant to this project (reviewed for this implementation):

- FF.net's Terms of Service (section 4) prohibit commercial use, distribution of
  content without authorization, accessing content through technology other
  than the Service itself, and using automated systems ("robots", "spiders", or
  "offline readers") that send **more request messages in a period than a human
  could reasonably produce** with a conventional browser. It also prohibits
  harvesting personally identifiable information (such as account names) and
  soliciting users commercially.
- FF.net's robots.txt (served via Cloudflare) sets `Allow: /` for general
  clients with a `crawl-delay: 5`, and disallows paths such as `/secure/`,
  `/rs/`, `/ru/`, `/eye/`, `/m/`, and `/*.php`. It also declares content signals
  `search=yes, ai-train=no, use=reference` and disallows AI training crawlers.
- Some FF.net pages have historically used Cloudflare/anti-bot challenges and
  public works may be behind login/age gates depending on rating/settings.
  This app does **not** solve CAPTCHAs, rotate proxies, use stealth browser
  automation, or bypass challenges/logins/access controls.

**Compliance decision for this implementation:** FanFiction.Net support is
**opt-in** (`FFN_ENABLED=true`) and disabled by default. It uses its own
conservative rate limiter (default **5 seconds** between requests, matching
FF.net's `crawl-delay`, minimum 1 second), only public pages, and stops with a
clear error if FF.net serves an anti-bot challenge, 403, 429, login/age gate,
or other block. Multi-chapter stories are fetched one chapter page per request,
so they are intentionally slow. No FF.net account login/cookie support is
provided.

## Wattpad notes

Wattpad support uses only Wattpad's public web/API responses for stories and
chapters that the user explicitly requests. It has its own conservative rate
limiter (default 5 seconds, minimum 1 second), retries/backoff, retry caps, and
stops with a clear error on challenges, HTTP blocks, or rate limits. It does
not support account login, private stories, paywalled/paid content, or bypassing
age/access controls, CAPTCHAs, or anti-bot protections. Review Wattpad's
current Terms of Service and robots policies before use; you can disable the
source by setting `WATTPAD_ENABLED=false` and restarting the server. Downloaded
stories keep only public cover/inline image URLs in the assembled HTML, and the
reader/EPUB fetch those images best-effort with the same bounded, polite
behavior.

## Intended use of this project

This project is meant for **one person downloading works for their own offline
reading on their own machine**, through site web interfaces/URLs they are
already allowed to access.

**Please do:**

- Keep it private and local (localhost, your LAN, or your own Tailscale
  network). It has no app-level authentication; do not expose it to the public
  internet.
- Use conservative request spacing **per site**. The default is one request
  every 5 seconds per source, with retries/backoff on 429/503 and a minimum
  editable spacing of 1 second. Leave it at the default unless you know what
  you are doing.
- For AO3, log in with your own account or your own session cookie if you need
  restricted works. Do not share cookies or credentials.
- For FF.net, enable `FFN_ENABLED=true` only if you understand the site terms
  and intend low-volume personal use; keep the default 5-second spacing. For
  Wattpad, keep the default 5-second spacing and disable it with
  `WATTPAD_ENABLED=false` if you do not want the source available.
- Stop using the tool (or reduce load/disable bulk jobs) if a site rate-limits,
  blocks, or asks you to stop.
- Respect authors and copyright. Downloaded works are for your personal
  offline reading; authors retain their rights, and their wishes and local law
  apply.

**Please do not:**

- Host, publish, mirror, redistribute, sell, paywall, or publicly serve
  downloaded works; do not use this app to build a public reader or
  content-hosting service.
- Use it for commercial activity, advertising, spam, or commercial promotion.
- Scrape content with it to build datasets or training material for commercial
  generative AI (both sites explicitly restrict this).
- Bypass logins, paywalls, CAPTCHAs, age gates, explicit blocks, or access
  controls; do not add proxy rotation or other evasion techniques.
- Run it as a crawler/indexer, deploy it publicly, or point it at either site
  at aggressive rates.

## Implementation notes

- The app fetches only pages/searches/downloads you explicitly request; it does
  not crawl sites or prefetch unrelated works.
- Each source has its **own** HTTP session, cookies, rate limiter, and worker
  pool, with retry and exponential backoff. Large bulk downloads are split into
  small background jobs and run slowly by design; users can cancel them at any
  time.
- `curl_cffi` is used for HTTP/2/TLS compatibility with the sites' web
  frontends (and Wattpad's public API/CDN). Requests still send an identifying
  User-Agent configured in settings by default (`... AO3Downloader/0.1 (+repo URL)`). The clients do not
  solve challenges, rotate proxies, or bypass authentication; when a site
  returns 429, 503, login pages, anti-bot challenges, or errors, the app retries
  modestly and/or reports the failure.
- FanFiction.Net downloads have no official combined download link: the app
  fetches the story page and each public chapter page with the same polite
  spacing, then assembles one local HTML file for the reader/EPUB conversion.
  It never accesses robots-disallowed paths and does not support FF.net login,
  mature/login-only works, or challenge bypass.
- Wattpad downloads preserve public cover/inline image URLs in the assembled
  story HTML; the reader image proxy and EPUB conversion fetch them
  best-effort (bounded per work) using the same User-Agent/network behavior.
- The repository contains no downloaded works, no user cookies, and no
  credentials. Downloaded files, the SQLite database, and AO3 session cookies
  stay in your local data directory (`~/.local/share/ao3downloader` by default)
  and are git-ignored. Do not commit your data directory or cookies.

## Security and privacy

- Session cookies are stored in the local SQLite database unencrypted. Protect
  that file as you would protect your browser cookies, and use **Log out** to
  clear the stored session. FF.net sessions are not stored because FF.net login
  is not supported.
- The web UI has no login. Keep `AO3_HOST=127.0.0.1` if you do not need LAN or
  Tailscale access, and never expose it to the public internet.

## No warranty

This software is provided under the MIT License, without warranty of any kind.
The authors are not responsible for how you use it or for any consequences of
downloading, storing, or sharing content. If you are unsure whether a use is
permitted, check the official policies and/or applicable law first.
