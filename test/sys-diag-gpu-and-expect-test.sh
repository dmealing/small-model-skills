#!/usr/bin/env bash
# sys-diag GPU fan/power + CPU_HOG_EXPECT + runaway-hunter CPU_HOG_EXPECT tests.
# Uses a temp copy of bin/ with a fake OS backend (SMOLS_OS=fake) and stubbed nvidia-smi/sensors/ps,
# so results are deterministic on any host without real GPUs or live load.
set -uo pipefail
REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"

TMP="$(mktemp -d "${DEV_SCRATCH:-${TMPDIR:-/tmp}}/sys-diag-gpu-expect-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
cp -R "$REPO/bin" "$TMP/bin"
FIX="$TMP/fix"; mkdir -p "$FIX" "$TMP/stub"

# Default silent stubs for host thermal tools (individual tests overwrite nvidia-smi).
printf '#!/bin/sh\nexit 1\n' > "$TMP/stub/sensors"
printf '#!/bin/sh\nexit 1\n' > "$TMP/stub/nvidia-smi"
chmod +x "$TMP/stub/sensors" "$TMP/stub/nvidia-smi"

cat > "$TMP/bin/lib/os-fake.sh" <<'EOF'
. "$(dirname "${BASH_SOURCE[0]}")/os-linux.sh"
smols_nproc(){ echo "${FAKE_NPROC:-24}"; }
smols_loadavg(){ echo "${FAKE_LOAD:-1.00}"; }
smols_meminfo(){ echo "Mem: fake"; }
smols_swap_used_kb(){ echo "${FAKE_SWAPUSED_KB:-0}"; }
smols_mem_avail_pct(){ echo "${FAKE_AVAIL:-60}"; }
smols_mem_avail_kb(){ echo "${FAKE_AVAIL_KB-33554432}"; }
smols_swap_free_pct(){ echo "${FAKE_SWAPFREE:-90}"; }
smols_oom_kills_recent(){ echo "${FAKE_OOMS:-0}"; }
smols_procs_snapshot(){ cat "$FAKE_FIX/procs"; }
smols_proc_cwd(){ cat "$FAKE_FIX/$1.cwd" 2>/dev/null; }
smols_proc_args(){ cat "$FAKE_FIX/$1.args" 2>/dev/null; }
smols_top_procs_cpu(){ sort -k3,3nr "$FAKE_FIX/procs" | awk '{c=$5; for(i=6;i<=NF;i++) c=c" "$i; print $1, c, $3, $4}' | head -"${1:-5}"; }
smols_top_procs_mem(){ sort -k4,4nr "$FAKE_FIX/procs" | awk '{c=$5; for(i=6;i<=NF;i++) c=c" "$i; print $1, c, $4, $3}' | head -"${1:-5}"; }
smols_top_cpu_pct(){ sort -k3,3nr "$FAKE_FIX/procs" | awk '{print $3; exit}'; }
smols_procs_aged(){ cat "$FAKE_FIX/aged"; }
EOF

# proc <pid> <ppid> <cpu> <mem> <comm> <cwd> <args>
proc(){ echo "$1 $2 $3 $4 $5" >> "$FIX/procs"; printf '%s' "$6" > "$FIX/$1.cwd"; printf '%s' "$7" > "$FIX/$1.args"; }
# aged <pid> <age_sec> <cpu> <mem> <stat> <comm> <args>
aged(){ echo "$1 $2 $3 $4 $5 $6" >> "$FIX/aged"; printf '%s' "$7" > "$FIX/$1.args"; }

reset_procs(){
  rm -f "$FIX"/*
  : > "$FIX/procs"
  : > "$FIX/aged"
  proc 1 0 0.0 0.1 systemd / "/sbin/init"
  proc 1000 1 0.1 0.1 bash /srv/u "bash"
  aged 1 86400 0.0 0.1 Ss systemd "/sbin/init"
  aged 1000 3600 0.1 0.1 Ss bash "bash"
}

set_nvidia(){
  local query_out="$1" temp_out="$2"
  cat > "$TMP/stub/nvidia-smi" <<EOS
#!/bin/sh
case "\$*" in
  *utilization.gpu*) printf '%s\n' "$query_out" ;;
  *temperature.gpu*) printf '%s\n' "$temp_out" ;;
  *) exit 1 ;;
esac
EOS
  chmod +x "$TMP/stub/nvidia-smi"
}

clear_nvidia(){
  printf '#!/bin/sh\nexit 1\n' > "$TMP/stub/nvidia-smi"
  chmod +x "$TMP/stub/nvidia-smi"
}

run_sys(){ SMOLS_OS=fake SMOLS_CONFIG="${FAKE_CONF:-/dev/null}" FAKE_FIX="$FIX" PATH="$TMP/stub:$PATH" "$TMP/bin/sys-diag" 2>/dev/null; }
run_rh(){ SMOLS_OS=fake SMOLS_CONFIG="${FAKE_CONF:-/dev/null}" FAKE_FIX="$FIX" PATH="$TMP/stub:$PATH" "$TMP/bin/runaway-hunter" 2>/dev/null; }
v(){ printf '%s\n' "$1" | grep '^verdict:'; }

PASS=0; FAIL=0
# Check exact regex helper for exit code check
check_re(){ local desc="$1" exp="$2" act="$3"
  if printf '%s' "$act" | grep -qE -- "$exp"; then echo "  ✓ $desc"; PASS=$((PASS+1))
  else echo "  ✗ $desc — expected /$exp/, got: $act"; FAIL=$((FAIL+1)); fi; }
check(){ local desc="$1" exp="$2" act="$3"
  if printf '%s' "$act" | grep -qF -- "$exp"; then echo "  ✓ $desc"; PASS=$((PASS+1))
  else echo "  ✗ $desc — expected '$exp', got: $act"; FAIL=$((FAIL+1)); fi; }
check_not(){ local desc="$1" unexp="$2" act="$3"
  if printf '%s' "$act" | grep -qF -- "$unexp"; then echo "  ✗ $desc — did not expect '$unexp', got: $act"; FAIL=$((FAIL+1))
  else echo "  ✓ $desc"; PASS=$((PASS+1)); fi; }

echo "=== sys-diag GPU fan.speed and power.draw/power.limit ==="
reset_procs
set_nvidia "12 %, 4096 MiB, 24564 MiB, 48, 35 %, 65.20 W, 450.00 W" "48"
out="$(run_sys)"
check "normal GPU prints util/mem/temp/fan(cmd)/pwr" "util 12 %, mem 4096 MiB / 24564 MiB, 48°C, fan(cmd) 35 %, pwr 65.20 W / 450.00 W" "$out"
check "normal GPU verdict is OK NOMINAL" "verdict: OK NOMINAL" "$(v "$out")"

set_nvidia "0 %, 512 MiB, 16384 MiB, 42, [N/A], 25.00 W, 300.00 W" "42"
out="$(run_sys)"
rc=$?
check "fanless GPU prints [N/A]" "fan(cmd) [N/A], pwr 25.00 W / 300.00 W" "$out"
check_re "fanless GPU exits 0" "^0$" "$rc"
check "fanless GPU stays OK NOMINAL" "verdict: OK NOMINAL" "$(v "$out")"

set_nvidia "0 %, 512 MiB, 24564 MiB, 34, 0 %, 18.50 W, 450.00 W" "34"
out="$(run_sys)"
check "zero-RPM idle GPU prints fan(cmd) 0 %" "fan(cmd) 0 %, pwr 18.50 W / 450.00 W" "$out"
check "zero-RPM idle GPU adds no verdict (OK NOMINAL)" "verdict: OK NOMINAL" "$(v "$out")"

set_nvidia "99 %, 20000 MiB, 24564 MiB, 88, 0 %, 440.00 W, 450.00 W" "88"
out="$(run_sys)"
check "overheating GPU with 0% fan raises existing THERMAL verdict" "verdict: WARN THERMAL — hottest CPU/GPU sensor is 88°C" "$(v "$out")"

set_nvidia "10 %, 1000 MiB, 16384 MiB, [N/A], [N/A], [N/A], [N/A]" "$(printf '[N/A]\n90')"
out="$(run_sys)"
check "multi-GPU ignores [N/A] temp and catches hot second GPU" "verdict: WARN THERMAL — hottest CPU/GPU sensor is 90°C" "$(v "$out")"

clear_nvidia
out="$(run_sys)"
check "failing nvidia-smi never fails sys-diag" "verdict: OK NOMINAL" "$(v "$out")"

echo "=== sys-diag CPU_HOG_EXPECT ==="
reset_procs
proc 3000 1000 245.5 18.2 model-srv /srv/llm "/opt/local-llm/bin/model-srv --port 8080"

out="$(run_sys)"
check "default empty CPU_HOG_EXPECT: raises WARN CPU_HOG as before" "verdict: WARN CPU_HOG — one process is using ~245%" "$(v "$out")"
check "default empty CPU_HOG_EXPECT: standard 4-column procs_cpu header" "procs_cpu[3]{pid,comm,cpu,mem}:" "$out"
check_not "default empty CPU_HOG_EXPECT: no expected label" "expected" "$out"

out="$(CPU_HOG_EXPECT="model-srv" run_sys)"
check "matching by comm: no CPU_HOG (OK NOMINAL)" "verdict: OK NOMINAL" "$(v "$out")"
check "matching by comm: top-CPU header includes note column" "procs_cpu[3]{pid,comm,cpu,mem,note}:" "$out"
check "matching by comm: hot process row labelled expected" "3000,model-srv,245.5,18.2,expected" "$out"

out="$(CPU_HOG_EXPECT="/opt/local-llm/" run_sys)"
check "matching by command substring: no CPU_HOG (OK NOMINAL)" "verdict: OK NOMINAL" "$(v "$out")"
check "matching by command substring: hot process row labelled expected" "3000,model-srv,245.5,18.2,expected" "$out"

out="$(CPU_HOG_EXPECT="unrelated-tool /opt/local-llm/ other-app" run_sys)"
check "space-separated list: matches any token" "verdict: OK NOMINAL" "$(v "$out")"

# Literal substring check: dot must NOT act as regex wildcard
reset_procs
proc 3001 1000 140.0 5.0 runner /srv/u "/srv/Xlocal/share/llm/runner"
out="$(CPU_HOG_EXPECT=".local/share/llm/" run_sys)"
check "dot in token is literal, not regex wildcard" "verdict: WARN CPU_HOG — one process is using ~140%" "$(v "$out")"

# Whitespace-only CPU_HOG_EXPECT behaves like empty
out="$(CPU_HOG_EXPECT="   " run_sys)"
check "whitespace-only CPU_HOG_EXPECT: still raises CPU_HOG" "verdict: WARN CPU_HOG" "$(v "$out")"

# Unexpected hog alongside expected hog still alerts with the unexpected hog's CPU%
reset_procs
proc 3000 1000 245.5 18.2 model-srv /srv/llm "/opt/local-llm/bin/model-srv --port 8080"
proc 3100 1000 112.4 1.0 rogue-job /srv/u "rogue-job --loop"
out="$(CPU_HOG_EXPECT="model-srv" run_sys)"
check "unexpected hog alongside expected: raises CPU_HOG for the unexpected hog" "verdict: WARN CPU_HOG — one process is using ~112%" "$(v "$out")"
check "unexpected hog alongside expected: expected process labelled expected" "3000,model-srv,245.5,18.2,expected" "$out"
check "unexpected hog alongside expected: unexpected process labelled -" "3100,rogue-job,112.4,1.0,-" "$out"

# Unexpected hog ranked below top 5 expected hogs still raises CPU_HOG
reset_procs
proc 3001 1000 260.0 2.0 model-srv /srv/llm "/opt/local-llm/bin/model-srv 1"
proc 3002 1000 250.0 2.0 model-srv /srv/llm "/opt/local-llm/bin/model-srv 2"
proc 3003 1000 240.0 2.0 model-srv /srv/llm "/opt/local-llm/bin/model-srv 3"
proc 3004 1000 230.0 2.0 model-srv /srv/llm "/opt/local-llm/bin/model-srv 4"
proc 3005 1000 220.0 2.0 model-srv /srv/llm "/opt/local-llm/bin/model-srv 5"
proc 3100 1000 98.0  1.0 rogue-job /srv/u   "rogue-job --hidden"
out="$(CPU_HOG_EXPECT="model-srv" run_sys)"
check "unexpected hog outside top 5 expected hogs: still raises CPU_HOG" "verdict: WARN CPU_HOG — one process is using ~98%" "$(v "$out")"

# Loaded from SMOLS_CONFIG file
cat > "$TMP/test.conf" <<'EOF'
CPU_HOG_EXPECT="model-srv"
EOF
reset_procs
proc 3000 1000 245.5 18.2 model-srv /srv/llm "/opt/local-llm/bin/model-srv --port 8080"
out="$(FAKE_CONF="$TMP/test.conf" run_sys)"
check "loaded from SMOLS_CONFIG file: no CPU_HOG" "verdict: OK NOMINAL" "$(v "$out")"
check "loaded from SMOLS_CONFIG file: labelled expected" "3000,model-srv,245.5,18.2,expected" "$out"

# Combined with WORKLOAD_ROOTS: CPU_HOG_EXPECT still exempts a hot process outside WORKLOAD_ROOTS
out="$(WORKLOAD_ROOTS=/work CPU_HOG_EXPECT="model-srv" run_sys)"
check "combined with WORKLOAD_ROOTS: CPU_HOG_EXPECT process outside roots does not raise CPU_HOG" "verdict: OK NOMINAL" "$(v "$out")"
proc 3100 1000 95.0 1.0 rogue-job /srv/u "rogue-job"
out="$(WORKLOAD_ROOTS=/work CPU_HOG_EXPECT="model-srv" run_sys)"
check "combined with WORKLOAD_ROOTS: unexpected hog still raises CPU_HOG" "verdict: WARN CPU_HOG — one process is using ~95%" "$(v "$out")"

# HIGH_LOAD still fires when system-wide load exceeds cores * factor (below overload ceiling)
reset_procs
proc 3000 1000 245.5 18.2 model-srv /srv/llm "/opt/local-llm/bin/model-srv --port 8080"
out="$(CPU_HOG_EXPECT="model-srv" FAKE_LOAD=44 run_sys)"
check "CPU_HOG_EXPECT does not mask system-wide HIGH_LOAD" "verdict: WARN HIGH_LOAD" "$(v "$out")"
out="$(CPU_HOG_EXPECT="model-srv" FAKE_LOAD=94 run_sys)"
check "CPU_HOG_EXPECT does not mask system-wide FAIL OVERLOAD" "verdict: FAIL OVERLOAD" "$(v "$out")"

# Multi-word comm (e.g. macOS) still matches and renders cleanly
reset_procs
proc 3200 1000 150.0 9.0 "Local Model Server" /srv/llm "/opt/local-llm/Local Model Server"
out="$(CPU_HOG_EXPECT="Model" run_sys)"
check "multi-word comm matches CPU_HOG_EXPECT: OK NOMINAL" "verdict: OK NOMINAL" "$(v "$out")"
check "multi-word comm labelled expected in procs_cpu" "3200,Local Model Server,150.0,9.0,expected" "$out"

echo "=== runaway-hunter CPU_HOG_EXPECT ==="
reset_procs
aged 4000 50000 185.0 18.2 Sl model-srv "/opt/local-llm/bin/model-srv --port 8080"

out="$(run_rh)"
check "default empty CPU_HOG_EXPECT: raises WARN RUNAWAY" "verdict: WARN RUNAWAY" "$(v "$out")"
check "default empty CPU_HOG_EXPECT: standard 6-column runaway header" "runaway[1]{pid,comm,cpu,mem,stat,age}:" "$out"

out="$(CPU_HOG_EXPECT="model-srv" run_rh)"
check "runaway-hunter comm match: no RUNAWAY (OK NOMINAL)" "verdict: OK NOMINAL" "$(v "$out")"
check "runaway-hunter comm match: table includes note column" "runaway[1]{pid,comm,cpu,mem,stat,age,note}:" "$out"
check "runaway-hunter comm match: row labelled expected" "4000,model-srv,185%,18%,Sl,13h,expected" "$out"

out="$(CPU_HOG_EXPECT="/opt/local-llm/" run_rh)"
check "runaway-hunter cmdline substring match: no RUNAWAY (OK NOMINAL)" "verdict: OK NOMINAL" "$(v "$out")"
check "runaway-hunter cmdline substring match: row labelled expected" "4000,model-srv,185%,18%,Sl,13h,expected" "$out"

out="$(FAKE_CONF="$TMP/test.conf" run_rh)"
check "runaway-hunter loaded from SMOLS_CONFIG: no RUNAWAY" "verdict: OK NOMINAL" "$(v "$out")"

# Unexpected aged hog alongside expected aged hog still raises RUNAWAY
aged 4100 36000 92.0 1.0 R stuck-job "stuck-job --spin"
out="$(CPU_HOG_EXPECT="model-srv" run_rh)"
check "runaway-hunter unexpected alongside expected: raises WARN RUNAWAY" "verdict: WARN RUNAWAY" "$(v "$out")"
check "runaway-hunter unexpected alongside expected: expected row labelled expected" "4000,model-srv,185%,18%,Sl,13h,expected" "$out"
check "runaway-hunter unexpected alongside expected: unexpected row labelled -" "4100,stuck-job,92%,1%,R,10h,-" "$out"

# Expected process that is wedged (D state) still raises WARN WEDGED
reset_procs
aged 4000 50000 185.0 18.2 D model-srv "/opt/local-llm/bin/model-srv --port 8080"
printf '#!/bin/sh\necho "4000 D"\n' > "$TMP/stub/ps"
chmod +x "$TMP/stub/ps"
out="$(CPU_HOG_EXPECT="model-srv" RUNAWAY_WEDGE_RECHECK=0 run_rh)"
check "runaway-hunter expected process in D state still raises WARN WEDGED" "verdict: WARN WEDGED" "$(v "$out")"

echo
echo "RESULT: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
