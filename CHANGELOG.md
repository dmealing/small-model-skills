# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project aims to follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Removed
- **`web-search` wrapper and skill** — retired with no shim; `search-axi` replaces them. The `WEB_SEARCH_*` config
  keys are no longer read, and `test/web-search-test.sh` is gone. `install.sh` removes the command link and the
  unmodified skill copies an earlier install left; your own files of that name are kept. The `web-search` entries
  below are history.

### Changed
- **`web-search` looks in the offline library first** — a plain search goes to the gateway's `/v1/lookup`, and to
  Brave web when the gateway refuses the lookup (403/404) or the search has an `--arg`. The verdict names the tier
  that answered (`OK RESULTS` web, `OK LOCAL` library). `--brave` searches Brave web directly.

### Fixed
- **`docker-hygiene` no longer reports a broken daemon as CLEAN.** A failing `docker system df` (I/O errors once a
  full host disk stops the Docker Desktop disk image growing, or a slow walk of a large build cache) used to come
  back empty and read as "0B build cache", and failing `images`/`ps`/`volume ls` calls counted as zero. Failed
  checks are now shown with their error, listed under a `WARN INCOMPLETE` verdict, and never counted as zero.
  Build cache falls back to `docker buildx du`. New **host disk** section: Docker.raw allocated size and host free
  space; nearly full host disk → `FAIL HOST_DISK_LOW` (`SMOLS_DOCKER_HOST_LOW_PCT` 90, `SMOLS_DOCKER_HOST_LOW_GB`
  20). Unused (not just dangling) images are reported. `system df`/`buildx du` get their own longer cap
  (`SMOLS_DOCKER_DF_TIMEOUT`, 90 s). Test: `test/docker-hygiene-test.sh`.

### Added
- **`sys-diag` GPU fan speed and power draw/limit** — extends the `nvidia-smi` line in `bin/sys-diag` with
  `fan.speed` (the GPU's commanded fan percentage) and `power.draw` / `power.limit`. Cards without a fan
  report `[N/A]`, which is printed as-is and never fails; fan `0%` adds no verdict (zero-RPM idle is normal,
  and the existing `THERMAL` verdict already covers overheating).
- **`CPU_HOG_EXPECT`** (blank by default) — config key in `~/.config/small-model-skills/config`
  (space-separated process names or command-line substrings) for processes expected to run hot, such as a
  local model server. Matching hot processes appear labelled `expected` in `sys-diag`'s top-CPU table and
  `runaway-hunter`'s runaway-candidates table and never raise `WARN CPU_HOG` or `WARN RUNAWAY`; unexpected
  hot processes alongside them still alert. Shared matcher `smols_cpu_hog_expected` in `bin/lib/common.sh`.
  Test: `test/sys-diag-gpu-and-expect-test.sh`.
- **`web-search` reports local-library answers** — when the gateway cannot send a web search to the web and answers
  HTTP 203 with `web_skipped: true`, the results are printed and the run ends on `OK LOCAL`, naming the reason
  (`offline`, `provider_budget`, `caller_quota`, `rate_limited`), followed by the gateway's note. HTTP 203 now
  counts as an answer, as 200 does (it used to read as a failure). The skill says to tell the user and not to retry
  the web.
- **`web-search --records`, `--court`, `--gov`, `--archive`** — source flags over the gateway's free sources.
  `--records` calls `nara.search`, `loc.search` and `openarch.search` (a Wikidata id list goes to `wikidata.entity`,
  a SPARQL `SELECT` to `wikidata.sparql`); `--court` calls `courtlistener.search`; `--gov` calls `govinfo.search`;
  `--archive <url>` tries `wayback.lookup`, `arquivo.lookup`, then `archivetoday.lookup` and stops at the first copy.
  Each flag reads `GET /v1/endpoints` first and calls, once each, only the endpoints this caller may call and the
  gateway serves (`FAIL NOT_OFFERED` when none is); with no query it lists them. The gateway enforces each
  source's rate and quota limits (HTTP 429, `provider_rate` or `provider_budget`); a throttled or failed source is
  named in the verdict and never retried. A flag with several sources (not `--archive`) calls them concurrently, and
  `web-search` waits 70 s for the slow `loc.search` (25 s for every other call). The skill lists these sources, when
  to use them and their query limits.
- **`web-search endpoints` and `web-search --endpoint <id>`** — `endpoints` lists what this caller may call from
  the gateway's `GET /v1/endpoints`: free or paid per call, whether the results may be stored (terms class A),
  whether the gateway serves it yet, and its route. `--endpoint <id>` calls any gateway endpoint
  (`nara.search` → `/v1/nara/search`) with the query as `q` and `--arg KEY=VALUE` for other parameters. A gateway
  refusal (unknown parameter, endpoint not allowed) now ends on `FAIL REFUSED` with the gateway's reason, and a
  403 no longer blames the token. The skill lists the sources served today and those being added.
- **`SMOLS_GLOBAL_SKILLS`** — config line (or env) naming skills that `install.sh` also installs in
  `~/.claude/skills` under the local skill scope, instead of scrubbing them, e.g. `SMOLS_GLOBAL_SKILLS="web-search"`.
- **`web-search` skill + wrapper** — live web search through a search gateway (`WEB_SEARCH_GATEWAY_URL`), Brave
  web search (`brave/web`); `--news` and `--context` use the gateway's other Brave endpoints. Every Brave query is a paid call;
  there is no SearXNG search and no fallback search outside the gateway. The
  token comes from a secrets runner prefix (`WEB_SEARCH_TOKEN_RUNNER` + `WEB_SEARCH_TOKEN_VAR`) or a command
  (`WEB_SEARCH_TOKEN_CMD`), reaches curl on stdin only, and is never printed. Ends on a verdict (`OK RESULTS`,
  `OK LOCAL`, `FAIL SEARCH_DOWN`, `FAIL NO_GATEWAY`, `FAIL PROBE_FAILED`). Test: `test/web-search-test.sh`.
- **`claude-local` settings overlay** — `install.sh` deep-merges `~/.config/small-model-skills/settings.overlay.json`
  over the `settings.json` it copies into the curated home, then runs an optional `settings.overlay.jq` filter, so
  `claude-local`-only settings (skill overrides, `skillListingBudgetFraction`, dropped hooks) survive a re-install.
  Examples: `settings.overlay.example.json`, `settings.overlay.example.jq`. Test: `test/settings-overlay-test.sh`.
- **`claude-local strata` engine** (alias `flashnext`) — runs Claude Code against a Strata server's
  Anthropic-compatible endpoint. Starts Strata with `STRATA_START_SCRIPT` when it is not answering, gated on
  `MemAvailable >= STRATA_MEM_FLOOR_GIB` (24) and `SwapFree >= STRATA_SWAP_FLOOR_GIB` (12), and waits up to
  `STRATA_START_TIMEOUT` for `/health` to report loaded. `STRATA_CONFIG` + `STRATA_MAX_CONTEXT` (212992) start it
  from a context-enlarged copy of the engine JSON; `CLAUDE_CODE_MAX_CONTEXT_TOKENS` (190000) is capped to 90% of the
  served window. Every engine now gets `CLAUDE_CODE_EFFORT_LEVEL=xhigh` unless already set, and every Claude Code
  model slot (small/fast, haiku/sonnet/opus defaults, subagents) points at the local model. Test:
  `test/claude-local-strata-test.sh`.
- **`claude-local` endpoint engines and aliases** — `LOCAL_ENGINES` + `ENGINE_<name>_*` keys add any other
  Anthropic-compatible local server (URL, health URLs, start command, context/output caps, extra env);
  `LOCAL_MODEL_ALIASES` maps short names to a tag or engine. Ollama gains optional `LOCAL_CC_MAX_CONTEXT`,
  `LOCAL_MAX_OUTPUT_TOKENS` and `LOCAL_SMALL_MODEL`.
- **`sys-diag` expected-workload rule** (off by default) — on a build/CI host, heavy load from the work it is meant
  to run is no longer an alert. New keys `WORKLOAD_ROOTS` (directories) and `WORKLOAD_REGEX` (command-line regex)
  mark a CPU- or memory-heavy process as expected when it, or any ancestor, runs under a root or matches; when
  every heavy process is expected, `HIGH_LOAD`, `CPU_HOG` and swap-in-use `MEMORY_PRESSURE` stay quiet (`CPU_HOG`
  still fires for a hog that is not expected work). `WORKLOAD_CPU_PCT` (50) and `WORKLOAD_MEM_PCT` (5) set what
  counts as heavy. Logic in the new `bin/lib/workload.sh`; the probe prints a `heavy[...]{pid,comm,cpu,mem,class}`
  table when the rule is on.
- **`sys-diag` `ORPHANED_WORK` (WARN)** — an expected heavy process with no live owner: its working directory was
  deleted, or no ancestor matches `WORKLOAD_OWNER_REGEX`, or (when that is blank) it was re-parented to init or a
  systemd manager. Only checked while the expected-workload rule is on. `WORKLOAD_DAEMON_REGEX` names build
  daemons that detach by design (kept-warm compiler/build servers): they count as expected work and are not
  orphans merely for being re-parented.
- **`sys-diag` hard overload (`FAIL OVERLOAD`)**, never excused by expected work: 1-min load above cores ×
  `LOAD_OVERLOAD_FACTOR` (2.5), or above the absolute `LOAD_OVERLOAD_CEILING` instead when set, or available RAM below the
  optional absolute `MEM_AVAIL_FLOOR_KB` (blank by default).
- **`sys-diag` memory floors and `OOM_KILL`**, never excused by expected work and checked before any load
  warning: `FAIL OVERLOAD` when available RAM is at/below `MEM_AVAIL_FLOOR_PCT` (5), `WARN MEMORY_PRESSURE` when free swap is at/below
  `SWAP_FREE_FLOOR_PCT` (10; skipped with no swap) while available RAM is also at/below `SWAP_FLOOR_RAM_PCT` (20),
  so a nearly full swap with ample RAM is not an alert (the swap-in-use rule, `SWAP_WARN_KB`, is gated on the same RAM mark), and `WARN OOM_KILL` when the kernel OOM killer or systemd-oomd
  killed a process (including cgroup-scoped kills) in the last `OOM_WINDOW_MIN` (30) minutes (Linux journal; unknown on macOS). New backend
  helpers `smols_mem_avail_pct`, `smols_swap_free_pct`, `smols_oom_kills_recent`, `smols_procs_snapshot`,
  `smols_proc_cwd`, `smols_proc_args` on Linux and macOS.
- **`smart-health` `SMART_DISTRUST_SENSORS`** (blank by default) — names stuck NVMe temperature sensors as
  `<device>:<n>`. A stuck sensor makes the controller report health FAILED with critical warning 0x02 on a healthy
  drive; for a listed drive the probe now judges temperature on the other sensors and sets FAILED / 0x02 aside only
  while 0x02 is the sole critical bit, the composite is no hotter than the stuck sensor, and every other sensor is
  below `SMART_TEMP_WARN`. The drive row shows `PASSED*` and a `note:` line explains the override.
- **`smart-health` media errors** — `Media and Data Integrity Errors` above 0 is now `FAIL DRIVE_FAILING`
  (previously not read at all), with or without a distrusted sensor.
- **`smon` flip-flop suppression** (off by default) — `SMON_FLAP_SUPPRESS=1` stops re-pushing a WARN class already
  pushed since the probe was last OK, so a probe alternating between two known warnings alerts once per class
  instead of once per flip; a new class, any FAIL (WARN to FAIL pushes at once) and one recovery when the probe
  clears still push. `SMON_TAG_CLASSES` groups TAGs into one class (e.g. `HIGH_LOAD,CPU_HOG`). The per-probe state
  file gains a sixth field (classes reported this episode); five-field files from older versions read as "none".
  Alert titles and the verdict line format are unchanged.
- **`smon` `http-api`: key from an env var, `held` counts as delivered, fallback only on transport errors** —
  `SMON_NOTIFY_API_KEY_ENV` names an environment variable holding the key (tried before
  `SMON_NOTIFY_API_KEY_FILE`; never logged). A 2xx answer with `held: true` is now delivered like
  `delivered`/`deduped`. **Behaviour change:** any other 2xx (e.g. `delivered: false`) no longer triggers
  `SMON_FALLBACK_NOTIFY`; fallback now runs only when the API is unreachable, times out, or answers non-2xx, so a
  successful API call is never doubled by the fallback. `notify_api_delivered` became `notify_api_outcome`
  (delivered | accepted | error). End-to-end coverage in `monitor/test/smon-http-api-test.sh` (fake `curl`).
- Tests: `test/sys-diag-workload-test.sh` (fake OS backend: fleet load, memory floor, OOM, orphans),
  `test/smart-health-sensor-test.sh` (fake `smartctl`: stuck sensor, media errors, other critical bits), and
  flip-flop cases 25-31 in `monitor/test/smon-test.sh`.
- **`ROUTER_CRED_CMD` hook for the SonicWall router module** — when set, the command is run and the admin login
  read from its `user=`/`pass=` output (same format as `ROUTER_CRED_FILE`); on failure, empty or incomplete output
  it falls back to the file, then `ROUTER_CRED_ITEM`/`op-get`, as before. Documented in `config.example` with a
  secrets-CLI example; covered by `test/router-cred-cmd-test.sh`.
- **`smon` `http-api` notify backend** — POSTs `{message, source}` JSON to a generic notify API
  (`SMON_NOTIFY_API_URL`, `SMON_NOTIFY_API_KEY_FILE`, `SMON_NOTIFY_API_SOURCE`) with an `X-API-Key` header taken
  from a 0600 key file (never on argv). Fallback rules are in the `smon` `http-api` entry above;
  `SMON_FALLBACK_NOTIFY` applies to any failed primary backend, not just `ha-push`. Payload shaping, key-file
  parsing and the delivery decision (`notify_api_payload`, `notify_api_key`, `notify_api_outcome`) are unit-tested
  in `monitor/test/smon-notify-payload-test.sh`;
  `monitor/monitor.conf.example` documents the keys.
- **`wan-health` probe** (`bin/wan-health`) — read-only WAN-failover health verdict, the public face of the
  `wan-link-supervisor` (a separate, **private** daemon that holds the firewall write creds and performs the
  actual failover; engine-public / config-private split, like `smon`). The probe only reads the supervisor's
  `status.json` and emits one `smon`-compatible verdict line, absorbing the alerting role of the legacy
  `wan-failover-alert.sh`. Nine verdict tags per the verdict contract (the three failover-failure tags are described below), emitted by a strict priority-ordered,
  first-match-wins decision tree: `OK WAN_PRIMARY` (on primary, healthy), `OK WAN_BACKUP` (on backup, healthy —
  by design / after failover), `WARN WAN_DEGRADED` (active link degraded, the supervisor couldn't sense the
  firewall this cycle, or the active member isn't a recognized link), `WARN WAN_FLAP_SUPPRESSED` (a link is
  under flap-damping suppression), `FAIL WAN_BOTH_DEGRADED` (both links unusable / `BOTH_BAD_HOLD`),
  `FAIL WAN_PROBE_FAILED` (status missing/unreadable/stale, or `jq` not installed — control-plane blind, itself
  alert-worthy). Staleness is measured from the status `ts` field, **not** file mtime (shim fixtures are freshly
  written, so their mtime is always "now"); default max age `WAN_HEALTH_MAX_AGE_S`=30s (~2× the supervisor's
  ~15s cycle; the raw unrounded age is compared so a 30.4s age still trips). Status path via
  `WAN_HEALTH_STATUS` (default `${XDG_STATE_HOME:-$HOME/.local/state}/wanlink/status.json`). Exit 0 when the
  diagnosis ran (a FAIL for a stale/missing status is still a completed diagnosis); exit 1 only if the probe
  itself can't run (`jq` missing). Needs `jq` (already a repo dependency via `bin/ollama-doctor`). Design spec:
  `docs/superpowers/specs/2026-07-18-wan-link-supervisor-design.md`. Shim test: `test/wan-health-test.sh`
  — one fixture per verdict tag plus edge cases (each `both_degraded` disjunct alone, a missing-required-field
  `WAN_PROBE_FAILED`, the false-preserving `jq` regression, invalid JSON, and the `jq`-not-installed exit-1 path),
  driving the real probe through real `jq` against real fixture JSON.
- **`wan-health` failover-failure rules** — three new verdicts, matching the status fields the supervisor now writes
  (`write_failures`, `dry_run`, `links.<name>.unhealthy_cycles_10m` / `min_score_10m`). `FAIL WAN_SWITCH_FAILED`: the
  supervisor's last `WAN_HEALTH_WRITE_FAIL_MAX` (default 3, 0 = off) rank writes in a row failed, so failover is not
  working; ranks just below `WAN_BOTH_DEGRADED`. `WARN WAN_SWITCH_HELD`: the supervisor wants to switch (its intended
  first link differs from the active one) but runs in dry-run (`dry_run`), so nothing moved; dry-run with nothing to
  switch does not warn. `WARN WAN_PRIMARY_UNSTABLE`: on the primary and healthy now, but it scored
  below healthy in >= `WAN_HEALTH_PRIMARY_BAD_CYCLES` (default 3, 0 = off) of the supervisor's cycles in the last 10
  minutes. Fields absent from an older supervisor's `status.json` default to "nothing wrong", so old verdicts are
  unchanged. Tests: `test/wan-health-test.sh` cases 15-17d.
- **Skill install scope (`install.sh --local` / `SMOLS_SKILLS_SCOPE`)** — choose where skills install:
  `global` (default) puts them in `~/.claude/skills` for every Claude Code session (plus a curated cc-home
  view for `claude-local`); `local` installs to cc-home **only**, keeping them out of normal `claude`
  sessions. Selectable via `--global`/`--local` flag, `SMOLS_SKILLS_SCOPE` env var, or an interactive
  prompt (default global); the choice is remembered across re-installs. `./install.sh --help` documents it.
- **`smart-health` probe + `disk-health` skill** — read-only SMART/drive-health monitoring for NVMe
  and SATA drives. Reports NVMe wear (`Percentage Used`), `Available Spare` vs threshold,
  `Critical Warning` flags, temperatures; SATA `Reallocated_Sector_Ct` and `Current_Pending_Sector`.
  Verdict: OK/NOMINAL, WARN/DRIVE_AGING (high wear, low spare, elevated temp), FAIL/DRIVE_FAILING
  (FAILED health, critical warning, pending sectors). Config-tunable thresholds:
  `SMART_NVME_WEAR_WARN`/`_CRIT`, `SMART_SPARE_WARN`, `SMART_TEMP_WARN`, `SMART_DEVICES` (auto-detects
  physical disks via `lsblk` when unset). Needs `smartctl` (smartmontools) + root/sudoers for device
  access; wrapper header documents a read-only NOPASSWD entry; probe degrades to FAIL/PROBE_FAILED
  with fix instructions if access denied. Fills the coverage gap in `sys-diag` (which reads CPU/GPU
  thermals only) for eventual retirement of legacy weekly-health-summary. Wrapper: `bin/smart-health`.
  Skill: `skills/disk-health/SKILL.md`.
- **`smon` capabilities** — four new alert-policy and delivery features, all config-gated and
  off/safe by default:
  - **FAIL re-alert** (`SMON_FAIL_REMIND_SWEEPS`): re-push a still-standing FAIL every N sweeps
    so a missed first notification or persistent failure doesn't fall silent (default 0=off).
  - **Daily digest** (`SMON_DIGEST_HOUR`): once-daily all-probe status summary — the "daily
    all-clear" a transition-only monitor otherwise never sends, tracked via `.digest-sent` marker
    (hour 0-23, blank=off).
  - **Don't-enrich-FAIL** (`SMON_ENRICH_FAIL`, default 0): critical FAIL alerts now ship raw
    verdict prose immediately instead of blocking up to 60s on enrichment model call; WARN is
    still enriched (less urgent).
  - **Fallback notify** (`SMON_FALLBACK_NOTIFY`) + **Matrix backend** (`matrix`, via Matrix
    client-server API): when a primary `ha-push` transport fails (e.g. Home Assistant down — the
    infra smon monitors), try fallback backends on different infra so a real alert still gets out.
    Config: `SMON_MATRIX_URL` (homeserver), `SMON_MATRIX_ROOM` (!room:server),
    `SMON_MATRIX_TOKEN_CMD`. `notify_ha` and `notify_matrix` return transport success/failure.
- **`install.sh` fixes** — now actually installs `monitor/` (copies to `$DATA/monitor` and
  symlinks `smon` onto PATH), switches `bin/modules/monitor` install to rm-then-copy (avoids
  stale files), and prunes dangling wrapper symlinks from prior installs. Previously `smon` was
  never installed via the normal flow.

### Fixed
- **`smon` verdict parser bugs** — two latent bugs in `parse_verdict()` that violated the published verdict
  contract (regression-tested with 2 new test cases, now 36 total): (1) **Digit-tag prose extraction** — the
  prose-stripping sed pattern used tag class `[A-Z_]*` which excluded digits, but the published grammar
  (`docs/verdict-contract.md`) allows digits in tags (`^[A-Z][A-Z0-9_]{1,23}$`). A digit-bearing tag like
  `DISK90` made the strip fail to match and left the entire raw verdict line as the prose (so an alert would
  show `verdict: OK DISK90 — 90% full` instead of `90% full`). Fixed the tag class to `[A-Z][A-Z0-9_]*` so
  digit-bearing tags strip correctly. (2) **Tag grammar enforcement** — tag validation only rejected an empty
  tag or the em-dash separator itself, so any other garbage (lowercase, wrong length) was accepted verbatim
  as the tag. Now enforces the published grammar via `grep -qE '^[A-Z][A-Z0-9_]{1,23}$'` — a tag that violates
  it is treated as a malformed verdict (FAIL/BAD_VERDICT), consistent with how a bad STATUS is already handled.
  The fixes match the identical changes made to the TypeScript smon port to keep the shared behavioral oracle
  aligned.
- **`smon` silent-loss bugs** — three 'you'll never know' failure-class bugs in the alert policy, all
  found by subagent review, confirmed against code and live state, and regression-tested (7 new test cases,
  now 19 total): (1) **WARN tag-change swallow** — drifting WARN/CPU_HOG → WARN/MEMORY_PRESSURE inherited
  the old tag's alerted=1 flag, was treated as 'unchanged' on the next sweep, and never matured/pushed (the
  second condition silently never alerted). Fix: reset alerted on every status-or-tag transition; capture the
  leaving-state's alerted separately (p_alerted_prev) so recovery logic still works. (2) **Quiet-hours dropped
  WARNs** — a suppressed WARN during quiet hours still recorded alerted=1, so an overnight WARN was never
  delivered AND later mis-fired a bogus 'recovered' push for an alert the user never saw. Fix: notify_send
  now returns whether it actually dispatched (0=sent, 1=suppressed); a held alert stays unalerted and retries
  on a later sweep, with its count pinned at the sustain threshold so it fires immediately once out of quiet
  hours rather than restarting the wait. (3) **Missing probe silently skipped** — a missing/non-executable
  probe was logged and returned, contradicting the repo's doctrine that a broken probe is lost visibility and
  itself alert-worthy. Fix: synthesize FAIL PROBE_MISSING and evaluate it like any other failure. Verified
  live: the fixed engine runs clean sweeps, a bogus probe produces a PROBE_MISSING alert, and a drifted
  sys-diag WARN now recovers correctly.
- **`smon` recovery alerts now bypass quiet hours** — recovery pushes (status OK after an alerted condition)
  are now delivered even during quiet hours, along with FAIL (critical) alerts. Only sustained WARNs are
  deferred. Rationale: a recovery closes a known-open loop the user was already alerted about, so delivering
  it at night provides closure rather than adding surprise noise.

### Added
- **`smon` — routine cross-machine system monitor** (`monitor/bin/smon`) built on the verdict contract.
  Runs configured diagnostic probes on a schedule (cron), reads their `verdict:` lines, alerts on meaningful
  state transitions (not every threshold blip). Deterministic core decides whether to alert; an optional
  cheap model (GLM/local/none) only enriches the message and never gates — if the model is down, the raw
  verdict prose ships. Steady state (all OK) makes zero model calls. Alert policy: FAIL → immediate push
  (bypasses quiet hours), WARN → push only after it persists `SMON_WARN_SUSTAIN` consecutive sweeps (default 2,
  rides out blips; deferred by quiet hours and retries on later sweeps), recovery → resolved note (bypasses
  quiet hours), unchanged → silent. Pluggable notify backends (HA mobile push, Uptime Kuma heartbeat, stdout). Every sweep ends with a heartbeat so a dead/frozen host is detectable
  Kuma-side (missing heartbeat). Host-specific config (real hostnames, LAN IPs, tokens, notify targets) belongs
  in a separate private config repo deployed to `~/.config/small-model-skills/monitor.conf` — the engine is
  public and contains zero host specifics. Deliberately transition-only and sustained-WARN to avoid the
  alert-theater fatigue that killed two prior monitors. See `monitor/README.md` and design spec
  `docs/superpowers/specs/2026-07-10-smon-system-monitor-design.md`. Includes a shim-based test suite
  (`monitor/test/smon-test.sh`, 36 cases including 7 regression tests for the silent-loss bugs, 14 for
  smon capabilities, and 2 for verdict parser correctness) covering sustain/dedupe/recovery/quiet-hours/
  missing-verdict/tag-change/deferred-WARN/digit-tag-prose/bad-grammar-tag paths.
- **Verdict contract** — every `bin/*` wrapper now ends on exactly one machine-greppable line via the new
  `smols_verdict` helper: `verdict: <OK|WARN|FAIL> <TAG> — <prose>`. Fixed vocabulary (OK/WARN/FAIL; FAIL also
  covers a probe that couldn't run — `PROBE_FAILED` — or a down daemon), `SCREAMING_SNAKE` tags, verdict
  status independent of exit code. This turns every diagnostic wrapper into a monitoring probe — `smon`
  greps `^verdict:` and alerts on transitions. Documented in `docs/authoring-small-model-skills.md` and
  `docs/verdict-contract.md`.
- Config-tunable verdict thresholds: `DISK_WARN_PCT`/`DISK_CRIT_PCT`, `LOAD_WARN_FACTOR`, `CPU_HOG_PCT`,
  `SWAP_WARN_KB`, `TEMP_WARN_C` (documented in `config.example`). `smols_df_full_pct` helper added to both OS
  backends.
- `sys-diag` now has a **thermal verdict** (`WARN THERMAL` when the hottest CPU/GPU sensor ≥ `TEMP_WARN_C`) —
  previously thermals were only displayed, never judged.

### Fixed
- `docker-hygiene`: every `docker` call is now capped with `smols_timeout` (`SMOLS_DOCKER_TIMEOUT`) so a wedged
  daemon can't hang the report — matching what `disk-report` already did.
- `freeze-forensics`: the config-supplied `FREEZE_REMOTE_LOG_CMD` (executed as code) is now hard-capped at
  10s so an unreachable log host can't hang the probe for the TCP timeout; `config.example` recommends a
  `ConnectTimeout` in the command too.
- `log-triage`: no longer runs the (slow, esp. macOS `log show`) recent-errors query twice — counts the
  already-captured lines instead.
- `net-diag`: reports `skip (dig not installed)` instead of a false `FAIL` when `dig` is absent.

- `model-bench` skill — a repeatable hard-task benchmark + blind, pointwise Gemini LLM-as-judge that scores
  small models against per-task rubrics. First result (2026-07-07): cloud **GLM-5.2 34/36 >
  qwen3-coder-cc ~26 > qwen3-instruct-cc ~24**; the qwens trail mainly on tool selection and restraint,
  not raw reasoning. Use it to pick which model to route agent/review work to and to catch regressions.
  `run-bench.sh` is provider-driven (`ollama:`/`zai:`/`openrouter:` model specs).
- `docs/tuning-local-models.md` — measured tuning guidance (MoE vs dense ~15×, num_ctx, keep-alive, curated
  skills, and AXI output), from real benchmarks on a 12 GB GPU.
- `claude-local` curated-skills mode: points `CLAUDE_CONFIG_DIR` at a config home exposing only these
  skills (not every user skill), for a ~5% context trim + smaller tool surface on small models. Built by
  `install.sh`; opt out with `SMOLS_CURATED_SKILLS=0`.
- Diagnostic skills: `network-triage`, `system-triage`, `disk-report`, `log-triage`.
- Offline-dev skill: `offline-dev` (`offline-prep` pre-flight cache + `offline-doctor`).
- Deterministic, read-only wrappers (`bin/`): `net-diag`, `router-status`, `sys-diag`, `disk-report`,
  `log-triage`, `offline-prep`, `offline-doctor`.
- Authoring standard `docs/authoring-small-model-skills.md`, the `audit-small-model-skills` skill, and the
  `skill-audit` metrics linter.
- Config-driven setup (`config.example` + `~/.config/small-model-skills/config`) and `install.sh`.
- Pluggable router modules (`modules/router/`) with a SonicWall (SonicOS 7) reference implementation.
- Model recipe `models/qwen-coder/` — a Modelfile that raises `qwen3-coder` to `num_ctx 65536` for
  Claude Code (the tested default engine; any comparable ~30B MoE coder works).
- Public-repo leak guard (`.githooks/` pre-commit + pre-push, plus a CI `hygiene` workflow).
- README demo GIF, rendered from real output with no screen recording (`media/build-demo.py`).
- `bin/claude-local` — a single config-driven launcher (`claude-local [<ollama model tag>]`) replacing
  near-duplicate shell functions. The default model lives in `config.example` (`LOCAL_MODEL_DEFAULT`,
  `qwen3-coder-cc`). No short alias for a 70B+ model, on purpose.
- macOS support: `bin/lib/os-macos.sh` (native `sysctl`/`vm_stat`/`route`/`launchctl`/`log show` backend),
  alongside the extracted `bin/lib/os-linux.sh`. `bin/lib/common.sh` now detects the OS once and sources
  the matching backend. `install.sh` detects bare (non-WSL2) Windows and points at WSL2 instead of
  failing deep inside a wrapper.
- AXI ([axi.md](https://axi.md/)) output conventions across all four `bin/*` wrappers: an identity
  header, TOON for list-shaped data, structured `help[]` hints, and meaningful exit codes (`smols_identity`/
  `smols_toon`/`smols_help` in `common.sh`).
- `claude-hooks/session-start-ambient-context.sh` — a Claude Code `SessionStart` hook that surfaces a
  `sys-diag` digest as ambient context for local-model sessions only (checks `ANTHROPIC_BASE_URL`; a
  no-op for normal cloud sessions). The AXI session-hook follow-on from the original cross-platform spec.
- Four diagnostic skills: `ollama-doctor` (local Ollama daemon / models / VRAM-fit / CPU-spill — the
  offline brain), `freeze-forensics` (last-freeze forensics + is the watchdog/mitigations armed;
  Linux-primary, macOS reads panic reports), `runaway-hunter` (aged / zombie / runaway processes →
  propose the kill), `docker-hygiene` (orphan volumes / images / build cache, compose-aware).
- `smols` — an offline CLI catalog of installed skills (`smols` / `smols <name>` / `smols --toon`) so a
  user *or* the local model can discover what's available without a network or digging through code. Reads
  `SKILL.md` frontmatter + the wrappers via a new optional `x-wrappers:` key (added to every skill).
- New cross-platform `smols_*` helpers in `bin/lib/os-{linux,macos}.sh` for the above (`smols_gpu_vram_free`,
  `smols_watchdog_status`, `smols_procs_aged`, boot / MCE / reset-reason readers, …), kept at full parity.
- `file-search` skill + `find-files` wrapper — a read-only search for "find that file / where is X
  configured / which file mentions Y." Searches file **names** (fd → fdfind → find) and **contents**
  (ripgrep → grep) for a literal substring, including gitignored and hidden files (pruning only
  `.git`/`node_modules`/`.cache`), result-capped and time-bounded so a big tree can't hang it. Distinguishes
  a real "no matches" from a time-cutoff. Config `SEARCH_ROOT`/`SEARCH_MAX`/`SEARCH_NAME_TIMEOUT`/
  `SEARCH_CONTENT_TIMEOUT`. Only searches — never opens, edits, or deletes.
- `smols_timeout` / `smols_timeout_warn` / `smols_is_timeout` helpers in `bin/lib/common.sh` — a portable
  wall-clock cap (via `timeout`/`gtimeout`; degrades to uncapped with a one-line stderr note where neither
  exists) so a slow tool (`du` over a huge tree, a wedged mount/daemon) can't hang a wrapper. Exit
  124/137/143 means killed for time.

### Changed
- **Repo-wide mechanical rename** — helper namespace renamed from `sms_` → `smols_` (functions like
  `smols_timeout`, `smols_identity`) and `SMS_` → `SMOLS_` (env/config vars like `SMOLS_OS`, `SMOLS_CONFIG`)
  to match the project name 'smols'. Touches every `bin/` wrapper and both OS backends.
- The model recipe ships `num_ctx 65536`. Claude Code's system prompt + tool/skill defs are ~27–30K tokens,
  so 32K truncates real sessions and a model's native max wastes KV cache; 64K is the measured safe minimum.
- Default local model is now **`qwen3-coder-cc`** — the `num_ctx 65536` build of the well-known, tool-capable
  ~30B MoE coder `qwen3-coder`.

### Fixed
- `bin/lib/os-macos.sh`: `vm_stat` field-position bug (indexing from a fixed column broke once a
  label had more/fewer words than assumed — fixed by indexing from `$(NF-1)`).
- `bin/lib/os-macos.sh`: `du` without `-x` crossed an APFS firmlink from `/` into a real, separate,
  occasionally-stalled SMB mount (`~/Backups`) — the same failure mode as [[nas-backup-lag-pattern]],
  here triggered by `disk-report` instead of a backup job.
- `bin/lib/common.sh`: `ps` rows with multi-word `comm` values (e.g. `"Microsoft Teams Helper
  (Renderer)"`, common on macOS) broke naive whitespace-split column parsing — added `smols_ps_rows`.
- `bin/lib/os-macos.sh`: `launchctl list`'s "failed services" analogue was 100% noise unfiltered —
  every quiet, healthy launchd job reports `-9` (SIGKILL) as normal teardown; only non-`-9`/`-15`
  exits are surfaced now.
- `bin/router-status`, `bin/offline-prep`, `bin/offline-doctor`: still called `smols_head`, which the AXI
  refactor had removed (renamed to `smols_identity`) — every run printed `smols_head: command not found` and
  emitted no identity header. Migrated the three stragglers to `smols_identity`.
- `bin/claude-local`: removed `--dangerously-skip-permissions` from the launched `claude`. It let the local
  model auto-run the state-changing fixes the skills are designed to only *propose*, contradicting the
  read-only-by-default thesis and `SECURITY.md`.
- `bin/lib/os-macos.sh`: `smols_swap_used_kb` printed `v*1024` via awk, which renders GB-scale swap in
  scientific notation (`3040.56M → 3.11353e+06`); `sys-diag`'s integer swap-pressure test then errored and
  silently never fired on macOS. Now `printf "%d"`.
- `bin/offline-doctor`: its internet check called raw `ping -c1 -W1`; on macOS `-W` is milliseconds, so it
  reported "DOWN" even when up. Routed through `smols_ping` (correct per-OS flags) like the other wrappers.
- `bin/claude-local`: a raw model tag (`claude-local qwen3-coder-cc`) was silently ignored — the launcher
  fell back to the default model and leaked the tag into `claude`'s args. Added the raw-tag case (still
  guards flags/empty).
- `install.sh`: the final hint still told users to set up a `freeclaude` launcher; it now points at
  `claude-local`, which the installer itself puts on PATH.
- `disk-report` hit Claude Code's 180s tool timeout with **blank** output on large filesystems — `du -x -d1`
  over a full tree (plus unbounded `du` on hogs like `/var/lib/docker`) walked the whole thing. The `du`
  walks are now time-bounded via `smols_timeout` (`SMOLS_DU_TIMEOUT`=20s for the biggest-dirs walk,
  `SMOLS_DU_HOG_TIMEOUT`=8s per hog) and `docker system df` is capped (`SMOLS_DOCKER_TIMEOUT`=8s); on a timeout
  the report says "too large — timed out" / "PARTIAL" honestly instead of hanging or printing blanks.
  Dropped the redundant `/var/lib/docker` du (`docker system df` already reports it) and added a
  container-json-log hint to the cleanup candidates. A 1.8T-used box went from a 180s timeout with no output
  to ~66s with full biggest-dirs + hogs output.
