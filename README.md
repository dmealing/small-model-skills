# small-model-skills

[![Project Status: WIP](https://www.repostatus.org/badges/latest/wip.svg)](https://www.repostatus.org/#wip)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**Claude Code Agent Skills + shell tools built for _small local models_ — the ones you run when you
can't (or won't) run a frontier or 70B model.** Diagnostics and offline-dev help for a Linux
workstation, driven by a ~7–30B model on a consumer GPU or CPU, fully offline.

![small-model-skills — a small local model, offline, checking the firewall's WAN/failover then diagnosing why the box is slow](media/demo.gif)

<sub>Real capture, one offline session: a small local model (`qwen3-coder-cc`) answers two questions — first reading the SonicWall's WAN links + failover over SNMP + REST (`router-status`), then finding why the box is slow (`sys-diag`). The wrapper tables/verdicts and the model's replies are all verbatim. Rendered with `python3 media/build-demo.py` (Pillow, no screen recording).</sub>

## Why this exists

Most Agent Skills and agentic tooling quietly assume a frontier model (Claude/GPT-class), or at least a
70B on a big GPU. The moment you can't run that — a modest GPU, CPU-only, offline/air-gapped, or
privacy/cost limits — that tooling degrades badly: context overflows, the model can't follow the
instructions, and it can't make the tool calls reliably.

This library goes the other way: skills authored **from the constraint down**, so a small local model
can do genuinely useful work. Every skill follows one rule — **the scripts do the work; the model just
orchestrates and explains** — and everything is read-only by default, proposing fixes for a human to run.
It competes with **your ad-hoc prompts and glue scripts**, not with your inference stack.

## Who it's for

You drive a **local model, offline**, and want it to do reliable local ops. That's the through-line —
model *size* is secondary:

- A consumer GPU with **limited VRAM** — 8–16 GB, where a 70B simply won't fit — or CPU-only. The rest of
  the box can be powerful; **VRAM is the ceiling.** (Models via Ollama / llama.cpp.)
- Offline or air-gapped — a plane, an ISP outage, a locked-down network.
- Privacy, cost, or data-residency rules out hosted frontier APIs.

Small models are the **design floor** — the hardest case, and what everything here is hardened for. A
larger local model (say a 70B, offline) benefits from the exact same things — deterministic wrappers that
own the *how*, your local facts baked into config, read-only safety — it just has more headroom.

**Is this for you? (30-second test):** yes, if you're driving a **local** model and need it useful
**without a network**. If you have a capable model *and* an internet connection, a general agent that can
browse and improvise will do more.

## Platform support

Tested on **Linux** and **macOS** (native — `sysctl`/`vm_stat`/`route`/`launchctl`/`log show`, no
Linux tools required). **Windows** means **WSL2**, not a native PowerShell port — `install.sh` detects
WSL2 and runs the Linux backend unmodified; on bare (non-WSL2) Windows it prints a message pointing at
WSL2 setup instead of failing deep inside a wrapper. See
[`docs/superpowers/specs/2026-07-06-cross-platform-axi-design.md`](docs/superpowers/specs/2026-07-06-cross-platform-axi-design.md)
and [`DESIGN.md`](DESIGN.md#platform-support--axi-conventions) for the full design and the real
portability bugs the macOS port surfaced along the way.

## What it's NOT (and honest limits)

- **Not a substitute for a general agent framework — when you have a capable model _and_ a network.** Then
  browsing + improvising win. These skills earn their keep **offline/local**, where even a big model lacks
  your local facts and the web. (Model *size* isn't the line; the network + a capable model is.)
- **Not a model runner.** It doesn't serve, quantize, or host models — bring your own via Ollama (see
  [Setup](#setup)).
- **Not magic.** Skills raise the ceiling on what a small model does *reliably*; they don't make a 7B
  equal a 70B. Think limp-home mode — real value offline or constrained, not a daily driver for big work.
- **Auto-triggering is unreliable at this size.** A ~7–30B model often won't pick the right skill from a
  vague prompt on its own — so **name the skill** ("use system-triage…") or **run the wrapper directly**
  (`sys-diag`). Both always work.

## What's included

**Diagnostics** (read-only triage; each is a wrapper script + a short SKILL.md runbook):
| Skill | Answers |
|---|---|
| `network-triage` | internet down? ISP vs DNS vs LAN vs failover (SNMP + optional router module) |
| `system-triage` | why is my computer slow? (CPU / load / memory / top hogs / thermal) |
| `disk-report` | why is my disk full? (biggest dirs/files, caches, docker, logs) |
| `disk-health` | is a drive failing or wearing out? NVMe wear/spare/critical warnings, SATA reallocated/pending sectors, temps |
| `log-triage` | what service is broken / what's erroring? (failed units, recent errors) |
| `ollama-doctor` | is my local model OK? daemon / models / loaded / **VRAM fit** or CPU-spill — the offline brain |
| `freeze-forensics` | why did it freeze? last-boot crash trail + is the **watchdog actually armed** (Linux) |
| `runaway-hunter` | what's pegged the CPU for hours? aged / zombie / runaway processes → propose the kill |
| `docker-hygiene` | Docker eating disk? orphan volumes / images / build cache, compose-aware |

**Monitor** (orchestrator; turns probes into a recurring cross-machine monitor):
| Tool | Does |
|---|---|
| `smon` | routine system monitor — runs each configured probe on a schedule, reads its verdict, alerts on state transitions (not blips), optional cheap-model enrichment, fallback notify when primary fails, heartbeat for dead-host detection, optional daily digest |

**Search** (read-only; find a file or a web page, don't triage):
| Skill | Answers |
|---|---|
| `file-search` | where's that file? find by name or content (`find-files`; ripgrep/fd, falls back to grep/find) |
| `web-search` | search (`web-search`) through your search gateway: a plain search asks the gateway's offline library first and the web second (`/v1/lookup`; Brave web when the gateway refuses the lookup with 403 or 404), `--brave`, `--news` and `--context` go to its Brave endpoints (paid per query, no fallback search outside the gateway); use it instead of the built-in WebSearch. The verdict names the tier that answered (`OK RESULTS` web, `OK LOCAL` library). When the gateway cannot send a search to the web (offline, or a quota or rate limit) and answers HTTP 203 with offline-library results, the verdict is `OK LOCAL` with the reason, followed by the gateway's note. `--records`, `--court`, `--gov` and `--archive` search the gateway's free records and library, court, government and web-archive sources this caller may call; `web-search endpoints` lists every source this caller may use, and `web-search --endpoint <id>` calls one. Set `WEB_SEARCH_*` in the config; see `config.example` for `SMOLS_GLOBAL_SKILLS` |

**Offline-dev** (the plane case):
| Skill | Does |
|---|---|
| `offline-dev` | `offline-prep` (pre-cache deps/images/model *before* you lose signal) + `offline-doctor` (diagnose why a build/run fails offline) |

**Evaluation** (measure which model earns the work):
| Skill | Does |
|---|---|
| `model-bench` | run a hard diagnostic benchmark across models (local Ollama vs cloud GLM) and score them blind + pointwise with a Gemini LLM-as-judge — pick the right model, catch regressions |

See `monitor/README.md` for `smon` setup and config.

**For contributors:** `audit-small-model-skills` + `skill-audit` enforce the authoring standard
(`docs/authoring-small-model-skills.md`) so new skills stay small-model-safe.

## Finding what you can do (offline)

A small model won't reliably pick the right skill from a vague prompt, and offline you can't look it up —
so there's a catalog command that needs no model and no network:

```bash
smols            # every skill: what it does + how to invoke it
smols <name>     # detail for one skill
```

Invoke a skill by naming it to the model (*"use system-triage"*) or just run its wrapper (`sys-diag`) —
both always work. `smols` reads your installed skills, so anything you add shows up automatically.

## Quickstart (~2 min)

The tools are deterministic and work **standalone** — no model, no config, no network needed — so you can
prove they run on *your* box before wiring up a model:

```bash
git clone <this-repo> && cd small-model-skills && ./install.sh
sys-diag        # read-only "why is it slow?" snapshot
```
```text
===== sys-diag  2026-07-06 09:14:02 =====
-- load / cpu --
  load(1m) vs cores      6.2 / 8
-- memory --
  Mem:    16Gi   used 14Gi   free 0.4Gi   available 1.1Gi
  Swap:    8Gi   used  5Gi   free  3Gi
-- top CPU processes --
  4821     ollama          cpu=712%  mem=41%
-- verdict --
  HIGH LOAD: 1-min load (6.2) well above core count (8) -> something is saturating the CPU.
```

Then point a small local model at the skills (see [Setup](#setup)) and ask in plain English — the model
runs the read-only tool and explains, proposing (never executing) any fix:

```text
$ claude-local
> why is my computer slow?

  Your computer is slow because a local LLM process is maxing several CPU cores (~712%) and RAM is
  nearly exhausted (0.4 GiB free, swapping). Load average 6.2 on 8 cores.
  Proposed (not run): stop the runaway process, or use a smaller model.
```

## Setup

### 1. A local model in Ollama
Install [Ollama](https://ollama.com), then pull a **tool-capable** coder model — `qwen3-coder` is the
tested default (any comparable ~30B MoE coder works):
```bash
ollama pull qwen3-coder
```
Raise the served context (Ollama defaults to ~4K, too small for an agent) via a Modelfile — use **64K**,
not 32K: Claude Code's system prompt + tool/skill defs alone are ~27–30K tokens, so 32K truncates real
sessions (see [`docs/tuning-local-models.md`](docs/tuning-local-models.md#2-num_ctx)). The bundled recipe
does exactly this:
```bash
ollama create qwen3-coder-cc -f models/qwen-coder/Modelfile   # same weights, num_ctx 65536
```

### 2. Point Claude Code at it offline
Ollama ≥ 0.14 speaks Anthropic's API natively, so no proxy is needed. `bin/claude-local` (installed onto
your PATH by `install.sh`, step 3 below) does the env-var wiring for you:
```bash
claude-local                # uses LOCAL_MODEL_DEFAULT from config (qwen3-coder-cc)
claude-local qwen3-coder-cc # or name any Ollama model tag to use it
claude-local strata         # or the Strata engine (see below)
claude-local llama3.3:70b   # a 70B is a real resource risk — no shortcut, pass the full tag on purpose
```
Your normal `claude` is untouched; `claude-local` uses the offline model. The default model lives in
`~/.config/small-model-skills/config` (`LOCAL_MODEL_DEFAULT`), not hardcoded in the script.

**A bigger model on Strata.** `claude-local strata` (alias `flashnext`) points Claude Code at a
[Strata](https://github.com/Niko1221/Strata) server's own Anthropic endpoint instead of Ollama — for a large quantized MoE such
as Qwen Flash-Next that does not fit Ollama's path. If Strata is not answering, `claude-local` starts it with
`STRATA_START_SCRIPT`, but only when both `MemAvailable` and `SwapFree` are above their floors
(`STRATA_MEM_FLOOR_GIB`, `STRATA_SWAP_FLOOR_GIB`; it never stops anything to make room), then waits (bounded,
with progress) for `/health` to report the model loaded. `STRATA_CONFIG` + `STRATA_MAX_CONTEXT` start it with a
larger window from a copy of the engine JSON, and `CLAUDE_CODE_MAX_CONTEXT_TOKENS` is set below the window the
server reports so autocompact runs before "Prompt is too long". Set `LOCAL_MODEL_DEFAULT=strata` to make it the
default; every key is in [`config.example`](config.example). Every engine runs with
`CLAUDE_CODE_EFFORT_LEVEL=xhigh` unless you set it yourself, and points every model slot Claude Code uses
(small/fast, haiku/sonnet/opus, subagents) at the local model.

**Other local servers and short names.** Any other server with an Anthropic-compatible endpoint (a
`llama-server`, a tool-name proxy) can be added as a named engine with `LOCAL_ENGINES` and `ENGINE_<name>_*`
keys: its URL, health URLs, a start command run when it is down, and its context/output caps. Short names for
any target go in `LOCAL_MODEL_ALIASES` (e.g. `coder=qwen3-coder-cc`). For Ollama, `LOCAL_CC_MAX_CONTEXT` keeps
Claude Code below the model's `num_ctx`.

By default `claude-local` also runs in **curated-skills mode**: it points `CLAUDE_CONFIG_DIR` at a config
home (built by `install.sh`, step 3) that exposes **only this repo's skills**, giving a small model a
smaller, cleaner context and tool surface. A side effect is that your global `~/.claude` context —
`CLAUDE.md` directives, custom `agents/`, and `commands/` — does **not** load in this mode. Opt out with
`SMOLS_CURATED_SKILLS=0` to run against your full `~/.claude` config instead. Measured rationale:
[`docs/tuning-local-models.md`](docs/tuning-local-models.md#4-curated-skills).

**Only want these skills under `claude-local`?** By default `install.sh` installs them to `~/.claude/skills`
so every `claude` session can use them. To keep them out of your normal sessions and expose them **only**
to `claude-local`, install with `--local` (or `SMOLS_SKILLS_SCOPE=local`, or just answer the installer's
prompt). Your choice is remembered on re-install; `./install.sh --help` lists the options.

**Settings just for `claude-local`.** Each `install.sh` run re-copies `~/.claude/settings.json` into the
curated home, so a hand edit there is lost. Put `claude-local`-only settings in
`~/.config/small-model-skills/settings.overlay.json` instead: it is deep-merged over the copy on every run
(objects merge key by key, other values replace, `null` removes a key). A typical one turns off bundled
skills a small model does not need and raises `skillListingBudgetFraction` so these skills' descriptions
fit in the listing: see [`settings.overlay.example.json`](settings.overlay.example.json). For an edit a
merge cannot express, such as dropping one SessionStart hook, add a jq filter as
`settings.overlay.jq` ([`settings.overlay.example.jq`](settings.overlay.example.jq)).

### Which model? (what the benchmark says)

`qwen3-coder-cc` is the tested offline default — fast (~40 tok/s on a 12 GB GPU) and reliable enough on the
tool loop for the diagnostic skills here. It is **not** the strongest model on these tasks: a blind,
rubric-scored benchmark (`model-bench`, judged by Gemini 2.5 Pro) put cloud **GLM-5.2 at 34/36** versus
**qwen3-coder-cc at ~26** and `qwen3-instruct-cc` at ~24. The gap is concentrated where you'd expect —
**tool selection and restraint** (the qwens sometimes run the wrong tool, skip a required one, or act
without confirming), not raw reasoning. Re-runs at temperature 0 are near-deterministic; the qwens sit
near several rubric edges, GLM-5.2 doesn't.

That's the point of building from the constraint down: the local model is the **floor**, and the same
deterministic skills carry a weaker model reliably. When you're online, a cheap cloud model raises the
ceiling — GLM-5.2 via [z.ai](https://z.ai) or [OpenRouter](https://openrouter.ai), both of which expose
Anthropic's `/v1/messages` endpoint so Claude Code runs unmodified, for ~$0.03 a review. `model-bench`
measures that trade before you bet on a model:

```bash
cd skills/model-bench
./run-bench.sh                          # full 4-model comparison (2 local qwen + 2 cloud GLM; loads local models)
./run-bench.sh openrouter:z-ai/glm-5.2  # cloud GLM-5.2 only (no local load)
./run-bench.sh ollama:qwen3-coder-cc openrouter:z-ai/glm-5.2  # a subset (loads the named local model)
python3 judge.py                        # blind Gemini judge -> scorecard
```

### 3. Install the skills
```bash
git clone <this-repo> && cd small-model-skills
./install.sh            # copies skills -> ~/.claude/skills, links wrappers, seeds a config,
                        # and builds a curated skills home for claude-local
```
Override the wrapper location with `SMOLS_BINDIR=~/bin ./install.sh` if `~/.local/bin` isn't on your PATH.

### 4. Configure for your machine
Edit `~/.config/small-model-skills/config` (created by the installer) — gateway IP, DNS, WAN interface
names, your router, and probe thresholds/allow-lists such as `TEMP_WARN_C`, `CPU_HOG_PCT`,
`CPU_HOG_EXPECT` (space-separated process names or command-line substrings expected to run hot, e.g. a
local model server — shown labelled `expected` in `sys-diag` and `runaway-hunter` without raising
`CPU_HOG` or `RUNAWAY`), and hard overload limits (`LOAD_OVERLOAD_FACTOR`, optional absolute
`LOAD_OVERLOAD_CEILING`, `MEM_AVAIL_FLOOR_PCT`, and optional absolute `MEM_AVAIL_FLOOR_KB`, which always trigger `FAIL OVERLOAD`
in `sys-diag` and are never excused by `WORKLOAD_ROOTS` / `WORKLOAD_REGEX`; see `config.example`). Blank
values auto-detect where possible. Nothing host-specific lives in the repo; it all lives here.

### 5. Use it
```bash
claude-local
> why is my computer slow?
> the internet is flaky, what's wrong?
> prep this project for offline work
```
The model loads the matching skill, runs the read-only wrapper, and explains the result — proposing any
fix for you to run. Every wrapper is read-only by design regardless of how you launch `claude`, and
`claude-local` keeps Claude Code's normal permission prompts (it does **not** pass
`--dangerously-skip-permissions`), so the human-approval gate on the model's other tool calls stays in
place — consistent with the propose-don't-apply model (see [`SECURITY.md`](SECURITY.md)).

### 6. (optional) Ambient system-health context at session start
`claude-hooks/session-start-ambient-context.sh` runs `sys-diag` and surfaces the result as context the
moment an Ollama-backed `claude-local` session starts — so the model already has real load/memory facts
before you ask anything, working around small models' unreliable skill auto-triggering. (Strata and other
engine sessions use a different `ANTHROPIC_BASE_URL` and are not detected.) It's a no-op for normal (cloud)
Claude Code sessions (checks `ANTHROPIC_BASE_URL` first), but touches your global
`~/.claude/settings.json`, so `install.sh` does **not** wire it in automatically — add it yourself:
```json
{
  "hooks": {
    "SessionStart": [
      { "matcher": "", "hooks": [{ "type": "command",
        "command": "/absolute/path/to/small-model-skills/claude-hooks/session-start-ambient-context.sh",
        "timeout": 10 }] }
    ]
  }
}
```
(Merge into the existing `hooks.SessionStart` array — don't replace other entries.)

Note: default curated-skills mode (step 2) reads settings from the curated home, not `~/.claude`, and
`install.sh` copies your `~/.claude/settings.json` into it. So after adding the hook, re-run `./install.sh`
to sync it in (or add the same block directly to `$CC_HOME/settings.json`, default
`~/.config/small-model-skills/cc-home/settings.json`). With `SMOLS_CURATED_SKILLS=0`, `~/.claude/settings.json`
is used directly and no extra step is needed.

## Routers
`network-triage` reads live WAN status over generic SNMP (any SNMP router — just set `WAN_PRIMARY`/
`WAN_BACKUP`/`SNMP_COMMUNITY`). A **module** adds vendor detail; a SonicWall (SonicOS 7) reference module
ships in `modules/router/`. To add yours, see `modules/router/interface.md`.

## Documentation

- [Quickstart](#quickstart-2-min) / [Setup](#setup) — get it running *(start here)*
- [`monitor/README.md`](monitor/README.md) — smon (routine system monitor) setup and config *(reference)*
- [`docs/authoring-small-model-skills.md`](docs/authoring-small-model-skills.md) — the standard for writing
  skills a small model can execute *(how-to + reference)*
- [`DESIGN.md`](DESIGN.md) — architecture and why it's built this way *(explanation)*
- [`docs/superpowers/specs/2026-07-06-cross-platform-axi-design.md`](docs/superpowers/specs/2026-07-06-cross-platform-axi-design.md)
  — macOS/Windows(WSL2) support + [AXI](https://axi.md/) output conventions, implemented *(design +
  as-built notes)*
- [`docs/tuning-local-models.md`](docs/tuning-local-models.md) — what actually makes a local model usable
  here, measured: MoE vs dense (~15×), num_ctx, keep-alive, curated skills, and AXI output *(reference)*
- [`models/README.md`](models/README.md) — getting a local model working with Claude Code, incl. the Ollama
  template gotcha *(reference)*
- [`modules/router/interface.md`](modules/router/interface.md) — add a router/firewall vendor *(reference)*
- [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`CHANGELOG.md`](CHANGELOG.md) · [`SECURITY.md`](SECURITY.md)

*(GitHub renders a section outline from the headings above — no manual table of contents needed.)*

## Contributing

Read [`docs/authoring-small-model-skills.md`](docs/authoring-small-model-skills.md) first — the standard for
writing skills a small model can actually execute (flat steps, read-only, scripts-do-the-work, tiny
context). Then see [`CONTRIBUTING.md`](CONTRIBUTING.md). Every new skill must be tested **on the actual
small model**, not just a frontier one.

## Acknowledgments
Output-format conventions for `bin/` wrappers (identity header, TOON, structured help hints, exit
codes) are being adopted from **[AXI — Agent eXperience Interface](https://axi.md/)**, created by
**[Kun Chen](https://x.com/kunchenguid)** ([github.com/kunchenguid](https://github.com/kunchenguid)).
Credit to him for the standard.

## License
MIT — see `LICENSE`.
