---
name: web-search
description: Searches the live web (Brave) and the other sources of the search gateway set in the small-model-skills config. Use when a task needs current web results, documentation or news, instead of the built-in WebSearch tool; run `web-search endpoints` to see which other sources (records, court, government, archives, as they are added) you may call. Read-only.
x-wrappers: [web-search]
---

# Web search

Search through the search gateway with the `web-search` wrapper. It finds the gateway and its token from the
config by itself and never prints the token.

## Rules
- Use the `web-search` wrapper; never hand-build a `curl` to the gateway.
- Every Brave search is a paid query. One search per question; refine the query rather than repeating it.
  Never loop searches, on any endpoint.
- Use `--news` for recent events and `--context` when you need page text rather than links.
- Before calling another source, check `web-search endpoints`: call only rows with `served: yes`. A row with
  `cost: paid` follows the same one-search-per-question rule as Brave.
- `store: no` means do not save the results anywhere (a file, a database, memory); use them in the answer only.

## Sources
- Served today: Brave web, news and LLM context (`--news`, `--context`; paid per query).
- Being added: records and library (NARA, Library of Congress, Open Archives, Wikidata), court (CourtListener),
  government (GovInfo), archives (Wayback Machine, Arquivo, archive.today), and your own projects' internal sources.
  Each one appears in `web-search endpoints` once the gateway serves it; nothing in this skill needs to change.

## Runbook
1. Run `web-search "<query>"`. Add `--fresh d` (or `w`, `m`, `y`) for recent results, `-n 5` for fewer.
2. Read the last line. `verdict: OK` means the results above it are usable.
3. If the results are empty or off-target, run once more with a better query, or with `--news` or `--context`.
4. For records, court, government or archive questions, run `web-search endpoints` (free), pick a served row,
   and run `web-search --endpoint <id> "<query>"`.
5. If the verdict is `FAIL REFUSED`, read the gateway's reason above it (unknown parameter, endpoint not allowed)
   and fix the call once. If it is `FAIL` otherwise, tell the user that search is unavailable and quote the
   verdict line.
6. To read a result, fetch only the one or two most promising pages (`WebFetch` or `curl`).
7. End the answer with a `Sources:` list of the markdown links you actually used.

## Tools
- `web-search [--news|--context] [--fresh d|w|m|y] [-n N] "<query>"` — read-only web search (paid).
- `web-search endpoints` — lists the endpoints this caller may use: `cost` (free or paid per call), `store`
  (may the results be kept), `served` (yes, or why not yet) and its gateway route. Costs nothing.
- `web-search --endpoint <id> [-n N] [--arg KEY=VALUE]... ["<query>"]` — calls any gateway endpoint by id
  (`nara.search` goes to `/v1/nara/search`). The query is sent as `q`; `--arg` adds another parameter
  (`--arg id=12345`), and with `--arg` the query may be left out. To search for the word "endpoints" itself,
  run `web-search -- endpoints`.
