---
allowed-tools: Read, Write, Edit, Bash(git:*), Bash(test:*), mcp__claude-peers__send_message, mcp__claude-peers__list_peers
description: List decisions waiting on the user (and recently auto-applied ones), or resolve one with --resolve
---

## Context

- Project root: !`pwd`
- `DECISIONS.yml` exists: !`test -f DECISIONS.yml && echo "yes" || echo "no"`
- `PROGRESS.md` exists: !`test -f PROGRESS.md && echo "yes" || echo "no"`
- Arguments: `$ARGUMENTS`

## Your task

Show every decision that is blocking someone, so the user can see at a glance how many
things are waiting on them. This exists because a decision expressed as a chat message
gets pushed out of view by the next dispatch and is forgotten while a Worker sits idle.

**Default mode is read-only.** Only `--resolve` and `--revert` write files.

### 1. Pre-flight

If `DECISIONS.yml` does not exist, print exactly this and stop — **do not error, do not
create the file**:

> ⏸ Decision queue not enabled in this project. Run `/multi-session:upgrade` to add
> `DECISIONS.yml`, or `/multi-session:init` for a fresh project.

This graceful degradation matters: projects scaffolded before the decision queue existed
must keep working unchanged.

### 2. Parse arguments

| Argument form | Mode |
|---|---|
| (none) | **list** — read-only dashboard |
| `--resolve <id> <key> [note]` | **resolve** — user has decided |
| `--revert <id>` | **revert** — user overturns an auto-applied decision |

Anything else: print the three forms above and stop.

### 3. List mode

Read `DECISIONS.yml`. Also read `PROGRESS.md` if present, but **only** to look up
milestone descriptions for display — never modify it here.

Group decisions by `status`:

- **open** — waiting on the user, blocking. Sort oldest-first (the whole point is that
  old ones must not sink).
- **auto_applied** — reversible decisions the Worker already acted on, within
  `revert_window_days` of `resolution.at`. Older ones are omitted from the display but
  stay in the file.
- **resolved** / **superseded** — count only, do not list.

Compute "卡多久" as now minus `raised_at`, rendered as `2h13m` / `3d4h`.

Print (adapt to real data; omit empty sections):

```
⏸ Pending decisions — <project basename>

等你裁決 (open — 會擋住 milestone):
  D-2026-08-14-01  M2.1  sessionA  卡 2h13m
    設定檔格式用 INI 還是 TOML
    A) 維持 INI          — 不需 migration，但巢狀結構要自己攤平
    B) 換 TOML           — 結構乾淨，但需寫 migration
    建議: A

已自走，可翻案 (auto_applied — 近 7 天):
  D-2026-08-14-02  M1.4  sessionB  → 採用預設 A (ISO8601 含時區)

Counts: 1 open · 1 auto_applied · 5 resolved · 0 superseded
被 decision 擋住的 milestone: M2.1
解法: /multi-session:pending --resolve D-2026-08-14-01 A
```

If there are no open and no in-window auto_applied decisions, print
`✅ 沒有待決策事項。` plus the counts line, then stop.

### 4. Resolve mode (`--resolve <id> <key> [note]`)

1. Find the decision by `id`. Not found → list the valid open ids and stop.
2. Status must be `open`. If it is `auto_applied`, tell the user to use `--revert`
   instead. If already `resolved`, show the existing resolution and stop.
3. `<key>` must match one of `options[].key`. Otherwise list the valid keys and stop.
4. Write into that decision:
   - `status: resolved`
   - `resolution.chosen: <key>`, `resolution.by: <user>`, `resolution.at: <now, ISO8601 with offset>`,
     `resolution.note: <note or null>`
5. **Preserve everything else in the file byte-for-byte** — comments, key order, the
   commented example block. Edit the specific lines; do not re-serialize the YAML.
6. Commit on the current branch:
   `git add DECISIONS.yml && git commit -m "decision: resolve <id> -> <key>"`
7. Notify the Worker that raised it: `send_message` to `raised_by` with the decision id,
   the chosen option, the note, and "you can resume `<milestone>`". If that peer is not
   in `list_peers`, say so in the output — the Worker session is gone and someone must
   re-dispatch the milestone.
8. Remind the user (do not do it automatically): if the milestone carries `blocked_on`,
   it should be cleared in `PROGRESS.md` before re-dispatch. `PROGRESS.md` milestone
   state is the Reviewer's domain; this command does not write it.

### 5. Revert mode (`--revert <id>`)

The decision was auto-applied under the reversible rule and the user disagrees. **Do not
rewrite history** — the record of what was actually done stays true:

1. Target must have `status: auto_applied`. Otherwise explain and stop.
2. Set the target's `status: superseded`. Leave its `resolution` block untouched.
3. Append a **new** decision that copies `title` / `question` / `options` / `milestone`
   from the target, with a fresh id (`D-<today>-<next seq>`), `raised_by: user`,
   `raised_at: <now>`, `status: open`, and `supersedes: <target id>`.
4. Commit: `git add DECISIONS.yml && git commit -m "decision: revert <id>, superseded by <new id>"`
5. Print a warning the Reviewer must act on:
   > ⚠️ `<target id>` 的原方案已經被實作了。翻案需要一個 revert/adjust milestone 才能真正改回來 — 請 Reviewer 排進 PROGRESS.md。
6. `send_message` the Reviewer peer (if identifiable) with the same warning.

## Behavior rules

- List mode never writes any file and never sends peer messages.
- Never write `PROGRESS.md` from this command — milestone state belongs to the Reviewer
  (`/multi-session:dispatch`, `/multi-session:review`). This command owns `DECISIONS.yml` only.
- Never auto-create `DECISIONS.yml`. Missing file means "feature not enabled here",
  which is a valid state, not an error.
- Never invent a resolution. `--resolve` requires an explicit option key from the user.
- Keep list output under ~30 lines. With many open decisions, show the 5 oldest and print
  `... 還有 N 筆，完整清單見 DECISIONS.yml` — an explicit truncation notice, never a silent one.
- Malformed `DECISIONS.yml`: print what parsed, name the entries that did not, and do not
  write anything.
