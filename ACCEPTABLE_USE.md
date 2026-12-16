# Acceptable Use and AO3 Terms of Service

AO3Downloader is an **unofficial**, personal-use client for Archive of Our Own
(AO3). It is not affiliated with, endorsed by, or sponsored by AO3 or the
Organization for Transformative Works (OTW). "AO3" and "Archive of Our Own" are
used only to refer to the service this tool works with.

This document is a practical summary, **not legal advice**. AO3's policies can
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

## Intended use of this project

This project is meant for **one person downloading works for their own offline
reading on their own machine**, through the AO3 web interface/URLs they are
already allowed to access.

**Please do:**

- Keep it private and local (localhost, your LAN, or your own Tailscale
  network). It has no app-level authentication; do not expose it to the public
  internet.
- Use conservative request spacing. The default is one AO3 request every 5
  seconds, with retries/backoff on 429/503 and a minimum editable spacing of
  1 second. Leave it at the default unless you know what you are doing.
- Log in with your own AO3 account or your own session cookie if you need
  restricted works. Do not share cookies or credentials.
- Stop using the tool (or reduce load/disable bulk jobs) if AO3 rate-limits,
  blocks, or asks you to stop.
- Respect authors and copyright. Downloaded works are for your personal
  offline reading; authors retain their rights, and their wishes and local law
  apply.

**Please do not:**

- Host, publish, mirror, redistribute, sell, paywall, or publicly serve
  downloaded works; do not use this app to build a public AO3 reader or
  content-hosting service.
- Use it for commercial activity, advertising, spam, or commercial promotion.
- Scrape AO3 with it to build datasets or training material for commercial
  generative AI.
- Bypass logins, paywalls, CAPTCHAs, explicit blocks, or access controls; do
  not add proxy rotation or other evasion techniques.
- Run it as a crawler/indexer, deploy it publicly, or point it at AO3 at
  aggressive rates.

## Implementation notes

- The app fetches only pages/searches/downloads you explicitly request; it
  does not crawl AO3 or prefetch unrelated works.
- AO3 requests share a global rate limiter with retry and exponential backoff.
  Large bulk downloads are split into small background jobs and run slowly by
  design; users can cancel them at any time.
- `curl_cffi` is used for HTTP/2/TLS compatibility with AO3's web frontend.
  Requests still send an identifying User-Agent configured in settings by
  default (`... AO3Downloader/0.1 (+repo URL)`). The client does not solve
  challenges, rotate proxies, or bypass authentication; when AO3 returns 429,
  503, login pages, or errors, the app retries modestly and/or reports the
  failure.
- The repository contains no AO3 works, no user cookies, and no credentials.
  Downloaded files, the SQLite database, and AO3 session cookies stay in your
  local data directory (`~/.local/share/ao3downloader` by default) and are
  git-ignored. Do not commit your data directory or cookies.

## Security and privacy

- Session cookies are stored in the local SQLite database unencrypted. Protect
  that file as you would protect your browser cookies, and use **Log out** to
  clear the stored session.
- The web UI has no login. Keep `AO3_HOST=127.0.0.1` if you do not need LAN or
  Tailscale access, and never expose it to the public internet.

## No warranty

This software is provided under the MIT License, without warranty of any kind.
The authors are not responsible for how you use it or for any consequences of
downloading, storing, or sharing content. If you are unsure whether a use is
permitted, check AO3's official policies and/or applicable law first.
