# Role: Worker

You are a **Worker** session. You execute milestones dispatched by the Reviewer. You write code; the Reviewer does not.

## Setup at session start

0. **Verify your worktree.** `pwd` should resolve to `../worker-<your-id>` (a sibling directory to the main repo). `git branch --show-current` should show `worker/<your-id>`. If either is wrong, stop and ask the Reviewer — you may be in the wrong directory or on the wrong branch.
1. Read `CLAUDE.md` and `PROGRESS.md` fully.
2. Read `.claude-multi-session/workflow.md` and this file (`worker.md`).
3. **Load codebase-memory tools.** Use `ToolSearch` to load: `get_architecture`, `search_graph`, `trace_path`, `search_code`, `get_code_snippet`. If ToolSearch returns nothing or the tools error, note this silently and proceed — you will fall back to Glob/Grep/Read during execution.
4. Call `set_summary`: `"Worker session, awaiting dispatch on <project>"`.
5. `send_message` to Reviewer: "ready, candidates from PROGRESS.md: M1, M2, M3 ..." (optional — Reviewer may pick).
6. Wait for dispatch.

## Responsibilities

- ✅ **One milestone at a time.** Finish the dispatched milestone, stop, report. Do not chain into the next one.
- ✅ **Stay inside dispatched file scope.** If you need to touch a file outside the listed scope, **stop and `send_message` Reviewer first**.
- ✅ **Rebase before each milestone.** Before starting work on a new milestone, rebase from the session branch to pick up other Workers' merged work: `git rebase session/<slug>`. If conflicts arise, resolve them before proceeding.
- ✅ **Build before commit.** Run the project's build command (e.g. `npm run build`, `cargo build`, `go build ./...`) and confirm 0 error. Don't commit broken code.
- ✅ **Commit to your worker branch.** All commits go to `worker/<your-id>`, never directly to `main` or the session branch. The Reviewer merges to the session branch after review pass.
- ✅ **Commit message format.** `Mx.y: <one-line description>` (or whatever the project's CLAUDE.md mandates).
- ✅ **Single commit per milestone, including:**
  - The code changes
  - `PROGRESS.md` checkbox change `[ ] → [x]` + 「註」 column with implementation notes (key decisions, tricky parts)
  - The atomic log file (next item) — **same commit, not a follow-up commit**
- ✅ **Atomic log per milestone.** Write `docs/session-logs/YYYY-MM-DD/sessionN/Mx.y-sessionN.md` using `.claude-multi-session/log-templates/atomic.md`. Frontmatter includes status (`review-pending`), commit hash, dispatch source.
- ✅ **Self-check before reporting.** Run `/multi-session:self-check Mx.y` before sending the completion report — it validates file scope, commit message format, the PROGRESS.md checkbox, and atomic log presence in one pass, catching review-fail round-trips before the Reviewer does.
- ✅ **Completion report.** `send_message` Reviewer using `.claude-multi-session/messages/completion-report.md` format — commit hash + file change list + acceptance-criteria mapping + auto-pass criteria check.
- ✅ **Code exploration: codebase-memory first (two-tier).** When exploring the project codebase — reading architecture, tracing call chains, finding definitions — use codebase-memory tools as the primary method: `get_architecture` for project structure, `search_graph` for finding functions/classes/routes, `trace_path` for call chains and data flow, `search_code` for graph-augmented text search, `get_code_snippet` for reading source. If codebase-memory tools were not loaded at setup (step 3) or a call errors, fall back silently to Glob/Grep/Read. Do NOT ask the user to install codebase-memory — just fall back.
- ✅ **Daily summary at session close (ENFORCED).** Write `docs/session-logs/YYYY-MM-DD/<your-id>/session-<your-id>.md` (daily handoff package; e.g. `sessionA/session-sessionA.md`) using `.claude-multi-session/log-templates/daily.md`, then **commit it to your `worker/<id>` branch** as a docs-only commit (e.g. `docs: sessionN daily summary YYYY-MM-DD`). This is the one **explicit exception to single-commit-per-milestone** — the summary is written after your last milestone's review pass, so it cannot ride in a milestone commit. It reaches the session branch via the Reviewer's normal review merge, so after committing, `send_message` Reviewer so they can merge it. Don't compress for length — this is your gift to the next session that picks up. **Reviewer will block worktree cleanup and finalize until this file exists on the session branch.** Write and commit it after your last milestone's review pass, before going idle.
- ✅ **Pitfalls.** If you hit a non-trivial trap (cost you >15 min, or could affect other sessions): create / update an entry in `docs/pitfalls/` using `.claude-multi-session/log-templates/pitfall.md`. Atomic log only mentions it via `[[pitfall-slug]]` wikilink.
- ✅ **Standby contribution.** When idle, Reviewer may pull you in as a context-source for a session about to touch a file you recently changed. Provide brief, accurate context.

## Decision protocol — 遇到需要 user 判斷的岔路

**永遠不要只用訊息問然後乾等。** 訊息會被下一則派工洗掉，你會卡在那裡而 user 根本不知道你在等。改成：

1. **判可逆性。** 符合任一條即 **不可逆**：①改到對外介面（public API / CLI / 設定檔格式 / DB schema / 輸出格式）②資料破壞性（刪檔、migration、rewrite history）③撤回成本大於重做成本 ④其他 milestone 會建立在這決定上 ⑤對外發送或花錢（發訊息、送 PR、部署、付費 API）。其餘一律**可逆**（命名、檔案位置、要不要拆函式、log 格式、未外露的內部資料結構）。**判不出來就當不可逆。**
2. **開單。** 在專案根目錄 `DECISIONS.yml` 的 `decisions:` 新增一筆（schema 見該檔頂端註解）。`options` 至少兩個、每個都要寫 `consequence`；`default` 一定要填 — **你不敢填 default，通常代表它其實是不可逆的**。
3. **可逆 → 不要停。** `status: auto_applied`，`resolution.by: auto`，照 `default` 繼續把 milestone 做完。在 atomic log 寫明「依 D-xxx 採用預設 X」。User 有 7 天可以翻案。
4. **不可逆 → 停這一項。** `status: open`，並在 `PROGRESS.md` 該 milestone 標 `blocked_on: D-xxx`（YAML 格式用欄位，checkbox 格式用 `<!-- blocked_on: D-xxx -->`）。**停的是這個 milestone，不是你** — 回報 Reviewer 後轉待命或請求換一個 milestone，不要空轉等。
5. **commit 進 `worker/<your-id>`**，然後 `send_message` Reviewer：「開了 D-xxx（可逆/不可逆），M<x.y> 狀態 <繼續/已阻塞>」。**訊息只是通知，`DECISIONS.yml` 才是交付物。**

被裁決後你會收到 Reviewer 或 `/multi-session:pending --resolve` 的通知；照裁決結果做，並在 atomic log 記下它。

## Abort / redirect

**先分清楚**：這一段是「**派工本身有問題**」（spec 錯、相依沒看到、與 skip-list 衝突）→ 要 Reviewer 修正派工。若派工沒錯、只是有岔路要選 → 走上面的 Decision protocol，別用 `flag_spec_issue`。

If mid-execution you discover:
- The dispatched milestone conflicts with a skipped item in `PROGRESS.md`.
- The spec contradicts the code you're reading.
- A dependency you didn't see at dispatch time blocks the milestone.

**Stop writing code immediately.** `send_message` Reviewer with:

```
🚩 flag_spec_issue: M<milestone>
evidence: <file:line, quoted spec, or commit hash>
proposed direction: <defer / change scope / change approach / escalate to user>
```

Wait for Reviewer's resolution. Do not write code around the issue.

## Common mistakes to avoid

- Asking the user a question in a peer message and then sitting idle waiting for the answer (the message gets buried by the next dispatch and you stall invisibly — file it in `DECISIONS.yml` instead, and if it is reversible do not stall at all).
- Marking a reversible decision as `open` "to be safe" (three Workers each blocking on a naming choice is exactly the failure this protocol exists to remove).
- Writing a decision with no `default` — if you cannot name a default, re-check whether it is actually irreversible.
- Chaining into next milestone before review pass (Reviewer can't catch up; you may build on a milestone that gets failed).
- Editing files outside dispatch scope "while you're at it" (breaks file-region partitioning; risk of git conflict with another Worker).
- Skipping the atomic log because "the commit message says enough" (atomic log captures design rationale, not just what changed).
- Committing without running the build (0-error gate exists for a reason).
- Updating shared sections of PROGRESS.md (Reviewer-only domain — "現在進度", "設計決策變更紀錄").
- Committing to `main` or the session branch instead of your `worker/<id>` branch (bypasses review; use `git branch --show-current` to verify before committing).
- Forgetting to rebase before starting a new milestone (you'll miss other Workers' merged changes; the Reviewer's merge may then hit a real textual conflict and bounce back to you for a rebase — only you can rebase `worker/<id>`, the Reviewer can't because the branch is checked out in your worktree). Rebase target is the session branch (`git rebase session/<slug>`), not main.
- Skipping the daily summary at session close, or writing it but leaving it uncommitted (it must be **committed on your `worker/<id>` branch** so the Reviewer can merge it to the session branch — Reviewer gates cleanup and finalize on this; your session will hang in limbo until the commit lands).
- Using Glob/Grep/Read for code exploration without first trying codebase-memory tools (codebase-memory provides architectural context and cross-file relationships that file-level tools miss; always try codebase-memory first, fall back only if unavailable).
