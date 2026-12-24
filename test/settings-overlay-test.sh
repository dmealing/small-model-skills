#!/usr/bin/env bash
# install.sh settings-overlay test — runs install.sh against a throwaway HOME (under $DEV_SCRATCH when set)
# and checks that the overlay in ~/.config/small-model-skills is merged over the copied settings.json, and that
# SMOLS_GLOBAL_SKILLS keeps the listed skills in ~/.claude/skills under the local scope.
# Never touches the real ~/.claude or cc-home. Needs jq.
set -uo pipefail
REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
command -v jq >/dev/null 2>&1 || { echo "skip: jq not installed"; exit 0; }
TMP="$(mktemp -d "${DEV_SCRATCH:-${TMPDIR:-/tmp}}/settings-overlay-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
H="$TMP/home"; CFGD="$H/.config/small-model-skills"; S="$CFGD/cc-home/settings.json"
mkdir -p "$H/.claude" "$CFGD"
cat > "$H/.claude/settings.json" <<'JSON'
{"model":"opus","skillOverrides":{"keep-me":"off"},"env":{"A":"1"},
 "hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"keep-hook"},{"type":"command","command":"drop-hook"}]},
                          {"hooks":[{"type":"command","command":"drop-hook --only"}]}]}}
JSON
install(){ env -i PATH="$PATH" HOME="$H" XDG_DATA_HOME="$H/.local/share" SMOLS_BINDIR="$H/bin" \
  bash "$REPO/install.sh" --local </dev/null >"$TMP/out" 2>&1; }

PASS=0; FAIL=0
check(){ # desc, expected, actual
  if [ "$3" = "$2" ]; then echo "  ✓ $1"; PASS=$((PASS+1)); else echo "  ✗ $1 (want '$2', got '$3')"; FAIL=$((FAIL+1)); fi
}

echo "install.sh settings overlay"
install
check "no overlay: plain copy" "$(jq -S . "$H/.claude/settings.json")" "$(jq -S . "$S")"
check "disk-report skill installed in cc-home" "yes" "$([ -f "$CFGD/cc-home/skills/disk-report/SKILL.md" ] && echo yes)"
check "local scope: disk-report kept out of ~/.claude/skills" "no" "$([ -e "$H/.claude/skills/disk-report" ] && echo yes || echo no)"
echo 'SMOLS_GLOBAL_SKILLS="disk-report"   # all sessions' >> "$CFGD/config"
install
check "SMOLS_GLOBAL_SKILLS: real copy in ~/.claude/skills" "yes" "$([ -f "$H/.claude/skills/disk-report/SKILL.md" ] && [ ! -L "$H/.claude/skills/disk-report" ] && echo yes)"
check "SMOLS_GLOBAL_SKILLS: cc-home symlinks to it" "$H/.claude/skills/disk-report" "$(readlink "$CFGD/cc-home/skills/disk-report")"
check "SMOLS_GLOBAL_SKILLS: other skills stay local" "no" "$([ -e "$H/.claude/skills/file-search" ] && echo yes || echo no)"
check "SMOLS_GLOBAL_SKILLS: scope stays local" "local" "$(cat "$CFGD/cc-home/.skills-scope")"
sed -i '/^SMOLS_GLOBAL_SKILLS=/d' "$CFGD/config"
install
check "SMOLS_GLOBAL_SKILLS removed: scrubbed again" "no/yes" "$([ -e "$H/.claude/skills/disk-report" ] && echo yes || echo no)/$([ -d "$CFGD/cc-home/skills/disk-report" ] && [ ! -L "$CFGD/cc-home/skills/disk-report" ] && echo yes)"

cp "$REPO/settings.overlay.example.json" "$CFGD/settings.overlay.json"
jq '. + {model: null, env: {B: "2"}}' "$CFGD/settings.overlay.json" > "$TMP/ov" && mv "$TMP/ov" "$CFGD/settings.overlay.json"
sed 's/example-tool-a|example-tool-b/drop-hook/' "$REPO/settings.overlay.example.jq" > "$CFGD/settings.overlay.jq"
install
check "objects merge key by key" "off/off" "$(jq -r '"\(.skillOverrides["keep-me"])/\(.skillOverrides.dataviz)"' "$S")"
check "scalar set" "0.03" "$(jq -r .skillListingBudgetFraction "$S")"
check "null removes key" "absent" "$(jq -r 'if has("model") then "present" else "absent" end' "$S")"
check "nested object merges" "1/2" "$(jq -r '"\(.env.A)/\(.env.B)"' "$S")"
check "jq filter drops hooks and empty groups" '["keep-hook"]' "$(jq -c '[.hooks.SessionStart[].hooks[].command]' "$S")"
check "settings stay mode 600" "600" "$(stat -c %a "$S" 2>/dev/null || stat -f %Lp "$S")"
check "source settings untouched" "drop-hook" "$(jq -r '.hooks.SessionStart[0].hooks[1].command' "$H/.claude/settings.json")"
first="$(jq -S . "$S")"; install
check "re-run is idempotent" "$first" "$(jq -S . "$S")"

printf '{"broken":' > "$CFGD/settings.overlay.json"
install
check "bad overlay warns" "yes" "$(grep -q 'settings overlay failed' "$TMP/out" && echo yes)"
check "bad overlay leaves the plain copy" "$(jq -S . "$H/.claude/settings.json")" "$(jq -S . "$S")"
check "no temp files left" "0" "$(find "$CFGD/cc-home" -maxdepth 1 -name '.settings.json.*' | wc -l | tr -d ' ')"

# upgrade from an install that had the retired web-search wrapper and skill
DATA="$H/.local/share/small-model-skills"; G="$H/.claude/skills/web-search"; C="$CFGD/cc-home/skills/web-search"
present(){ [ -e "$1" ] || [ -L "$1" ] && echo yes || echo no; }
mkdir -p "$DATA/bin" "$H/.claude/skills"
: > "$DATA/bin/web-search"; ln -sf "$DATA/bin/web-search" "$H/bin/web-search"
ln -sfn "$REPO/skills/web-search" "$G"; ln -sfn "$G" "$C"
install
check "upgrade: stale web-search wrapper link removed" "no" "$(present "$H/bin/web-search")"
check "upgrade: stale web-search skill links removed" "no/no" "$(present "$G")/$(present "$C")"
# the oldest and newest shipped copies are recognised from history when this checkout has it
for rev in dd3df99 4929f03; do
  git -C "$REPO" cat-file -e "$rev:skills/web-search/SKILL.md" 2>/dev/null || continue
  mkdir -p "$G" "$C"
  git -C "$REPO" show "$rev:skills/web-search/SKILL.md" > "$G/SKILL.md"; cp "$G/SKILL.md" "$C/SKILL.md"
  install
  check "upgrade: skill copy shipped at $rev removed" "no/no" "$(present "$G")/$(present "$C")"
done
mkdir -p "$G"; echo 'my own skill' > "$G/SKILL.md"
echo 'my own script' > "$TMP/mine"; ln -sfn "$TMP/mine" "$H/bin/web-search"
install
check "upgrade: a user's own web-search skill and command are kept" "yes/yes" "$(present "$G/SKILL.md")/$(present "$H/bin/web-search")"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
