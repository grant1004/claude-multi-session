# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.5.0] - 2026-08-14

Decision queue — blocking user-decisions become files instead of chat messages.

The problem it solves: with several Workers running, a question that needs the user's
judgement was expressed as a peer message. Message flow is LIFO and stateless, so the
next dispatch pushed the question out of view and it was forgotten — while the Worker
that asked it sat blocked, invisibly. Multiple Workers could be stalled at once with no
way to see how many.

> Version note: `0.4.0` is reserved for the unmerged `feat/yaml-milestone-format` branch,
> so this release takes `0.5.0` to avoid a collision.

### Added

- `/multi-session:pending` — read-only dashboard of decisions waiting on the user (oldest
  first, with how long each has blocked and which milestone it holds), plus recently
  auto-applied ones inside the revert window. `--resolve <id> <key>` writes the ruling,
  commits, and messages the Worker that raised it; `--revert <id>` supersedes an
  auto-applied decision with a new open one rather than rewriting the original record.
- `templates/DECISIONS.yml` — the queue itself, copied to the project root by
  `/multi-session:init`. Each entry carries id, raiser, milestone, reversibility, options
  with consequences, a default, and a status (`open` / `auto_applied` / `resolved` /
  `superseded`). Top-level `gate_threshold` (default `999`) and `revert_window_days`
  (default `7`) are tunable per project.
- Decision protocol in `roles/worker.md` and `workflow.md`: a five-rule reversibility test
  (external commitment / data-destructive / undo costlier than redo / other milestones
  build on it / sends outward or spends money — default to irreversible when unsure).
  Reversible decisions are recorded and the default applied **without stopping work**;
  only irreversible ones block, and they block the milestone rather than the Worker.
  There is deliberately no time-based timeout: a timeout assumes the user is awake.
- `tests/validate-templates.sh` checks 9 and 10 — the template keeps its top-level keys,
  and every file in the chain (worker raises → queue holds → pending lists → dispatch
  gates) still references `DECISIONS.yml`.

### Changed

- `/multi-session:dispatch` re-surfaces the queue: while decisions are open, the generated
  dispatch message opens with a ⏸ block listing them, above even the onboarding pre-block,
  so each dispatch pushes old questions up instead of burying them. At or above
  `gate_threshold` open decisions it refuses to generate a dispatch at all. Milestones
  carrying `blocked_on` pointing at a still-open decision are excluded from the
  dispatchable list (both the YAML key and the checkbox-era `<!-- blocked_on: -->` comment
  are recognised, since the milestone-format migration has not landed).
- `/multi-session:status` prints one `⏸ Pending decisions` line; detail stays in `pending`.
- `/multi-session:upgrade` now backfills `DECISIONS.yml` when it is missing. This is a
  deliberate scope change — upgrade previously wrote nothing outside `.claude-multi-session/`,
  and the queue lives at the project root. The exception is **create-only**: an existing
  `DECISIONS.yml` is never overwritten, not even with confirmation, because it holds live
  pending decisions.
- `roles/reviewer.md`: the Reviewer carries the queue (surface it on every dispatch, never
  answer a decision on the user's behalf, and schedule a real revert milestone when the
  user overturns an already-applied default).
- `messages/completion-report.md`: Workers report the decisions they opened, including
  auto-applied ones — a default can only be overturned by a user who was told about it.

### Compatibility

Not breaking. A project with no `DECISIONS.yml` behaves exactly as it did on 0.3.0: the
gate counts zero, `status` omits its line, and `pending` prints "not enabled" instead of
erroring. `PROGRESS.md` structure is unchanged; `blocked_on` is optional.

## [0.3.0] - 2026-06-10

### Added

- `/multi-session:upgrade` command — diff live `.claude-multi-session/` against plugin source, apply updates with user confirmation (apply all / review each / cancel)
- `/multi-session:dispatch` command — Reviewer dispatch helper with automatic file-region conflict detection, "don't touch" list auto-generation, first-dispatch heuristic, and pre-filled dispatch message output
- `/multi-session:self-check` command — Worker pre-commit validation of auto-pass criteria (file scope, commit message format, PROGRESS.md checkbox, atomic log existence) with pre/post-commit auto-detection
- `/multi-session:review` command — Reviewer review helper: reads git diff, compares per-criterion against acceptance criteria with evidence linking, generates review verdict message, optional `git merge --ff-only` on pass
- `tests/validate-templates.sh` — template structure validation script (8 checks): command frontmatter, init.md copy-list, WPF regression guard, role headings, message code blocks, log-template frontmatter, atomic.md branch-name regression guard, cross-file `worker/<id>` branch consistency
- `.github/workflows/validate.yml` — CI workflow running template validation + root-vs-source drift guard on push to main and PRs

### Changed

- **BREAKING**: Branch-based session lifecycle. Audit now creates a `session/<YYYY-MM-DD>-<slug>` branch from main. Workers operate on `worker/<id>` sub-branches (was `session/<id>` from main). Reviewer merges workers → session branch (--ff-only). Session → main (--no-ff) at finalize. Main is never directly committed to during a multi-session workflow.
- All templates, commands, and docs updated for branch-based model: workflow.md state machine + ASCII diagram, reviewer.md responsibilities + finalize step, worker.md rebase/commit targets, dispatch/review-pass/completion-report templates, audit/dispatch/review/self-check commands, QUICKSTART.md flow
- codebase-memory MCP integrated across all workflow phases: `worker.md` setup + responsibilities (two-tier: try → fallback), `workflow.md` roles table with "Code exploration" column + tooling note, `dispatch.md` template onboarding step 6, dispatch command (hidden dependency detection via `trace_path`, enriched hints via `search_graph`), review command (impact radius analysis via `trace_path`, criterion evaluation via `get_code_snippet`)
- `reviewer.md` setup flow now branches on project state: no PROGRESS.md → audit, uncompleted milestones → resume, all completed → ask user for next phase or close out. Also distinguishes new vs returning Workers in onboarding step.
- Added daily summary enforcement gate: Reviewer must verify `session-N.md` exists before worktree cleanup. `workflow.md` state machine now has `[Verify logs]` step between `[Wrap up]` and `[Cleanup]`. `completion-report.md` includes daily summary status field. `worker.md` marks daily summary as ENFORCED with warning that Reviewer blocks cleanup.
- Synced root `.claude-multi-session/` templates to match v0.2.0 plugin source (10 files updated, resolving v0.1.0 drift)

### Fixed

- dispatch command now generates messages matching `dispatch.md` template: rule 6 (acceptance criteria tests), onboarding step 6 (codebase-memory), auto-pass criteria section for 🤖-marked milestones
- review command post-review actions aligned with `review-pass.md` template order (5 steps, added "dispatch next" step)
- `roll-call.md` stale claim that no dispatch command exists — rewritten to reference `/multi-session:dispatch`
- `daily.md` broken wikilink `[[progress-md-race-condition]]` → `[[progress-md-race]]`; removed reference to nonexistent PROGRESS.md "卡關紀錄" section
- `README.md` scripts path corrected; `CHANGELOG.md` QUICKSTART step count corrected
- `QUICKSTART.md` §7c duplicate "From there the Reviewer drives" paragraph merged; added `/multi-session:dispatch` mention
- `dispatch.md` template synced rule 7 (rebase main) from dispatch command; header updated "all six" → "all seven required"
- Review-fix batch: purged `session/<id>` branch-name residue from templates/commands (workers commit to `worker/<id>`), corrected PROGRESS.md commit flow, aligned reviewer branch convention, fixed CI drift guard dead code (`diff` under `bash -e` never reached the error message), shell syntax fixes, replaced `pkill bun` advice with targeted broker-PID kill in QUICKSTART, completed README command reference

## [0.2.0] - 2026-05-26

### Added

- Git worktree + per-worker branch isolation model — each Worker gets a dedicated worktree (`../worker-<id>` path, `session/<id>` branch), Reviewer merges via `--ff-only` after review pass (prevents PROGRESS.md race condition, see `docs/pitfalls/progress-md-race.md`)
- `/multi-session:status` slash command — read-only dashboard showing current phase, milestone table with status icons, and counts
- `docs/pitfalls/progress-md-race.md` — pitfall entry documenting the shared-worktree race condition discovered during Wave 1–2
- ADR-001 (`docs/adr/001-audit-redesign.md`) — audit redesign decision record: grill phase, codebase-memory MCP three-tier integration, catchup vs new-project auto-mode, embedded test specs

### Changed

- **BREAKING**: Workflow now requires per-worker git worktrees. Projects scaffolded with v0.1.0 must opt in by switching to the new dispatch flow (Reviewer creates worktree + branch before first dispatch to each Worker).
- Updated `workflow.md` state machine with worktree lifecycle: create worktree+branch at dispatch, execute on worker branch, merge to main on review pass, cleanup on session close
- Updated `reviewer.md` and `worker.md` role definitions for worktree setup, branch-based commits, and rebase-before-milestone flow
- Updated `dispatch.md` and `review-pass.md` message templates for per-worker branch workflow
- Updated `atomic.md` log template with `branch:` frontmatter field and branch-based compliance check
- Redesigned `/multi-session:audit` per ADR-001: mandatory grill phase via AskUserQuestion (5 user-intent questions), automatic catchup-vs-new-project mode detection from git history, codebase-memory MCP integration (try → ask → fallback), test spec embedded directly in acceptance criteria

### Fixed

- Aligned worktree path convention in `docs/pitfalls/progress-md-race.md` example with `reviewer.md` / `dispatch.md` (`../worker-<id>` instead of `.worktrees/<id>`)

## [0.1.0] - 2026-05-25

### Added

- Initial plugin scaffolding: manifest, MIT license, README, `/multi-session:init` command
- Role definitions (Reviewer, Worker, Project Manager), message templates (dispatch, completion-report, review-pass), log templates (atomic, daily, reviewer-master, pitfall), and workflow state machine
- QUICKSTART.md — zero-baseline Windows setup guide (steps 1-9)
- `claude-peers.ps1` PowerShell launcher script with `-id` flag and env var passthrough
- `.claude-plugin/marketplace.json` for `/plugin marketplace add` resolution
- `/multi-session:audit` and `/multi-session:roll-call` slash commands
- `/multi-session:bootstrap` command with onboarding pre-check on audit/roll-call
- `docs/.obsidian/` directory so `docs/` opens as an Obsidian vault out of the box
- Mandatory git pre-check on `/multi-session:init` with offer to run `git init` when missing
- `.gitignore` covering OS files, Obsidian workspace state, `node_modules/`, and editor configs
- `claude-peers` bash/zsh launcher script for macOS/Linux (mirrors PowerShell launcher behavior)

### Changed

- Restructured plugin from repo root into `plugins/claude-multi-session/` subdirectory
- Baked onboarding flow into audit and dispatch commands (per user feedback — removed separate bootstrap requirement)
- Replaced WPF-specific examples in all templates with framework-agnostic ones (env-var-shadow, Redis cache, REST API patterns)
- Scaffolded multi-session workflow documentation and PROGRESS.md audit structure

### Fixed

- Dropped redundant `[Alias('id')]` in PowerShell launcher that conflicted with case-insensitive parameter matching
- Switched marketplace manifest source from string path to `git-subdir` object form (required by plugin resolver)
- Made git context commands in audit tolerate empty or non-git repositories without erroring
