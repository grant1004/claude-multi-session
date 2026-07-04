---
allowed-tools: Read, Bash(git:*)
description: Print a concise status dashboard from PROGRESS.md — current phase, milestone table, counts
---

## Context

- Project root: !`pwd`
- `PROGRESS.md` exists: !`test -f PROGRESS.md && echo "yes" || echo "no (run /multi-session:audit first)"`

## Your task

Read `PROGRESS.md` and print a concise status dashboard (~30 lines max). This is a read-only command — do not edit any files or send peer messages.

### 1. Pre-flight

If `PROGRESS.md` does not exist, tell the user to run `/multi-session:audit` first and stop.

### 2. Read and parse

Read `PROGRESS.md` in full. First detect the format:

- **v0.4**: frontmatter contains the `format: msflow-yaml/0.4` marker → parse each `### Mx.y` section's fenced `yaml` block: `status:` (todo / in_progress / blocked / done / skipped) and `assignee:`.
- **Legacy (no marker)**: fall back to the old parsing rules — checkbox `[x]` = completed, `[ ]` = remaining, `in_progress:` / `skipped:` frontmatter lists, session from the `<!-- sessionId -->` comment. Print at the top of the output: `⚠️ legacy 格式 — 跑 /multi-session:upgrade 轉換成 v0.4`.

Then extract:

- **Phase**: from the `## 現在進度` line (e.g. "audit phase complete", "dispatching", "wrap-up")
- **Milestones**: each `### Mx.y` section — ID and description from the heading; status and assigned session as above
- **Decision changelog**: note count of entries (don't dump them)

### 3. Print dashboard

Output in this format (adapt to actual data — don't pad empty sections):

```
📊 Multi-session status — <project name>

Phase: <phase from 現在進度>

Milestones:
  ID     Description                                          Status   Session
  ─────  ───────────────────────────────────────────────────   ──────   ───────
  M1.1   Add .gitignore for repo hygiene                      ✅       ta07g674
  M2.1   Replace WPF examples in templates                    ⬜       —
  M3.1   Add bash/zsh launcher script                         🔄       20c59hcc
  ...

Counts: N done · N in_progress · N todo · N blocked · N skipped
Decisions logged: N

Skipped: (none)
```

Rules for the status column:
- `✅` — `status: done`
- `🔄` — `status: in_progress`
- `⬜` — `status: todo`
- `⛔` — `status: blocked`
- `⏭️` — `status: skipped`

The Session column shows each milestone's `assignee:` (`—` if null). If any milestones have `status: skipped`, list their IDs on the Skipped line. Otherwise print `(none)`.

### 4. Stop

Print the dashboard and stop. Do not suggest next actions, do not offer to dispatch, do not edit files.

## Behavior rules

- This command is informational only. Never write, edit, or create files.
- Never send peer messages. Never call `set_summary`.
- If `PROGRESS.md` has unexpected format (no frontmatter, no milestones section), print what you can parse and note the anomaly — don't error out.
- Keep total output under 30 lines. If there are many milestones, abbreviate descriptions to fit.
