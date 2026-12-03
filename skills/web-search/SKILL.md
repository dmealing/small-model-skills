---
name: web-search
description: Searches an offline library and the live web (Brave), and the other sources of the search gateway set in the small-model-skills config — records and library (NARA, Library of Congress, Open Archives, Wikidata), court opinions (CourtListener), US government publications (GovInfo) and web archives (Wayback Machine, Arquivo, archive.today). Use when a task needs current web results, documentation, news, historical or genealogy records, case law, government documents or an archived copy of a page, instead of the built-in WebSearch tool or a hand-built curl to those sites. Read-only.
x-wrappers: [web-search]
---

# Web search

Search through the search gateway with the `web-search` wrapper. It finds the gateway and its token from the
config by itself and never prints the token.

## Rules
- Use the `web-search` wrapper; never hand-build a `curl` to the gateway.
- A plain search looks in the offline library first (the gateway's `/v1/lookup`): the library answers when its
  hits match the question, otherwise the web does. Time-sensitive queries (today, latest, news, prices, versions,
  `--fresh`) go straight to the web. When the gateway refuses the lookup (403/404), the plain search goes to Brave
  web. The verdict names the tier: `OK RESULTS` is the web, `OK LOCAL` is the offline library. Library results may
  be dated: say in the answer that they came from the offline library. `--brave` skips the library and searches Brave
  directly.
- Every Brave search is a paid query. One search per question; refine the query rather than repeating it.
  Never loop searches, on any endpoint.
- `verdict: OK LOCAL` with `web skipped:` means the gateway answered HTTP 203: the web could **not** be searched,
  and the results are from its offline library (Kiwix), a snapshot that may be dated. The verdict gives the reason:
  `offline` (no internet), `provider_budget` (spend cap or provider quota), `caller_quota` (this caller's quota)
  or `rate_limited`; the `note:` line has the detail and the snapshot date. Tell the user all of that. For `offline` or any of the limits,
  do not retry the web, rephrase and search again, loop, or get around it with another web search tool or endpoint.
- Use `--news` for recent events and `--context` when you need page text rather than links.
- For records, court, government or archive questions use the source flags (`--records`, `--court`, `--gov`,
  `--archive`), not Brave and not a direct `curl` to those sites. Each flag calls only the sources this caller may
  call and the gateway serves.
- The records, court, government and archive sources are free, but they have query limits (for example
  CourtListener about 5 a minute and 125 a day, NARA 10,000 a month, the archives one request at a time). The
  gateway is the throttle: it enforces each source's rate and quota limits and refuses before calling the source
  with HTTP 429 and the error code `provider_rate` (rate limit) or `provider_budget` (quota spent).
  `web-search` reports the refusal (`FAIL REFUSED`, or the source named as failed in the verdict of a flag that
  calls several) and never retries. Do not retry or loop either: tell the user the source is throttled.
- Run each source flag once per question. `--records` calls up to 3 sources (`nara.search`, `loc.search`,
  `openarch.search`); `--archive` calls up to 3 (`wayback.lookup`, `arquivo.lookup`, `archivetoday.lookup`) and
  stops at the first one that finds a copy.
- `loc.search` is slow (loc.gov takes 30-40 s): `web-search` waits up to 70 s for it (25 s for everything else),
  and `--records` (like `--court` and `--gov`) runs its sources at the same time, so wait for the call instead of cancelling it.
- Before calling a source by `--endpoint <id>`, check `web-search endpoints`: call only rows with `served: yes`.
  A row with `cost: paid` follows the same one-search-per-question rule as Brave.
- `store: no` means do not save the results anywhere (a file, a database, memory); use them in the answer only.

## Sources
| Flag | Use it for | Endpoints (free unless the listing says paid) |
|---|---|---|
| (none) | general and reference questions: library first, then the web | `/v1/lookup`: `kiwix.search` (free), else `brave.web` (paid per query) |
| `--brave`, `--news`, `--context` | the live web, recent news, page text | `brave.web`, `brave.news`, `brave.context` (paid per query) |
| `--records` | historical, archival and genealogy records, newspapers, people and places | `nara.search` (US National Archives), `loc.search` (Library of Congress), `openarch.search` (Open Archives, Dutch and Belgian civil records); Wikidata ids (`Q42,Q1339`) go to `wikidata.entity`, a SPARQL `SELECT` to `wikidata.sparql` |
| `--court` | US court opinions and case law | `courtlistener.search` |
| `--gov` | US government publications: Federal Register, Congressional bills and reports, CFR | `govinfo.search` |
| `--archive <url>` | an archived copy of a page that moved, changed or vanished | `wayback.lookup`, then `arquivo.lookup`, then `archivetoday.lookup` (stops at the first copy) |

The gateway has more sources than these flags (single records such as `nara.record`, `loc.page`,
`courtlistener.docket`, `govinfo.package`, `wayback.cdx`; Wikipedia; your own projects' internal sources as they are
added). `web-search endpoints` lists them all; call one with `--endpoint <id>`.

## Runbook
1. For records, court, government or archive questions, start at step 5. Otherwise run `web-search "<query>"`.
   Add `--fresh d` (or `w`, `m`, `y`) for recent results, `-n 5` for fewer.
2. Read the `verdict:` line. If it is `verdict: FAIL`, go straight to step 6. If it is `verdict: OK LOCAL`, go to
   step 3. Any other `verdict: OK` means the results above it are usable: go to step 4.
3. `OK LOCAL`: use the library results above it, and start the answer by saying that they come from the offline
   library and may be dated (give the snapshot date if a `note:` line or the results show one).
   - Verdict says `web skipped: <reason>` (HTTP 203): also say that the web was not searched and why. Do not search
     the web again. If the results do not answer the question, say that. Then go to step 8.
   - No `web skipped`: the library answered first. If its results do not answer the question, or it needs current
     facts, and you have not retried yet, retry with `--brave`, then go back to step 2. Otherwise go to step 7.
4. If the results are empty or off-target and you have not retried yet, retry with a better query, or with `--news`
   or `--context`, then go back to step 2. Steps 3 and 4 share one retry; never retry a second time.
5. For records, court, government or archive questions, run `web-search --records "<query>"` (or `--court`,
   `--gov`, `--archive <url>`). Each source's results come under a `== <id>` line; the verdict names the ones that
   answered and the ones that failed. To follow one result up (a docket, a package, one record), run
   `web-search endpoints`, pick the served row, and run `web-search --endpoint <id> --arg id=<id>`.
6. If the verdict is `FAIL NOT_OFFERED`, this caller may not call any source behind that flag (or the gateway does
   not serve it yet): say so; do not fall back to Brave or `curl`. If it is `FAIL REFUSED`, read the gateway's
   reason above it (unknown parameter, endpoint not allowed, `provider_rate`, `provider_budget`) and fix the call once if it is
   your mistake; never retry a throttled source, tell the user it is throttled. If it is `FAIL` otherwise, tell the user that search is unavailable and
   quote the verdict line.
7. To read a result, fetch only the one or two most promising pages (`WebFetch` or `curl`).
8. End the answer with a `Sources:` list of the markdown links you actually used.

## Tools
- `web-search [--brave|--news|--context] [--fresh d|w|m|y] [-n N] "<query>"` — read-only search; plain is library first,
  the others go to the web (paid).
- `web-search --records|--court|--gov "<query>"`, `web-search --archive "<url>"` — the source groups above, free;
  `-n N` caps the results per source. `--fresh` and `--arg` go with `--endpoint` only. With no query, the flag
  lists its endpoints this caller may call.
- `web-search endpoints` — lists the endpoints this caller may use: `cost` (free or paid per call), `store`
  (may the results be kept), `served` (yes, or why not yet) and its gateway route. Costs nothing.
- `web-search --endpoint <id> [-n N] [--arg KEY=VALUE]... ["<query>"]` — calls any gateway endpoint by id
  (`nara.search` goes to `/v1/nara/search`). The query is sent as `q`; `--arg` adds another parameter
  (`--arg id=12345`), and with `--arg` the query may be left out. To search for the word "endpoints" itself,
  run `web-search -- endpoints`.
