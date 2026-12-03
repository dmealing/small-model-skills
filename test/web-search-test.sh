#!/usr/bin/env bash
# web-search test — runs bin/web-search against a stub curl (no network) and checks gateway use, the
# library-first lookup and its Brave fallback, the endpoints listing, the --endpoint pass-through, the --records/--court/--gov/--archive groups, the token path (stdin only, never argv or output), no SearXNG fallback, HTTP 203 local-library answers, and the verdicts.
# Fake values only.
set -uo pipefail
REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
command -v jq >/dev/null 2>&1 || { echo "skip: jq not installed"; exit 0; }
TMP="$(mktemp -d "${DEV_SCRATCH:-${TMPDIR:-/tmp}}/web-search-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"
# Stub curl: logs argv and stdin, then answers per STUB_GW (gateway HTTP code); any other URL is logged as a
# local SearXNG call so the test can prove none is made.
# Stub secrets runner: puts the token in the environment, then runs the command after it.
printf '#!/usr/bin/env bash\nFAKE_TOKEN=fake-run-456 exec "$@"\n' > "$TMP/bin/fake-runner"
printf '#!/usr/bin/env bash\nexit 9\n' > "$TMP/bin/dead-runner"
chmod +x "$TMP/bin/fake-runner" "$TMP/bin/dead-runner"
cat > "$TMP/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_LOG.argv"
url="${*: -1}"
case "$url" in
  *"/v1/endpoints"*) cat >> "$STUB_LOG.stdin"
    if [ "$STUB_GW" = 200 ]; then printf '%s\n200' "${STUB_ENDPOINTS:-{\"caller\":\"agents\",\"endpoints\":[]\}}"
    else printf '\n%s' "$STUB_GW"; fi ;;
  *"/v1/"*) cat >> "$STUB_LOG.stdin"; [ -z "${STUB_SLOW:-}" ] || sleep "$STUB_SLOW"
    if [ -n "${STUB_EMPTY:-}" ] && [[ "$url" == *"$STUB_EMPTY"* ]]; then printf 'q: x\nstatus: ok\nprovider: p\ncost: $0.0000\nresults: "0 results for '"'"'x'"'"' (no capture)"\nbudget: ok\nstore: no\n200'
    elif [ -n "${STUB_NONE:-}" ] && [[ "$url" == *"$STUB_NONE"* ]]; then printf 'q: x\nstatus: ok\nprovider: p\ncost: $0.0000\nbudget: ok\nstore: no\n200'
    elif [ -n "${STUB_429:-}" ] && [[ "$url" == *"$STUB_429"* ]]; then printf 'error:\n  code: provider_rate\n  message: quota reached\n429'
    elif [ -n "${STUB_LOOKUP:-}" ] && [[ "$url" == *"/v1/lookup?"* ]]; then
      if [ "$STUB_LOOKUP" = local ]; then printf 'q: x\nstatus: ok\ntier: local\nanswered_by: kiwix.search\nnote: "weak local result"\nresults[1]{n,title,host,snippet,url}:\n  1,Library hit,library.example,snip,https://library.example\n200'
      elif [ "$STUB_LOOKUP" = web ]; then printf 'q: x\nstatus: ok\ntier: web\nanswered_by: brave.web\nresults[1]{n,title,host,snippet,url}:\n  1,Gw hit,example.org,snip,https://example.org\n200'
      else printf 'error: "forbidden: no lookup here"\n%s' "$STUB_LOOKUP"; fi
    elif [ "$STUB_GW" = 203 ]; then printf 'q: x\nstatus: ok\nprovider: kiwix.search\nresults[1]{n,title,host,snippet,url}:\n  1,Library hit,library.example,snip,https://library.example\n%s203' "${STUB_SKIP-$'web_skipped: true\nreason: offline\nnote: "the web was not searched (no internet); local library snapshot of 2026-01-01"\ntier: local\nanswered_by: kiwix.search\n'}"
    elif [ "$STUB_GW" = 200 ]; then printf 'q: x\nstatus: ok\nprovider: p\ncost: $0.0000\nresults[1]{n,title,host,snippet,url}:\n  1,Gw hit,example.org,snip,https://example.org\nbudget: ok\nstore: no\n200'
    elif [ "$STUB_GW" = 400 ]; then printf 'error:\n  code: invalid_request\n  message: unknown parameter zz\n400'
    elif [ "$STUB_GW" = 403 ]; then printf 'error:\n  code: forbidden\n  message: caller agents may not call nara.search\n403'
    else printf '\n%s' "$STUB_GW"; fi ;;
  *) printf '{"results":[{"title":"Local hit","url":"https://example.net","content":"x"}]}' ;;
esac
STUB
chmod +x "$TMP/bin/curl"
printf '' > "$TMP/config"

run(){ # run <gw-code> <gateway-url> [web-search args...]; prints output, sets RC
  local gw="$1" url="$2"; shift 2; rm -f "$TMP/log".*
  OUT="$(env PATH="$TMP/bin:$PATH" SMOLS_CONFIG="$TMP/config" STUB_LOG="$TMP/log" STUB_GW="$gw" \
    WEB_SEARCH_SEARXNG_URL=http://127.0.0.1:8888 \
    WEB_SEARCH_GATEWAY_URL="$url" WEB_SEARCH_TOKEN_CMD="printf 'fake-tok-123\n'" \
    WEB_SEARCH_TOKEN_RUNNER="${RUNNER:-}" WEB_SEARCH_TOKEN_VAR=FAKE_TOKEN \
    bash "$REPO/bin/web-search" "$@" 2>&1)"; RC=$?; }
verdict(){ printf '%s\n' "$OUT" | grep '^verdict:' | awk '{print $2, $3}'; }
PASS=0; FAIL=0
check(){ if [ "$3" = "$2" ]; then echo "  ✓ $1"; PASS=$((PASS+1)); else echo "  ✗ $1 (want '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }

echo "web-search"
run 200 https://gw.example "rust async"
check "gateway answers: OK RESULTS" "OK RESULTS/0" "$(verdict)/$RC"
check "default is brave/web" "yes" "$(grep -q '/v1/brave/web?q=rust%20async&max_results=8&format=toon' "$TMP/log.argv" && echo yes)"
check "gateway body printed" "yes" "$(grep -q 'Gw hit' <<<"$OUT" && echo yes)"
check "token sent on stdin" "yes" "$(grep -q 'Authorization: Bearer fake-tok-123' "$TMP/log.stdin" && echo yes)"
check "token never in argv" "no" "$(grep -q 'fake-tok-123' "$TMP/log.argv" && echo yes || echo no)"
check "token never in output" "no" "$(grep -q 'fake-tok-123' <<<"$OUT" && echo yes || echo no)"
check "searxng never called" "no" "$(grep -q -i 'searxng\|8888' "$TMP/log.argv" && echo yes || echo no)"

run 200 https://gw.example --brave --fresh w "x"
check "--brave is the default endpoint, with freshness" "yes" "$(grep -q '/v1/brave/web?q=x&max_results=8&format=toon&freshness=pw' "$TMP/log.argv" && echo yes)"
run 200 https://gw.example --fresh m -n 3 "x"
check "--fresh on the default uses freshness" "yes" "$(grep -q '/v1/brave/web?q=x&max_results=3&format=toon&freshness=pm' "$TMP/log.argv" && echo yes)"
run 200 https://gw.example --news "x"
check "--news hits brave/news" "yes" "$(grep -q '/v1/brave/news?' "$TMP/log.argv" && echo yes)"
run 200 https://gw.example --context "x"
check "--context hits brave/context" "yes" "$(grep -q '/v1/brave/context?' "$TMP/log.argv" && echo yes)"

RUNNER=fake-runner run 200 https://gw.example "x"
check "runner mode: OK RESULTS" "OK RESULTS/0" "$(verdict)/$RC"
check "runner mode: runner token sent on stdin" "yes" "$(grep -q 'Authorization: Bearer fake-run-456' "$TMP/log.stdin" && echo yes)"
check "runner mode: token never in argv" "no" "$(grep -q 'fake-run-456' "$TMP/log.argv" && echo yes || echo no)"
RUNNER=dead-runner run 200 https://gw.example "x"
check "dead runner: FAIL SEARCH_DOWN, no fallback" "FAIL SEARCH_DOWN/1" "$(verdict)/$RC"

run 502 https://gw.example "x"
check "gateway down: FAIL SEARCH_DOWN exit 1" "FAIL SEARCH_DOWN/1" "$(verdict)/$RC"
check "gateway down: one search, no fallback search" "1" "$(grep -vc '/v1/endpoints$' "$TMP/log.argv")"
run 401 https://gw.example "x"
check "token refused: named in output" "yes" "$(grep -q 'refused the token (401)' <<<"$OUT" && echo yes)"
run 200 "" "x"
check "no gateway configured: FAIL NO_GATEWAY" "FAIL NO_GATEWAY/1" "$(verdict)/$RC"
check "no gateway configured: nothing called" "no" "$([ -s "$TMP/log.argv" ] && echo yes || echo no)"
run 200 "" -n abc "x"
check "bad -n: usage exit 2" "2" "$RC"
run 200 "" --fresh q "x"
check "bad --fresh: usage exit 2" "2" "$RC"
run 200 ""
check "no query: usage exit 2" "2" "$RC"

echo "web-search 203 (web skipped, local library)"
run 203 https://gw.example "x"
check "203: OK LOCAL exit 0" "OK LOCAL/0" "$(verdict)/$RC"
check "203: results printed" "yes" "$(grep -q 'Library hit' <<<"$OUT" && echo yes)"
check "203: verdict says local, web not searched, why" "yes" "$(grep -q '^verdict: OK LOCAL — local library results, the web was not searched (web skipped: offline)$' <<<"$OUT" && echo yes)"
check "203: gateway's note printed, unquoted" "yes" "$(grep -q '^note: the web was not searched (no internet); local library snapshot of 2026-01-01$' <<<"$OUT" && echo yes)"
check "203: one search, no retry" "1" "$(grep -vc '/v1/endpoints$' "$TMP/log.argv")"
STUB_SKIP=$'web_skipped: true\nreason: caller_quota\n' run 203 https://gw.example "x"
check "203: reason follows the gateway" "yes" "$(grep -q '(web skipped: caller_quota)$' <<<"$OUT" && echo yes)"
STUB_SKIP='' run 203 https://gw.example "x"
check "203 without web_skipped: a plain success" "OK RESULTS/0" "$(verdict)/$RC"

echo "web-search library first (/v1/lookup)"
LIB='{"caller":"agents","endpoints":[{"id":"brave.web","served":true},{"id":"kiwix.search","served":true}]}'
searches(){ grep -o '/v1/[a-z/]*?' "$TMP/log.argv" | tr -d '?' | paste -sd' ' -; }
STUB_ENDPOINTS="$LIB" STUB_LOOKUP=local run 200 https://gw.example "x"
check "plain search goes to lookup" "/v1/lookup" "$(searches)"
check "library tier: OK LOCAL, named" "OK LOCAL/0/yes" "$(verdict)/$RC/$(grep -q '^verdict: OK LOCAL — gateway lookup answered from the local library$' <<<"$OUT" && echo yes)"
check "library tier: results and note printed" "yes/yes" "$(grep -q 'Library hit' <<<"$OUT" && echo yes)/$(grep -q '^note: weak local result$' <<<"$OUT" && echo yes)"
STUB_ENDPOINTS="$LIB" STUB_LOOKUP=web run 200 https://gw.example --fresh w -n 3 "x"
check "web tier: OK RESULTS, named" "yes" "$(grep -q '^verdict: OK RESULTS — gateway lookup answered from the web$' <<<"$OUT" && echo yes)"
check "lookup gets count and freshness" "yes" "$(grep -q '/v1/lookup?q=x&max_results=3&format=toon&freshness=pw$' "$TMP/log.argv" && echo yes)"
STUB_ENDPOINTS="$LIB" run 203 https://gw.example "x"
check "203 from lookup: web skipped" "OK LOCAL/yes" "$(verdict)/$(grep -q '(web skipped: offline)$' <<<"$OUT" && echo yes)"
for code in 403 404; do
  STUB_ENDPOINTS="$LIB" STUB_LOOKUP=$code run 200 https://gw.example "x"
  check "lookup answers $code: brave/web, quietly" "OK RESULTS/0//v1/lookup /v1/brave/web/no" "$(verdict)/$RC/$(searches)/$(grep -q 'no lookup here' <<<"$OUT" && echo yes || echo no)"
done
STUB_ENDPOINTS="$LIB" STUB_LOOKUP=429 run 200 https://gw.example "x"
check "lookup refused for quota: FAIL REFUSED, no second search" "FAIL REFUSED/1//v1/lookup/yes" "$(verdict)/$RC/$(searches)/$(grep -q 'no lookup here' <<<"$OUT" && echo yes)"
STUB_ENDPOINTS="$LIB" STUB_LOOKUP=503 run 200 https://gw.example "x"
check "lookup down: FAIL SEARCH_DOWN, no second search" "FAIL SEARCH_DOWN//v1/lookup" "$(verdict)/$(searches)"
STUB_ENDPOINTS='{"caller":"w","endpoints":[{"id":"brave.web","served":true}]}' run 200 https://gw.example "x"
check "no kiwix.search listed: brave/web" "/v1/brave/web" "$(searches)"
for flag in --web --brave; do
  STUB_ENDPOINTS="$LIB" run 200 https://gw.example $flag "x"
  check "$flag goes straight to brave/web, no listing" "/v1/brave/web/1" "$(searches)/$(wc -l < "$TMP/log.argv" | tr -d ' ')"
done
STUB_ENDPOINTS="$LIB" run 200 https://gw.example --news "x"
check "--news skips lookup" "/v1/brave/news" "$(searches)"
STUB_ENDPOINTS="$LIB" run 200 https://gw.example --arg country=us "x"
check "an --arg lookup does not take: brave/web" "/v1/brave/web" "$(searches)"
STUB_ENDPOINTS="$LIB" STUB_LOOKUP=local run 200 https://gw.example --arg tier=local "x"
check "--arg tier goes to lookup" "yes" "$(grep -q '/v1/lookup?q=x&max_results=8&format=toon&tier=local$' "$TMP/log.argv" && echo yes)"

echo "web-search endpoints"
EPS='{"caller":"agents","endpoints":[
 {"id":"brave.web","served":true,"reason":null,"terms":"C","usd_per_call":0.005},
 {"id":"wiki.page","served":true,"reason":null,"terms":"A","usd_per_call":0},
 {"id":"nara.search","served":false,"reason":"no adapter yet, phase 2","terms":"C","usd_per_call":0}]}'
STUB_ENDPOINTS="$EPS" run 200 https://gw.example endpoints
check "listing: OK ENDPOINTS" "OK ENDPOINTS/0" "$(verdict)/$RC"
check "listing calls GET /v1/endpoints" "yes" "$(grep -q 'https://gw.example/v1/endpoints$' "$TMP/log.argv" && echo yes)"
check "listing: token sent on stdin" "yes" "$(grep -q 'Authorization: Bearer fake-tok-123' "$TMP/log.stdin" && echo yes)"
check "listing names the caller" "yes" "$(grep -q '^caller: agents$' <<<"$OUT" && echo yes)"
check "listing header counts rows" "yes" "$(grep -q '^endpoints\[3\]{id,cost,store,served,route}:$' <<<"$OUT" && echo yes)"
check "paid endpoint marked paid, not stored" "yes" "$(grep -q '^  brave.web,paid [$]0.005/call,no,yes,/v1/brave/web$' <<<"$OUT" && echo yes)"
check "free class A endpoint marked free, stored" "yes" "$(grep -q '^  wiki.page,free,yes,yes,/v1/wiki/page$' <<<"$OUT" && echo yes)"
check "unserved endpoint says why, quoted" "yes" "$(grep -q '^  nara.search,free,no,"no: no adapter yet, phase 2",/v1/nara/search$' <<<"$OUT" && echo yes)"
STUB_ENDPOINTS='{"caller":"nobody","endpoints":[]}' run 200 https://gw.example endpoints
check "empty listing is definitive" "yes" "$(grep -q '^endpoints\[0\]: none' <<<"$OUT" && echo yes)"
STUB_ENDPOINTS='not json' run 200 https://gw.example endpoints
check "non-JSON listing: FAIL SEARCH_DOWN" "FAIL SEARCH_DOWN/1" "$(verdict)/$RC"
run 502 https://gw.example endpoints
check "listing, gateway down: FAIL SEARCH_DOWN" "FAIL SEARCH_DOWN/1" "$(verdict)/$RC"
run 200 https://gw.example -- endpoints
check "'-- endpoints' searches the word" "yes" "$(grep -q '/v1/brave/web?q=endpoints&' "$TMP/log.argv" && echo yes)"
run 200 https://gw.example endpoints list
check "'endpoints' with more words searches" "yes" "$(grep -q '/v1/brave/web?q=endpoints%20list&' "$TMP/log.argv" && echo yes)"

echo "web-search --endpoint"
run 200 https://gw.example --endpoint nara.search "homestead act"
check "--endpoint: OK RESULTS" "OK RESULTS/0" "$(verdict)/$RC"
check "--endpoint maps id to /v1/provider/name, no forced count" "yes" "$(grep -q '/v1/nara/search?q=homestead%20act&format=toon$' "$TMP/log.argv" && echo yes)"
check "--endpoint: token sent on stdin" "yes" "$(grep -q 'Authorization: Bearer fake-tok-123' "$TMP/log.stdin" && echo yes)"
run 200 https://gw.example --endpoint courtlistener.search -n 3 --fresh y "fair use"
check "--endpoint passes -n and --fresh" "yes" "$(grep -q '/v1/courtlistener/search?q=fair%20use&max_results=3&format=toon&freshness=py$' "$TMP/log.argv" && echo yes)"
run 200 https://gw.example --endpoint nara.record --arg id='12 3&x'
check "--arg alone, value encoded" "yes" "$(grep -q '/v1/nara/record?format=toon&id=12%203%26x$' "$TMP/log.argv" && echo yes)"
run 200 https://gw.example --endpoint wayback.cdx.query "x"
check "multi-dot id splits on the first dot" "yes" "$(grep -q '/v1/wayback/cdx.query?q=x&' "$TMP/log.argv" && echo yes)"
run 400 https://gw.example --endpoint nara.search --arg zz=1 "x"
check "--endpoint refused: FAIL REFUSED" "FAIL REFUSED/1" "$(verdict)/$RC"
check "--endpoint refused: gateway's reason shown" "yes" "$(grep -q 'unknown parameter zz' <<<"$OUT" && echo yes)"
run 403 https://gw.example --endpoint nara.search "x"
check "endpoint not allowed: FAIL REFUSED with the reason" "FAIL REFUSED/1/yes" "$(verdict)/$RC/$(grep -q 'may not call nara.search' <<<"$OUT" && echo yes)"
check "endpoint not allowed: no token blame" "no" "$(grep -q 'refused the token' <<<"$OUT" && echo yes || echo no)"
run 200 https://gw.example --endpoint 'Bad/Id' "x"
check "bad --endpoint id: usage exit 2" "2" "$RC"
run 200 https://gw.example --endpoint nara.search --arg novalue "x"
check "bad --arg: usage exit 2" "2" "$RC"
run 200 https://gw.example --endpoint nara.search
check "--endpoint with no query or --arg: usage exit 2" "2" "$RC"

echo "web-search groups"
GRP='{"caller":"agents","endpoints":[
 {"id":"nara.search","served":true,"terms":"C","usd_per_call":0},
 {"id":"loc.search","served":true,"terms":"A","usd_per_call":0},
 {"id":"openarch.search","served":false,"reason":"no adapter yet","terms":"A","usd_per_call":0},
 {"id":"wikidata.entity","served":true,"terms":"A","usd_per_call":0},
 {"id":"wikidata.sparql","served":true,"terms":"A","usd_per_call":0},
 {"id":"courtlistener.search","served":true,"terms":"B","usd_per_call":0},
 {"id":"wayback.lookup","served":true,"terms":"A","usd_per_call":0},
 {"id":"arquivo.lookup","served":true,"terms":"B","usd_per_call":0},
 {"id":"archivetoday.lookup","served":true,"terms":"B","usd_per_call":0}]}'
# Group calls run concurrently, so their log order is not fixed: compare sorted (the archive ladder is
# sequential and its expected strings are already in order).
calls(){ grep -o '/v1/[a-z]*/[a-z]*?[^ ]*' "$TMP/log.argv" | grep -v '^/v1/endpoints' | sed 's/?.*//' | { if grep -q "/v1/wayback/" "$TMP/log.argv"; then cat; else sort; fi; } | paste -sd' ' -; }
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --records "homestead act"
check "--records: OK RESULTS" "OK RESULTS/0" "$(verdict)/$RC"
check "--records reads GET /v1/endpoints first" "yes" "$(head -n1 "$TMP/log.argv" | grep -q '/v1/endpoints$' && echo yes)"
check "--records calls only the served catalogue searches, once each" "/v1/loc/search /v1/nara/search" "$(calls)"
check "--records sends the query as q, no forced count" "yes" "$(grep -q '/v1/loc/search?q=homestead%20act&format=toon$' "$TMP/log.argv" && echo yes)"
check "--records: token sent on stdin for every call" "3" "$(grep -c 'Authorization: Bearer fake-tok-123' "$TMP/log.stdin")"
check "--records labels each block" "yes" "$(grep -q '^== nara.search$' <<<"$OUT" && grep -q '^== loc.search$' <<<"$OUT" && echo yes)"
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --records -n 4 "Q42,Q1339"
check "--records with Wikidata ids goes to wikidata.entity only" "/v1/wikidata/entity" "$(calls)"
check "--records passes -n" "yes" "$(grep -q '/v1/wikidata/entity?q=Q42%2CQ1339&max_results=4&format=toon$' "$TMP/log.argv" && echo yes)"
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --records "SELECT ?dob WHERE { wd:Q42 wdt:P569 ?dob }"
check "--records with SPARQL goes to wikidata.sparql only" "/v1/wikidata/sparql" "$(calls)"
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --records "Base realignment commission records"
check "--records, plain text starting with 'Base', goes to the catalogue searches" "/v1/loc/search /v1/nara/search" "$(calls)"
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --records "Select committee on intelligence"
check "--records, plain text starting with 'Select', goes to the catalogue searches" "/v1/loc/search /v1/nara/search" "$(calls)"
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --records "PREFIX wd: <http://www.wikidata.org/entity/> SELECT ?x WHERE { ?x wdt:P31 wd:Q5 }"
check "--records with PREFIX then SELECT goes to wikidata.sparql only" "/v1/wikidata/sparql" "$(calls)"
STUB_ENDPOINTS="$GRP" STUB_429=nara/search run 200 https://gw.example --records "x"
check "--records, one source throttled: still OK, names it" "OK RESULTS/0/yes" "$(verdict)/$RC/$(grep -q 'failed: nara.search' <<<"$OUT" && echo yes)"
check "--records, throttled: gateway's reason shown, no retry" "yes/1" "$(grep -q 'quota reached' <<<"$OUT" && echo yes)/$(grep -c '/v1/nara/search' "$TMP/log.argv")"
STUB_ENDPOINTS="$GRP" STUB_429=/v1/ run 200 https://gw.example --court "fair use"
check "--court, refused: FAIL REFUSED" "FAIL REFUSED/1" "$(verdict)/$RC"
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --court "fair use"
check "--court calls courtlistener.search" "/v1/courtlistener/search" "$(calls)"
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --gov "tariff refund"
check "--gov not offered: FAIL NOT_OFFERED, nothing searched" "FAIL NOT_OFFERED/1/" "$(verdict)/$RC/$(calls)"
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --archive "example.org/page"
check "--archive stops at the first rung with a copy" "/v1/wayback/lookup" "$(calls)"
check "--archive sends the url, https added" "yes" "$(grep -q '/v1/wayback/lookup?url=https%3A%2F%2Fexample.org%2Fpage&format=toon$' "$TMP/log.argv" && echo yes)"
STUB_ENDPOINTS="$GRP" STUB_EMPTY=wayback run 200 https://gw.example --archive "http://example.org/"
check "--archive goes on when a rung has no copy" "/v1/wayback/lookup /v1/arquivo/lookup" "$(calls)"
STUB_ENDPOINTS="$GRP" STUB_NONE=/v1/ run 200 https://gw.example --archive "example.org"
check "--archive goes on when a rung replies with no results key" "/v1/wayback/lookup /v1/arquivo/lookup /v1/archivetoday/lookup" "$(calls)"
STUB_ENDPOINTS="$GRP" STUB_EMPTY=wayback run 200 https://gw.example --archive "http://example.org/"
check "--archive keeps an http url as given" "yes" "$(grep -q 'url=http%3A%2F%2Fexample.org%2F&' "$TMP/log.argv" && echo yes)"
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --records
check "--records with no query lists its endpoints" "OK ENDPOINTS/0" "$(verdict)/$RC"
check "group listing keeps only the group's rows" "yes/no" "$(grep -q '^endpoints\[5\]' <<<"$OUT" && echo yes)/$(grep -q courtlistener <<<"$OUT" && echo yes || echo no)"
run 000 https://gw.example --endpoint loc.search "x"
check "no answer in time: said plainly, not 'answered 000'" "yes/no" "$(grep -q 'no answer for loc/search within 70s' <<<"$OUT" && echo yes)/$(grep -q 'answered 000' <<<"$OUT" && echo yes || echo no)"
check "loc.search waits 70 s" "yes" "$(grep -q -- '--max-time 70 .*/v1/loc/search' "$TMP/log.argv" && echo yes)"
run 200 https://gw.example "x"
check "brave keeps 25 s" "yes" "$(grep -q -- '--max-time 25 .*/v1/brave/web' "$TMP/log.argv" && echo yes)"
STUB_ENDPOINTS="$GRP" run 200 https://gw.example --records "x"
check "--records: loc 70 s, nara 25 s, endpoints listing 25 s" "yes/yes/yes" "$(grep -q -- '--max-time 70 .*/v1/loc/search' "$TMP/log.argv" && echo yes)/$(grep -q -- '--max-time 25 .*/v1/nara/search' "$TMP/log.argv" && echo yes)/$(grep -q -- '--max-time 25 .*/v1/endpoints' "$TMP/log.argv" && echo yes)"
RUNNER=fake-runner STUB_ENDPOINTS="$GRP" run 200 https://gw.example --endpoint loc.search "x"
check "runner mode: loc.search waits 70 s" "yes" "$(grep -q -- '--max-time 70 .*/v1/loc/search' "$TMP/log.argv" && echo yes)"
# Concurrency: with every source taking 2 s, --records must finish in about 2 s, not the 4 s of two in a row.
s0=$SECONDS; STUB_SLOW=2 STUB_ENDPOINTS="$GRP" run 200 https://gw.example --records "x"; el=$((SECONDS-s0))
check "--records sources run concurrently" "OK RESULTS/yes" "$(verdict)/$([ "$el" -lt 4 ] && echo yes)"
check "--records output stays in source order" "yes" "$(grep '^== ' <<<"$OUT" | paste -sd' ' - | grep -q '^== nara.search == loc.search$' && echo yes)"
# mktemp failure: warn on stderr and fall back to calling the sources one at a time.
DEV_SCRATCH="$TMP/no-such-dir" STUB_ENDPOINTS="$GRP" run 200 https://gw.example --records "x"
check "--records, no temp dir: warns, still answers from every source in order" "OK RESULTS/yes/yes" "$(verdict)/$(grep -q 'cannot create a temp dir' <<<"$OUT" && echo yes)/$(grep '^== ' <<<"$OUT" | paste -sd' ' - | grep -q '^== nara.search == loc.search$' && echo yes)"
# Cleanup: killing web-search mid-run removes its temp dir and stops its curl children.
mkdir -p "$TMP/scratch"; rm -f "$TMP/log".*
env PATH="$TMP/bin:$PATH" SMOLS_CONFIG="$TMP/config" STUB_LOG="$TMP/log" STUB_GW=200 STUB_SLOW=30 STUB_ENDPOINTS="$GRP" \
  DEV_SCRATCH="$TMP/scratch" WEB_SEARCH_GATEWAY_URL=https://gw.example WEB_SEARCH_TOKEN_CMD="printf 'fake-tok-123\n'" \
  WEB_SEARCH_TOKEN_VAR=FAKE_TOKEN bash "$REPO/bin/web-search" --records "x" >/dev/null 2>&1 &
wpid=$!; for _ in $(seq 50); do [ -n "$(ls -A "$TMP/scratch")" ] && break; sleep 0.1; done
had_dir="$([ -n "$(ls -A "$TMP/scratch")" ] && echo yes)"; kill -TERM "$wpid"; wait "$wpid" 2>/dev/null; sleep 0.3
check "killed mid-run: temp dir existed, then is removed, no curl left" "yes/empty/none" "$had_dir/$([ -z "$(ls -A "$TMP/scratch")" ] && echo empty)/$(pgrep -f "$TMP/bin/curl" >/dev/null && echo left || echo none)"
run 502 https://gw.example --court "x"
check "--court, gateway down: FAIL SEARCH_DOWN" "FAIL SEARCH_DOWN/1" "$(verdict)/$RC"
run 200 https://gw.example --court --records "x"
check "two group flags: usage exit 2" "2" "$RC"
run 200 https://gw.example --court --endpoint nara.search "x"
check "group flag with --endpoint: usage exit 2" "2" "$RC"
run 200 https://gw.example --court --fresh w "x"
check "group flag with --fresh: usage exit 2" "2" "$RC"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
