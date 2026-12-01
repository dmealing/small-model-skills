#!/usr/bin/env bash
# smon ha-announce test — drives `smon --test-alert` through a FAKE curl on PATH that plays Home
# Assistant (never a real one). Asserts: the announce service is hit with the entity list and a short
# ASCII message; a failing primary falls back to ha-announce; success does not; missing config skips.
set -uo pipefail
REPO="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
SMON="$REPO/monitor/bin/smon"
TMP="$(mktemp -d /tmp/smon-ha-announce-test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/stub" "$TMP/state"
SINK="$TMP/calls"

cat > "$TMP/stub/curl" <<'STUB'
#!/usr/bin/env bash
url="" data="" auth=""
while [ $# -gt 0 ]; do
  case "$1" in
    -X|-m|-o|-w) shift ;;
    -H) shift; case "$1" in Authorization:*) auth="$1" ;; esac ;;
    --data) shift; data="$1" ;;
    http*) url="$1" ;;
  esac
  shift
done
case "$url" in
  http://probe.invalid/*) echo "PROBE" >> "$FAKE_SINK"; [ "${FAKE_PROBE_DOWN:-0}" = 1 ] && exit 28; exit 0 ;;
  */api/services/assist_satellite/announce) echo "ANNOUNCE $auth $(printf '%s' "$data" | jq -c .)" >> "$FAKE_SINK"; printf '%s' "${FAKE_ANN_CODE:-200}" ;;
  *) echo "OTHER $url" >> "$FAKE_SINK"; printf '%s' "${FAKE_OTHER_CODE:-200}" ;;
esac
STUB
chmod +x "$TMP/stub/curl"

run(){ # <notify> <fallback> <entities> [announce_code] [other_code]; env: SMON_INTERNET_PROBE_URL, FAKE_PROBE_DOWN
  : > "$SINK"; : > "$TMP/smon.log"
  env PATH="$TMP/stub:$PATH" FAKE_SINK="$SINK" FAKE_ANN_CODE="${4:-200}" FAKE_OTHER_CODE="${5:-200}" FAKE_PROBE_DOWN="${FAKE_PROBE_DOWN:-0}" \
    SMOLS_CONFIG=/dev/null SMON_CONFIG=/dev/null SMON_STATE_DIR="$TMP/state" SMON_LOG="$TMP/smon.log" \
    SMON_QUIET_START=0 SMON_QUIET_END=0 SMON_HOST=testhost SMON_BRAIN=none \
    SMON_NOTIFY="$1" SMON_FALLBACK_NOTIFY="$2" \
    SMON_HA_URL="http://ha.invalid:8123/" SMON_HA_TARGET="notify.phone" SMON_HA_TOKEN="ha-tok" \
    SMON_HA_ANNOUNCE_ENTITIES="$3" \
    "$SMON" --test-alert >/dev/null 2>&1
  cat "$SINK"
}

PASS=0; FAIL=0
check(){ if [ "$3" = "$2" ]; then echo "  ✓ $1"; PASS=$((PASS+1)); else echo "  ✗ $1 — expected '$2', got: '$3'"; FAIL=$((FAIL+1)); fi; }
has(){ if grep -q -- "$2" <<<"$3"; then echo "  ✓ $1"; PASS=$((PASS+1)); else echo "  ✗ $1 — no match for '$2' in: $3"; FAIL=$((FAIL+1)); fi; }

echo "=== primary ha-announce: payload ==="
out="$(run ha-announce "" "assist_satellite.one assist_satellite.two")"
has "bearer token sent" 'Bearer ha-tok' "$out"
has "both entities listed" '"entity_id":\["assist_satellite.one","assist_satellite.two"\]' "$out"
has "message is the short title, no emoji" '"message":"testhost: smon test alert"' "$out"
check "no raw body spoken" "0" "$(grep -c 'notify path works' <<<"$out")"
check "single call" "1" "$(wc -l <<<"$out" | tr -d ' ')"

echo "=== message length cap ==="
out="$(env SMON_HA_ANNOUNCE_MAX=9 bash -c "$(declare -f run); SINK='$SINK'; TMP='$TMP'; SMON='$SMON'; run ha-announce '' assist_satellite.one")"
has "cut to 9 chars, trailing space trimmed" '"message":"testhost:"' "$out"

echo "=== fallback: failing primary falls back to announce ==="
out="$(run ha-push ha-announce "assist_satellite.one" 200 500)"
has "primary tried" 'OTHER' "$out"
has "announce used after failure" 'ANNOUNCE' "$out"
echo "=== fallback: healthy primary, no announce ==="
out="$(run ha-push ha-announce "assist_satellite.one" 200 200)"
check "announce not called" "0" "$(grep -c ANNOUNCE <<<"$out")"

echo "=== internet probe ==="
out="$(SMON_INTERNET_PROBE_URL=http://probe.invalid/ FAKE_PROBE_DOWN=1 run ha-push ha-announce "assist_satellite.one" 200 200)"
has "internet down, primary 200: announce used" 'ANNOUNCE' "$out"
out="$(SMON_INTERNET_PROBE_URL=http://probe.invalid/ FAKE_PROBE_DOWN=0 run ha-push ha-announce "assist_satellite.one" 200 200)"
has "internet up: probe ran" 'PROBE' "$out"
check "internet up, primary 200: announce not called" "0" "$(grep -c ANNOUNCE <<<"$out")"
out="$(FAKE_PROBE_DOWN=1 run ha-push ha-announce "assist_satellite.one" 200 200)"
check "probe unset: no probe, no announce" "0" "$(grep -cE 'PROBE|ANNOUNCE' <<<"$out")"

echo "=== failures ==="
out="$(run ha-announce "" "assist_satellite.one" 500)"
has "HTTP failure logged" 'ha-announce FAILED (HTTP 500)' "$(cat "$TMP/smon.log")"
out="$(run ha-announce "" "")"
check "no entities: no call" "" "$out"
has "skip logged" 'ha-announce skipped' "$(cat "$TMP/smon.log")"

echo
echo "RESULT: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
