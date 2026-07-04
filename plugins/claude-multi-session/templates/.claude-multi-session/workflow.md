# Multi-session parallel workflow

This document describes how N Claude Code sessions cooperate on a single repo: one **Reviewer** dispatches work and reviews commits, one or more **Workers** execute milestones in parallel.

Communication channel: [`louislva/claude-peers-mcp`](https://github.com/louislva/claude-peers-mcp) — `list_peers` / `set_summary` / `send_message`.

## Branch model

```
main ─────────────────────────────────────────────── ● (--no-ff merge)
  │                                                  ↑
  └─ session/<YYYY-MM-DD>-<slug> ──●──●──●──●───────┘
       │         │         │
       ├─ worker/A ──●──●  │
       │  (--ff-only) ↑    │
       ├─ worker/B ──●─────┘
       │  (--ff-only) ↑
       └─ worker/C ──●
          (--ff-only) ↑
```

- **`main`**: untouched during the entire multi-session run. No direct commits.
- **`session/<YYYY-MM-DD>-<slug>`**: created by the Reviewer (via audit) from `main`. The Reviewer stays checked out on this branch for the whole run — `PROGRESS.md` and every state update to it (milestone YAML `status:` / `assignee:` / `commit:` fields, 「現在進度」 line, decision changelog) is committed here, never left uncommitted and never committed on `main`. All Worker milestones accumulate here via `--ff-only` merges. Merged back to `main` with `--no-ff` when the session concludes.
- **`worker/<id>`**: one per Worker, branched from the session branch. Workers commit here; Reviewer merges to session branch after review pass.

## Roles at a glance

| Role | Writes code? | Maintains `PROGRESS.md`? | Reads | Writes log | Code exploration |
|---|---|---|---|---|---|
| Reviewer | No | `## 現在進度` line only | All worker commits | `docs/review-logs/YYYY-MM-DD.md` | codebase-memory → `git diff` |
| Worker | Yes (own milestone only) | Own in-flight milestone's YAML block + 「註」 | Own dispatch + own diff | `docs/session-logs/YYYY-MM-DD/sessionN/Mx.y-sessionN.md` + `session-N.md` | codebase-memory → Glob/Grep/Read |
| Project Manager (4+ workers) | No | No (delegates to Reviewer) | Reviewer's master log | Cross-day summary for user | N/A |

Full job descriptions: `roles/reviewer.md`, `roles/worker.md`, `roles/project-manager.md`.

**Tooling note:** codebase-memory MCP (`search_graph`, `trace_path`, `get_code_snippet`, etc.) is the preferred first tool for understanding code structure — use `ToolSearch` to load its schema at session start. If the MCP server is not available, fall back silently to Glob/Grep/Read (Workers) or `git diff`/`git log` (Reviewer). The full three-tier install-or-fallback logic lives in `audit.md` §4a; roles other than audit never ask the user to install.

## State machine

```
[Reviewer init]       set_summary "Reviewer, dispatch + review"
                           │
[Create session branch] git checkout -b session/<YYYY-MM-DD>-<slug> main
                        (one session branch per multi-session run; created by audit,
                         which commits PROGRESS.md here — Reviewer stays on this branch)
                           │
[List peers]           list_peers → find sessionA / sessionB / sessionC ...
                           │
[Create worktrees]     git worktree add ../worker-<id> -b worker/<id> session/<slug>
                       (one worktree + branch per Worker, branched from session)
                           │
[Onboard]              send_message to each → "read CLAUDE.md + PROGRESS.md → set_summary"
                       (include worktree path in first message)
                           │
[Workers ack]          each worker send_message back → ready + lists candidate milestones
                       (worker verifies: pwd = ../worker-<id>, branch = worker/<id>)
                           │
[Dispatch wave 1]      Reviewer cross-checks file-region overlap → parallel dispatch
                       (one milestone each, with explicit "don't touch X/Y/Z" list;
                        each dispatched milestone's YAML → status: in_progress + assignee,
                        committed on session branch as `dispatch: Mx.y in_progress`)
                           │
[Execute]              worker writes code in own worktree → build 0 error
                       → commit to worker/<id> branch (incl. own milestone YAML
                         status: done + 「註」) → send_message done
                           │
[Review]               Reviewer reads `git log session/<slug>..worker/<id> --stat` + `git diff`
                       → pass: git checkout session/<slug> && git merge --ff-only worker/<id>
                               then back-fill milestone YAML `commit: <hash>`
                       → fail: send_message with fail reason, worker fixes on same branch
                           │
[Pre-next rebase]      worker runs `git rebase session/<slug>` to pick up merged work
                           │
[Dispatch wave 2]      next milestone for each worker (or hold / standby)
                       ... loop ...
                           │
[Wrap up]              all milestones done → Reviewer sends "write daily summary" to each Worker
                       Reviewer writes review-logs/YYYY-MM-DD.md + updates PROGRESS.md
                           │
[Verify logs]          Reviewer checks: does session-N.md exist for each Worker?
                       → yes: proceed to cleanup
                       → no: send_message Worker "missing daily summary, write it before I close your session"
                       (GATE: do NOT proceed to cleanup until all daily summaries exist)
                           │
[Cleanup]              git worktree remove ../worker-<id> && git branch -d worker/<id>
                       (Reviewer runs for each Worker after session close)
                           │
[Finalize]             git checkout main && git merge --no-ff session/<slug>
                       (user confirms — creates merge commit preserving session history)
                       git branch -d session/<slug>
```

## File-region partitioning rule

This is the single most important invariant. Every dispatch:

1. Reviewer consults `PROGRESS.md` + `git status` + already-dispatched manifest.
2. Confirms the new milestone's `file_scope` **does not overlap** any other in-flight milestone's.
3. Spells out "don't touch X / Y / Z" in the dispatch message.

Workers prefer to **hold over scope-creep**: if they need to touch a file outside their dispatched range, they `send_message` Reviewer first.

## Worktree lifecycle

Each Worker operates in an isolated git worktree on a dedicated branch. This eliminates the shared-working-tree race condition (see [[progress-md-race]]) and lets Workers commit freely without interfering with each other.

### Setup (Reviewer, before first dispatch)

```bash
# 1. Create the session branch (once per multi-session run)
git checkout -b session/<YYYY-MM-DD>-<slug> main

# 2. Create one worktree + worker branch per Worker
git worktree add ../worker-<id> -b worker/<id> session/<slug>
```

This creates:
- A session branch `session/<YYYY-MM-DD>-<slug>` from `main` (all milestones accumulate here)
- A worktree directory at `../worker-<id>` (sibling to the main repo)
- A worker branch `worker/<id>` branched from the session branch

The audit command performs step 1 and commits `PROGRESS.md` onto the session branch. The Reviewer stays checked out on the session branch from then on — there is no "switch back to main" until finalize.

The Reviewer includes the worktree path in the first dispatch message so the Worker knows where to `cd`.

### Execution (Worker, per milestone)

1. **Pre-milestone rebase:** `git rebase session/<slug>` — pick up other Workers' merged work from the session branch before starting.
2. **Work + commit:** Write code, build, commit to `worker/<id>`. Commits never go directly to the session branch or `main`.
3. **Completion report:** `send_message` Reviewer with commit hash.

### Review + merge (Reviewer, per milestone)

```bash
git checkout session/<slug>
git merge --ff-only worker/<id>
```

`--ff-only` enforces linear history on the session branch — if the merge cannot fast-forward (Worker forgot to rebase), it fails loudly rather than creating a merge commit. Reviewer asks Worker to rebase and re-report.

### Cleanup (Reviewer, after session close)

```bash
git worktree remove ../worker-<id>
git branch -d worker/<id>
```

Use `git worktree list` to audit for leftover worktrees from crashed sessions. Worker branches are deleted after cleanup; the session branch remains until finalize.

### Finalize (Reviewer, after all milestones)

```bash
git checkout main
git merge --no-ff session/<slug>
git branch -d session/<slug>
```

`--no-ff` creates a merge commit that preserves the session's commit history as a group. The user must confirm before this step — it is the only point where `main` is modified during the entire multi-session workflow.

After finalize, the session branch is deleted. All milestone commits are reachable from `main` via the merge commit.

## Design-decision skips

There is no separate skip-list. A skip is recorded in two places, both Reviewer-owned:

1. The milestone's own YAML block: Reviewer sets `status: skipped`.
2. An entry in the `PROGRESS.md` "設計決策變更紀錄 / Decision changelog" section (date + reason + log link).

**Reviewer dispatches → check each candidate milestone's `status:` field first.** Only `status: todo` is dispatchable; `skipped` / `done` / `in_progress` are not. Don't rely on Worker catching a "wait, isn't this skipped?" moment.

If a skipped item needs to be un-skipped: Reviewer asks user → user confirms → Reviewer flips `status: skipped → todo` and writes another entry in the Decision changelog before dispatching.

## Abort / redirect protocol

If a Worker discovers mid-execution that the spec is wrong, the dispatch was a mistake, or a hidden dependency blocks the milestone:

1. Worker **stops writing code immediately**.
2. Worker sends `send_message` with structured flag:
   ```
   🚩 flag_spec_issue: M<milestone>
   evidence: <file path + line, commit hash, or quoted spec text>
   proposed direction: <one of: defer / change scope / change approach / escalate to user>
   ```
3. Reviewer **must process this flag before dispatching any new work** (to anyone).
4. Resolution either reaches the user (for design decisions) or stays at Reviewer level (for scope adjustment).

## PROGRESS.md write strategy

With worktree isolation, each Worker edits `PROGRESS.md` in their own worktree — no more shared-working-tree race conditions (see [[progress-md-race]]). However, write-ownership rules remain as defense-in-depth. Ownership follows the milestone lifecycle:

- **Audit output**: every milestone starts with `status: todo`, `assignee: null`, `commit: null`, 「- **註**:」 left empty.
- **Dispatch (Reviewer, on the session branch)**: sets that milestone's `status: in_progress` + `assignee: <sessionId>`, committed as `dispatch: Mx.y in_progress`. From this commit until the review merge, that milestone's YAML block + its 「- **註**:」 line are the **Worker's exclusive write region**.
- **Worker** (first `git rebase session/<slug>` to pick up the dispatch commit): inside the milestone commit, flips `status` to `done` and fills 「- **註**:」. The Worker **never touches the `commit:` field** (the hash is unknowable at write time) and never edits other milestones' blocks.
- **Review pass (Reviewer)**: back-fills `commit: <hash>`; block ownership returns to the Reviewer.
- **Skip**: Reviewer sets `status: skipped` + a Decision changelog entry (see "Design-decision skips" above).
- **Blocked**: a Worker may set `status: blocked` on their own in-flight milestone and raise a 🚩 flag.
- **Reviewer-only regions**: the `現在進度 / current` line, the Decision changelog, and every milestone block that is **not** in-flight.

The Reviewer's `git merge --ff-only` integrates each Worker's `PROGRESS.md` edits into the session branch one at a time, so conflicts surface at merge time (fixable) rather than silently corrupting data.

**Milestone YAML block (machine-readable state).** `PROGRESS.md` opens with the format-marker frontmatter:

```
---
format: msflow-yaml/0.4
---
```

and each `### Mx.y` heading is immediately followed by a fenced `yaml` block:

```yaml
status: todo        # todo | in_progress | blocked | done | skipped
intent: <one line — what this milestone solves>
assignee: null      # worker sessionId, filled at dispatch
file_scope:
  - <path-or-glob>
depends_on: []      # e.g. [M1.1] — structured dependencies
effort: M           # S | M | L
roi: high           # high | medium | low
commit: null        # back-filled by Reviewer on review pass
```

`/multi-session:dispatch`, `/multi-session:status`, and `/multi-session:self-check` all parse this block — a milestone without it is invisible to the tooling. A `PROGRESS.md` whose frontmatter lacks the `format: msflow-yaml/0.4` marker is treated as legacy (v0.3 checkbox format).

**Reviewer commits on the session branch.** The Reviewer stays checked out on `session/<slug>` and commits every PROGRESS.md state update (milestone YAML `status:` / `assignee:` / `commit:` fields, 「現在進度」 line, decision changelog) there as it happens. Never leave these edits uncommitted — an uncommitted `PROGRESS.md` blocks `git checkout` / merge operations, and committing them on `main` would violate the "main untouched" invariant.

## Standard pitfalls (and what to do)

| Pitfall | Mitigation |
|---|---|
| Reviewer dispatches a skipped milestone | Reviewer must check each milestone's `status:` field before every dispatch (only `todo` is dispatchable) |
| Race on PROGRESS.md | Structurally eliminated by worktree isolation; see [[progress-md-race]]. Write-ownership rules retained as defense-in-depth |
| Worker session crashes mid-milestone | Reviewer re-dispatches with explicit "you are new, previous session died" + full task content |
| Two workers about to modify shared decision-log area | Reviewer broadcasts "X is already editing here" before dispatching the second |
| Reviewer role not understood at session start | Reviewer reads `roles/reviewer.md` and explicitly states role via `set_summary` |
| Message delay (peer message lost or late) | Workers commit before sending; Reviewer fallback via `git log --stat` if message doesn't arrive |
| Reviewer bottleneck (3+ workers) | Bake auto-pass criteria into dispatch (build 0 error + file scope match + commit-message format) — Worker can self-verify before pinging Reviewer |
| Worker rebases from main instead of session branch | Worker must rebase from `session/<slug>`, not `main`. `main` is untouched until finalize |
| Finalize without user confirmation | `--no-ff` merge to main requires explicit user confirmation — never auto-merge |

See `log-templates/pitfall.md` for the structure of permanent pitfall entries.

## Effectiveness baseline (single empirical run, 2026-05-22)

- 3 Worker sessions, 1 Reviewer
- 9 code milestones + 1 user-accepted milestone
- ~1 hour wall time
- 0 git conflicts, 0 reverted commits
- Throughput estimated ~3x single-session

Treat this as one data point, not a guarantee. Effectiveness varies heavily with how well the project's milestones decompose into non-overlapping file regions.
