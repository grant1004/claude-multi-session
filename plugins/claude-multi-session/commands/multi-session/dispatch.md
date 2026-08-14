---
allowed-tools: Read, Bash(git:*), AskUserQuestion, mcp__claude-peers__list_peers, ToolSearch, mcp__codebase-memory-mcp__search_graph, mcp__codebase-memory-mcp__get_architecture
description: Reviewer dispatch helper — generates a pre-filled dispatch message with automatic file-region conflict detection
---

## Context

- Project root: !`pwd`
- `PROGRESS.md` exists: !`test -f PROGRESS.md && echo "yes" || echo "no (run /multi-session:audit first)"`
- Session branch: !`git for-each-ref --format='%(refname:short)' refs/heads/session/ | head -1` (empty output = no session branch exists — step 1 handles this)
- Worktree list: !`git worktree list 2>/dev/null || echo "(not a git repo)"`

## Your task

You are the **Reviewer** preparing a dispatch message for a Worker. This command automates the tedious parts — parsing milestones, detecting file-region conflicts, building the "don't touch" list — and outputs a ready-to-review dispatch message. You still review, edit, and `send_message` it yourself.

**This command does NOT send the message.** It generates output you copy into `send_message`.

### 1. Pre-flight checks

- If `PROGRESS.md` doesn't exist, tell the user to run `/multi-session:audit` first. Stop.
- Detect the session branch: run `git for-each-ref --format='%(refname:short)' refs/heads/session/` (clean branch names, no `*` checked-out marker). If exactly one match, use it as `session/<slug>` for all subsequent steps. If zero matches, warn "no session branch found — create one with `git checkout -b session/<YYYY-MM-DD>-<slug> main`" and stop. If multiple matches, ask the Reviewer which one to use via `AskUserQuestion`.
- Read `PROGRESS.md` in full before proceeding.

#### 1a. Decision-queue gate

A decision waiting on the user is invisible in chat as soon as the next dispatch scrolls
past it — which is exactly what dispatching does. So dispatch is where the queue gets
re-surfaced.

If `DECISIONS.yml` exists, read it and count entries with `status: open` as `N`
(if the file is absent, set `N = 0` and skip the rest of this sub-step — projects
scaffolded before the decision queue must dispatch exactly as before):

- **`N = 0`** → proceed silently.
- **`0 < N < gate_threshold`** (default `gate_threshold: 999`, i.e. remind but never
  block) → proceed, and **carry the open list into step 9b**, which prepends a ⏸ block
  to the generated dispatch message. Each new dispatch therefore pushes the pending
  decisions back up instead of burying them.
- **`N >= gate_threshold`** → **stop and do not generate a dispatch.** Print:
  ```
  ⛔ 派工已擋下 — 有 N 筆未決策事項 (gate_threshold: <value>)

    <id>  <milestone>  <raised_by>  卡 <duration>
    ...

  三筆以上未決代表系統已經在空轉，再派工只會擴大「做一半」的帳面。
  先跑 /multi-session:pending --resolve <id> <key> 收斂，或調高 DECISIONS.yml 的 gate_threshold。
  ```
  Do not offer to raise the threshold automatically — that is the user's call.

### 2. Load codebase-memory tools (two-tier)

Try to load codebase-memory tools via `ToolSearch`:
- `mcp__codebase-memory-mcp__get_architecture`
- `mcp__codebase-memory-mcp__search_graph`

If ToolSearch returns the tools successfully, set `codebase_memory_available = true` for later steps. If ToolSearch returns nothing or the tools error on first use, set `codebase_memory_available = false` and proceed — all subsequent steps that use codebase-memory have fallback behavior.

### 3. Parse PROGRESS.md

Extract from **YAML frontmatter**:
- `skipped:` — milestones excluded from dispatch
- `in_progress:` — milestones currently being worked on (their file regions are "held")
- `completed:` — already done

Extract from **milestone sections** (each `### Mx.y` heading):
- ID and description (from the heading)
- Checkbox state: `[x]` = completed, `[ ]` = remaining
- **Expected files**: the file list under `- **Expected files**:`
- **Effort**: S / M / L
- Sequencing notes: check the `## Parallelism analysis` section for dependencies (e.g. "M1.2 depends on M1.1")

Build two lists:

| List | Criteria |
|---|---|
| **Dispatchable** | Unchecked `[ ]`, not in `skipped:`, not in `in_progress:`, not blocked by an open decision (see below) |
| **In-flight** | Listed in `in_progress:` — extract their expected file sets (these regions are "held") |

**Blocked-by-decision detection.** A milestone is blocked when it carries a `blocked_on`
reference to a decision whose `status` is still `open` in `DECISIONS.yml`. Two spellings
exist because the milestone format is mid-migration — accept **both**:

- YAML milestone block: a `blocked_on: D-xxx` key
- Checkbox format: an HTML comment under the `### Mx.y` heading — `<!-- blocked_on: D-xxx -->`

Exclude such milestones from **Dispatchable** and list them separately:

```
⏸ 被決策擋住 (not dispatchable):
  M2.1 — blocked_on D-2026-08-14-01 (設定檔格式用 INI 還是 TOML)
```

If `blocked_on` points at a decision that is `resolved`, `auto_applied`, or absent from
the file, the milestone is **dispatchable** — say so in the output so the stale marker
gets cleaned up:

```
ℹ️ M2.1 的 blocked_on D-... 已 resolved — 可派工，建議順手移除該標記
```

**Edge cases:**
- If a milestone is `[x]` but NOT in `completed:` frontmatter, flag the inconsistency but treat it as completed (checkbox wins).
- If a milestone is in `in_progress:` but also `[x]`, flag this — someone forgot to move it to `completed:`.
- If no dispatchable milestones remain, report "all milestones dispatched or completed" and stop.
- If a dependency is unmet (e.g. M1.2 depends on M1.1 which is not yet completed), still show it as dispatchable but add a ⚠️ warning.

### 4. Discover workers

Call `list_peers` (scope: `machine`). From the results:
- Exclude yourself (peer ID `reviewer` or matching your own ID)
- For each remaining peer, note: peer ID, current summary, working directory

If 0 peers found: tell the user no workers are visible. Suggest they launch workers with `claude-peers -id sessionA` etc. Stop.

### 5. Reviewer chooses milestone + worker

Use `AskUserQuestion` with **2 questions in a single call**:

**Question 1 — "Which milestone to dispatch?"**
- Options: up to 4 dispatchable milestones, ordered by priority:
  1. Milestones whose dependencies are all met (ready now)
  2. S-effort before M-effort before L-effort
  3. Higher ROI first
- Each option label: `Mx.y — <short description>` (truncate description to fit)
- Each option description: `Effort: <S/M/L> · Files: <file count> · <dependency note if any>`
- If >4 dispatchable milestones, show the top 4 and let user type "Other" for the rest

**Question 2 — "Which worker?"**
- Options: visible peers (up to 4)
- Each option label: peer ID (e.g. `sessionA`)
- Each option description: current summary text from `list_peers`

### 6. File-region conflict detection

Compare the chosen milestone's expected files against **all in-flight milestones'** file sets:

- **No overlap** → clean dispatch. Proceed silently.
- **Overlap detected** → print a warning block:
  ```
  ⚠️ File-region conflict detected:
    Mx.y expects: <file>
    My.z (in-flight, sessionN) holds: <same file>
  ```
  Then ask via `AskUserQuestion`: "Proceed despite overlap? The generated dispatch will include a warning." Options: "Yes, proceed" / "No, pick a different milestone" (if "No", loop back to step 5).

#### 6a. Hidden dependency detection (codebase-memory, optional)

If `codebase_memory_available`:

For each file in the milestone's expected files list, call `search_graph(file_pattern=<file>, include_connected=true)` to discover the entities defined in that file plus their callers and importers outside the milestone's scope. (If `file_pattern` returns nothing — e.g. path separator or casing mismatch — retry with `name_pattern` set to a regex built from the file's basename.) Compare the connected files against in-flight milestones' file sets.

If hidden dependencies are found (a file not in the milestone's expected list imports or calls into a file that IS in scope, and that external file is held by another in-flight milestone):

```
⚠️ Hidden dependency detected (via codebase-memory):
  <external_file> (held by My.z, sessionN) imports/calls into <scoped_file> (Mx.y scope)
  This won't cause a git conflict, but changes to <scoped_file> may affect <external_file>'s behavior.
```

Report as **advisory only** (⚠️, not blocking). The Reviewer decides whether to adjust scope or proceed.

If `codebase_memory_available = false`: skip this sub-step silently. The explicit file-region check in step 6 still runs.

### 7. Build the "don't touch" list

Aggregate expected files from **all in-flight milestones** (those in `in_progress:`). Group by session if the `<!-- sessionId -->` comment is present in PROGRESS.md:

```
⚠️ 不要動 (don't touch):
- `<file>` (sessionA is editing — Mx.y)
- `<file>` (sessionB is editing — My.z)
```

If no milestones are in-flight, the "don't touch" section should say:

```
⚠️ 不要動 (don't touch):
- (no other milestones in-flight — but still don't touch files outside your scope)
```

Additionally, scan the dispatch hints for this milestone in PROGRESS.md — if the `## Parallelism analysis` section mentions specific files to avoid, include those too.

### 8. Detect first-dispatch + worktree info

**First-dispatch detection** — a worker needs the onboarding pre-block on their first dispatch in a session. Heuristics:
- Worker's summary contains "awaiting dispatch" or "standing by" → likely first dispatch
- Worker's summary contains "working on" or mentions a milestone ID → likely subsequent dispatch

Ask the Reviewer: "Include first-dispatch onboarding pre-block?" with `AskUserQuestion`:
- Options: "Yes — first dispatch for this worker" (include heuristic result) / "No — worker already onboarded"
- Default the first option to match the heuristic

**Worktree info** — derive from git worktree list or from naming convention:
- Worker worktree path: `../worker-<sessionId>` (relative to project root), or use absolute path from `git worktree list` if available
- Worker branch: `worker/<sessionId>` (branched from session branch)

If the worktree for this worker is not visible in `git worktree list`, note this in the generated message — the Reviewer may need to create it first:
```
⚠️ Worktree for <sessionId> not found. Create it before sending:
  git worktree add ../worker-<sessionId> -b worker/<sessionId> session/<slug>
```

### 9. Generate the dispatch message

Build a complete dispatch message following the format in `.claude-multi-session/messages/dispatch.md`. Output it as a **fenced code block** the Reviewer can copy.

#### 9a. Enrich technical hints with codebase-memory (optional)

If `codebase_memory_available`:

Before generating the `🎯 技術建議 / Hints` section, call `search_graph` on the milestone's expected files to discover:
- What modules/functions each file imports or exports
- Known callers of functions defined in the expected files
- Architectural role of the file (e.g. "this is a command file", "this is a template consumed by init.md")

Weave these findings into the hints section as concrete, actionable context — e.g.:
- "This file imports `X` from `Y` — read `Y` first for context"
- "`functionZ` in this file is called by `A`, `B`, `C` — changes may affect those callers"
- "This module sits in the `commands/` layer — it should only use tools listed in its `allowed-tools` frontmatter"

If `codebase_memory_available = false`: generate hints from PROGRESS.md content only (existing behavior). The hints section still exists — it just won't have graph-derived context.

#### 9b. Message structure

**Structure of the generated message:**

If step 1a found open decisions (`0 < N < gate_threshold`), prepend this block **above
everything else, including the onboarding pre-block**. Position is the point: the newest
message in the Worker's and the user's view now starts with what is still unanswered,
which is the opposite of burying it.

```
⏸ 未決事項 <N> 筆 (等 user 裁決中，先貼在這裡免得被洗掉):
- D-2026-08-14-01 — 設定檔格式用 INI 還是 TOML (sessionA 提，卡 2h13m，擋住 M2.1)
- ...
查看/裁決: /multi-session:pending

---
```

If `N = 0`, omit this block entirely — no empty header.

If first-dispatch, then the onboarding pre-block:
```
👋 First dispatch in this session. Before touching the milestone below, do this onboarding **once**:

0. Switch to your worktree: `cd <worktree-path>` — verify `git branch --show-current` shows `worker/<sessionId>`. If either is wrong, stop and tell me.
1. Read .claude-multi-session/roles/worker.md (your job description)
2. Read .claude-multi-session/workflow.md (state machine)
3. Read .claude-multi-session/messages/completion-report.md (the format you'll send back)
4. Read .claude-multi-session/log-templates/atomic.md and .claude-multi-session/log-templates/daily.md (the log artifacts you must produce)
5. set_summary("Worker <sessionId> — working on <project basename>")
6. Load codebase-memory tools (optional but recommended): use `ToolSearch` to load `get_architecture`, `search_graph`, `trace_path`, `search_code`, `get_code_snippet`. If unavailable, proceed with Glob/Grep/Read — the tools are helpful but not required.

Your worktree is at `<worktree-path>`, branch `worker/<sessionId>`. All commits go to this branch — never commit directly to the session branch or main.

Confirm via send_message back: "✅ Onboarded, starting Mx.y" — then start. The dispatch follows.

---
```

Then the dispatch block:
```
派工 → <sessionId>: **Mx.y** <description> (🤖 / ✍️)

📋 任務範圍 (Task scope):
- <from PROGRESS.md acceptance criteria — summarize what to build/fix>
- 預期改動檔案 (only touch these):
  - <file 1>
  - <file 2>

🎯 技術建議 / Hints:
- <from PROGRESS.md hints, Reviewer's knowledge, and codebase-memory graph context (if available)>

⚠️ 不要動 (don't touch):
- <auto-generated from step 7>

🔒 規則提醒 (rules — non-negotiable, all seven required):
1. Only do Mx.y; stop and report when done. No scope creep.
2. Build 0 error required before commit (<build command>).
3. Commit message format: `Mx.y: <description>`.
4. Commits go to `worker/<sessionId>` branch, not the session branch or main. Verify with `git branch --show-current` before committing.
5. Same commit must include:
   - `PROGRESS.md` checkbox update (Mx.y `[ ] → [x]`) + 「註」 column with implementation notes
   - **Atomic log file** at `docs/session-logs/<today>/sessionN/Mx.y-sessionN.md` (use template `.claude-multi-session/log-templates/atomic.md`)
6. Acceptance criteria 含可執行測試（e.g. `npm test`, `curl ...`）→ 測試必須 pass 才能 commit。
7. Before starting work (while your tree is still clean): `git rebase session/<slug>` to pick up other Workers' merged work. Rebase refuses to run with uncommitted changes — do it first, not at commit time.

If you skip the atomic log or PROGRESS.md update, the review will fail and you'll redo the commit. This is enforced — not optional.

Run `/multi-session:self-check Mx.y` before sending your completion report — it validates file scope, commit message format, the PROGRESS.md checkbox, and atomic log presence automatically.

🤖 Auto-pass criteria (for 🤖-marked milestones only — omit this section entirely for ✍️ milestones):
If all of the following hold, you may skip waiting for manual review:
- [ ] Build returns 0 error
- [ ] Changed files match the dispatched scope (`git diff --stat` shows only those files — plus `PROGRESS.md` and the atomic log under `docs/session-logs/`, which rule 5 requires and are always allowed)
- [ ] Commit message matches `^Mx.y: ` regex
- [ ] Atomic log written at the path above

If any fail, send normal completion-report and wait for manual review.

開工! Send completion-report when done.
```

**Adaptive fields:**
- **🤖 / ✍️ marker**: use 🤖 for S-effort milestones with clear spec, ✍️ for M/L or milestones requiring design judgment. Let the Reviewer override.
- **Rule 2 (build)**: adapt the `<build command>` to the project. If `package.json` exists, use `npm run build` or `npm test`. If no build step (pure markdown projects), say "No build step — but verify <appropriate check>". Read from PROGRESS.md audit summary or `CLAUDE.md` for the project's build command.
- **Rule 6 (acceptance criteria tests)**: only applies when acceptance criteria include executable tests. If not, the rule still appears (template requires all seven) but is a no-op for the Worker.
- **Auto-pass criteria section**: include for 🤖-marked milestones only. Omit the section entirely for ✍️ milestones.

### 10. Suggest in_progress update

After outputting the dispatch message, remind the Reviewer:

```
📝 After sending, update PROGRESS.md frontmatter:
  in_progress: [<existing>, Mx.y]
Then commit it on the session branch (you should already be checked out on `session/<slug>`):
  git add PROGRESS.md && git commit -m "dispatch: Mx.y in_progress"
```

This ensures subsequent `/multi-session:dispatch` calls detect the correct held file regions, and keeps the session branch clean — uncommitted PROGRESS.md edits would block later `git checkout` / merge operations.

### 11. Stop

After outputting the dispatch message and the reminder, stop. Do not:
- Send the message yourself
- Edit any files
- Start generating a second dispatch
- Dispatch additional milestones

## Behavior rules

- This command is **read-only**. It reads PROGRESS.md and peer state, asks questions, and prints output. It never writes files or sends peer messages.
- Never `send_message` to workers. The Reviewer reviews, edits, and sends manually.
- If PROGRESS.md has unexpected format (no frontmatter, missing milestone sections), parse what you can and note anomalies — don't error out silently.
- The "don't touch" list must be **comprehensive**. A missing in-flight file region is the most dangerous error this command can make — it leads to git conflicts between workers.
- Keep the generated dispatch message faithful to the `dispatch.md` template format. Don't invent new sections or drop required ones (scope, don't-touch, rules, log requirement).
- If all remaining milestones have unmet dependencies, report which dependencies block them and suggest the Reviewer wait or re-sequence.
- If a milestone's expected files list is missing or empty in PROGRESS.md, flag this — the Reviewer must specify files before dispatching (file-region partitioning requires explicit file lists).
