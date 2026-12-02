#!/usr/bin/env bash
# web-search test — runs bin/web-search against a stub curl (no network) and checks gateway use, the
# Brave default, the token path (stdin only, never argv or output), no SearXNG fallback, and the verdicts.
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
  *"/v1/"*) cat >> "$STUB_LOG.stdin"
    if [ "$STUB_GW" = 200 ]; then printf 'results[1]{title,host,snippet,url}:\n  Gw hit,example.org,snip,https://example.org\n200'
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
check "gateway down: no fallback search" "1" "$(wc -l < "$TMP/log.argv" | tr -d ' ')"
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

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
