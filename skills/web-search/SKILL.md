---
name: web-search
description: Searches the live web (Brave) through the search gateway set in the small-model-skills config. Use when a task needs current web results, documentation or news, instead of the built-in WebSearch tool. Read-only.
x-wrappers: [web-search]
---

# Web search

Search the web with the `web-search` wrapper. It finds the gateway and its token from the config by
itself and never prints the token.

## Rules
- Use the `web-search` wrapper; never hand-build a `curl` to the gateway.
- Every search is a paid Brave query. One search per question; refine the query rather than repeating it.
  Never loop searches.
- Use `--news` for recent events and `--context` when you need page text rather than links.

## Runbook
1. Run `web-search "<query>"`. Add `--fresh d` (or `w`, `m`, `y`) for recent results, `-n 5` for fewer.
2. Read the last line. `verdict: OK` means the results above it are usable.
3. If the results are empty or off-target, run once more with a better query, or with `--news` or `--context`.
4. If the verdict is `FAIL`, tell the user that search is unavailable and quote the verdict line.
5. To read a result, fetch only the one or two most promising pages (`WebFetch` or `curl`).
6. End the answer with a `Sources:` list of the markdown links you actually used.

## Tools
- `web-search [--news|--context] [--fresh d|w|m|y] [-n N] "<query>"` — read-only web search.
