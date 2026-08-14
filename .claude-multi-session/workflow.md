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
- **`session/<YYYY-MM-DD>-<slug>`**: created by the Reviewer (via audit) from `main`. The Reviewer stays checked out on this branch for the whole run — `PROGRESS.md` and every state update to it (`in_progress:` / `completed:` frontmatter, 「現在進度」 line, decision changelog) is committed here, never left uncommitted and never committed on `main`. All Worker milestones accumulate here via `--ff-only` merges. Merged back to `main` with `--no-ff` when the session concludes.
- **`worker/<id>`**: one per Worker, branched from the session branch. Workers commit here; Reviewer merges to session branch after review pass.

## Roles at a glance

| Role | Writes code? | Maintains `PROGRESS.md`? | Reads | Writes log | Code exploration |
|---|---|---|---|---|---|
| Reviewer | No | `## 現在進度` line only | All worker commits | `docs/review-logs/YYYY-MM-DD.md` | codebase-memory → `git diff` |
| Worker | Yes (own milestone only) | Own checkbox + 「註」 | Own dispatch + own diff | `docs/session-logs/YYYY-MM-DD/sessionN/Mx.y-sessionN.md` + `session-N.md` | codebase-memory → Glob/Grep/Read |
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
                       (one milestone each, with explicit "don't touch X/Y/Z" list)
                           │
[Execute]              worker writes code in own worktree → build 0 error
                       → commit to worker/<id> branch → send_message done
                           │
[Review]               Reviewer reads `git log session/<slug>..worker/<id> --stat` + `git diff`
                       → pass: git checkout session/<slug> && git merge --ff-only worker/<id>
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
2. Confirms the new milestone's expected files **do not overlap** any other in-flight milestone.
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

## Design-decision skip-list

`PROGRESS.md` MUST contain a machine-readable skipped-milestones list (YAML frontmatter or a fenced block):

```yaml
skipped:
  - M9.2  # 2026-05-14 user decided to defer, see <log link>
  - M9.3
```

**Reviewer dispatches → check the skip list first.** Don't rely on Worker catching a "wait, isn't this skipped?" moment.

If a skipped item needs to be un-skipped: Reviewer asks user → user confirms → Reviewer updates skip-list and writes an entry in `PROGRESS.md` "設計決策變更紀錄 / Decision changelog" section before dispatching.

## 決策佇列 / Decision queue

**問題**：Worker 需要 user 判斷時，如果只用一則訊息問，訊息流是 LIFO 且無狀態的 — 下一則派工就把問題推出視窗，於是「那邊做一半在等結論、這邊也在等、再一個派工把全部待決策洗到後面被遺忘」。三個 Worker 併行時這是必然，不是意外。

**解法**：決策不是一則訊息，是一個**物件** — 有 id、有狀態、有歸屬，寫進專案根目錄的 `DECISIONS.yml`（schema 與範例見該檔頂端註解）。

### 可逆 / 不可逆判準（Worker 自判，這是整套機制的核心）

只做佇列，是把「三個人排隊等你」變成「三個人排好隊等你」。真正要壓低的是**阻塞發生率**：

符合**任一**條 → `irreversible`：

1. **對外承諾** — public API、CLI 介面、設定檔格式、DB schema、輸出檔格式
2. **資料破壞性** — 刪檔、資料 migration、rewrite git history
3. **撤回成本 > 重做成本** — 改回來比當初做掉還貴
4. **跨 milestone 擴散** — 其他 milestone 會建立在這個決定上
5. **對外發送 / 花錢** — 發訊息、送 PR、部署、呼叫付費 API

其餘一律 `reversible`：命名、檔案位置、要不要拆函式、log 格式、內部資料結構（未外露）、測試放哪。

**判不出來時預設 `irreversible`（停下來問）** — 判錯而自走的代價不對稱。

### 流程

```
                     ┌─ reversible ──→ auto_applied ──(user 翻案)──→ superseded
raise (Worker)  ──→ ─┤                      │
                     └─ irreversible ─→ open ┴─(user 裁決)─→ resolved
```

- **Worker 開單**：在 `DECISIONS.yml` 新增一筆（必附 `options` 與 `default`）→ commit 到 `worker/<id>` → `send_message` 通知 Reviewer。**訊息只是通知，檔案才是交付物** — 訊息會被洗掉，檔案不會
- **可逆 → 不停工**：`status: auto_applied`，照 `default` 繼續做，並在 atomic log 寫明依據哪一筆 decision
- **不可逆 → 停工**：`status: open`，該 milestone 標 `blocked_on: <id>`，Worker 轉去做別的或待命
- **User 裁決**：`/multi-session:pending --resolve <id> <key>` → 回寫 `resolution` → 自動通知原 Worker 解除阻塞
- **翻案**：不改舊筆，開新一筆 `supersedes: <舊 id>`，Reviewer 另排 revert milestone。誤判軌跡要留著

**沒有時間 timeout。** timeout 假設 user 一定在線，半夜跑就變成「因為你在睡覺所以自動決定了」。分流依據只有可逆性。

### 派工 gate（Reviewer）

`/multi-session:dispatch` 讀 `DECISIONS.yml`：有 open 就把清單頂在派工訊息**最上面**（連 onboarding pre-block 都在它下面）；達到 `gate_threshold` 就擋住派工。預設 `999`＝只提醒不擋 — 第一版判錯就是整條產線停住，寧可先吵。跑順了再收緊到 3。

**專案沒有 `DECISIONS.yml` ＝ 功能未啟用**，所有指令視同 0 筆照常運作（`/multi-session:upgrade` 會補檔）。

## Abort / redirect protocol

**與決策佇列的分界**：這裡處理的是「**派工本身有問題**」（spec 錯了、相依沒看到、跟 skip-list 打架）— 要 Reviewer 修正派工。若只是「**有岔路要選**」而派工本身沒錯，走上面的決策佇列，不要用 `flag_spec_issue`（那會讓 Reviewer 以為要重派工）。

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

With worktree isolation, each Worker edits `PROGRESS.md` in their own worktree — no more shared-working-tree race conditions (see [[progress-md-race]]). However, write-ownership rules remain as defense-in-depth:

- **`現在進度 / current` line** — Reviewer-only. Workers do not edit this line.
- **Worker checkbox + 「註」** — each Worker only edits the row(s) for their own milestone. The dispatch message must make ownership clear.
- **Skip-list / Decision changelog** — Reviewer-only.

The Reviewer's `git merge --ff-only` integrates each Worker's `PROGRESS.md` edits into the session branch one at a time, so conflicts surface at merge time (fixable) rather than silently corrupting data.

**Milestone checkbox line (machine-readable state).** The first line under each `### Mx.y` heading in `PROGRESS.md` is:

```
- [ ] <!-- sessionId --> 「註」
```

The audit writes it unchecked with a placeholder comment. On completion the Worker flips `[ ] → [x]`, replaces `sessionId` with their actual session ID, and appends implementation notes after 「註」. `/multi-session:dispatch`, `/multi-session:status`, and `/multi-session:self-check` all parse this line — a milestone without it is invisible to the tooling.

**Reviewer commits on the session branch.** The Reviewer stays checked out on `session/<slug>` and commits every PROGRESS.md state update (`in_progress:` / `completed:` frontmatter, 「現在進度」 line, decision changelog) there as it happens. Never leave these edits uncommitted — an uncommitted `PROGRESS.md` blocks `git checkout` / merge operations, and committing them on `main` would violate the "main untouched" invariant.

## Standard pitfalls (and what to do)

| Pitfall | Mitigation |
|---|---|
| Reviewer dispatches a skipped milestone | Reviewer must check skip-list before every dispatch |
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
