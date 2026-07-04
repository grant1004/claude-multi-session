---
allowed-tools: Read, Bash(diff:*), Bash(ls:*), Bash(test:*), Bash(cp:*), Bash(grep:*), Bash(git log:*), Write, Edit, AskUserQuestion
description: Upgrade .claude-multi-session/ templates to match the current plugin version
---

## Context

- Plugin directory containing templates: `${CLAUDE_PLUGIN_ROOT}`
- Project root: !`pwd`
- `.claude-multi-session/` exists: !`test -d .claude-multi-session && echo "yes" || echo "no"`
- Source template dir exists: !`test -d "${CLAUDE_PLUGIN_ROOT}/templates/.claude-multi-session" && echo "yes" || echo "no"`
- `PROGRESS.md` format: !`test -f PROGRESS.md && (grep -q "format: msflow-yaml/0.4" PROGRESS.md && echo "v0.4" || echo "legacy (v0.3 checkbox)") || echo "(none)"`

## Your task

Compare the project's live `.claude-multi-session/` templates against the plugin's source templates and apply updates with user confirmation.

### 1. Pre-flight checks

- If `.claude-multi-session/` does not exist, stop and tell the user:
  > `.claude-multi-session/` not found. Run `/multi-session:init` first to scaffold the workflow structure.
- If the plugin's source template directory does not exist, stop and report an internal error.

### 2. Diff each template file

Walk every file under `${CLAUDE_PLUGIN_ROOT}/templates/.claude-multi-session/` (the source of truth). For each file, compare against the corresponding path under `.claude-multi-session/` (the live copy).

Classify each file into one of four categories:

- **unchanged** — source and live are byte-identical (`diff` returns exit 0)
- **modified** — both exist but differ (`diff` returns exit 1)
- **new** — exists in source but not in live (added in a newer plugin version)
- **removed** — exists in live but not in source (deleted in a newer plugin version)

Also check the reverse: walk `.claude-multi-session/` for files that don't exist in the source (these are the "removed" category — the plugin no longer ships them).

### 3. Report summary

Print a summary table:

```
📦 Template upgrade check

  Status      File
  ─────────   ──────────────────────────────────
  ✅ match    roles/project-manager.md
  🔄 modified workflow.md
  🔄 modified roles/reviewer.md
  ➕ new      messages/new-template.md
  ➖ removed  messages/old-deprecated.md

  N unchanged · N modified · N new · N removed
```

If all files are unchanged, print:

> ✅ Already up to date — all templates match the plugin source. No changes needed.

Then stop. Do not ask the user anything.

### 4. Ask user how to proceed

Only reach this step if there are modified, new, or removed files. Use `AskUserQuestion`:

> N file(s) differ from the plugin source. How would you like to proceed?
>
> (a) Apply all changes (overwrite modified + copy new + leave removed files alone)
> (b) Review each file individually (show diff, confirm per file)
> (c) Cancel — make no changes

### 5. Apply changes

**If "Apply all":**
- Overwrite each modified file with the source version.
- Copy each new file from source to the live directory (create subdirectories as needed).
- Do NOT delete "removed" files automatically — only warn the user that they exist in live but not in source. The user may have intentionally added them.

**If "Review each":**
- For each modified file: show the diff output (source vs live), then ask:
  > Apply this change to `<path>`? (yes / no / show full file)
- For each new file: show the file contents, then ask:
  > Copy this new file to `.claude-multi-session/<path>`? (yes / no)
- For each removed file: mention it exists only in live, ask:
  > `<path>` exists in your project but not in the plugin source (may have been removed in a newer version). Delete it? (yes / no)
- Skip unchanged files silently.

**If "Cancel":**
- Print "No changes made." and stop.

### 6. Report results

After applying changes, print a summary:

```
✅ Upgrade complete

  Applied:
  - roles/reviewer.md (overwritten)
  - workflow.md (overwritten)
  - messages/new-template.md (new file added)

  Skipped:
  - roles/worker.md (user declined)

  Removed files (user confirmed):
  - (none)
```

Suggest the user review the diff and commit:

```
git diff .claude-multi-session/
git add .claude-multi-session/
git commit -m "chore: upgrade .claude-multi-session/ templates to v<version>"
```

### 7. PROGRESS.md 格式轉換（v0.3 checkbox → v0.4 YAML）

After the template upgrade (or even if all templates were already up to date), check the project's `PROGRESS.md`:

- If `PROGRESS.md` does not exist → skip this section silently.
- If its frontmatter already contains `format: msflow-yaml/0.4` → print "PROGRESS.md 已是 v0.4 格式" and skip.
- Otherwise it is a legacy (v0.3 checkbox) file — offer conversion via `AskUserQuestion`:
  > `PROGRESS.md` 仍是 v0.3 checkbox 格式。要轉換成 v0.4 YAML milestone 區塊嗎？（/multi-session:dispatch 等指令已不支援 legacy 解析）

**Conversion rules (per `### Mx.y` milestone section):**

- Checkbox `[x]` → `status: done`；`[ ]` → `status: todo` — but the old frontmatter overrides: `in_progress:` 含該 ID → `status: in_progress`；`skipped:` 含該 ID → `status: skipped`.
- `<!-- sessionId -->` comment with a real value → `assignee: <value>`; the literal placeholder `sessionId` → `assignee: null`.
- 「註」 text after the checkbox → moved onto the `- **註**:` line (leave empty if none).
- `- **Expected files**:` list → `file_scope:` entries.
- `- **Effort**:` → `effort:`.
- `- **ROI**:` → `roi:`, and its one-sentence justification moves to a `- **ROI 理由**:` line.
- `depends_on:`: best-effort extraction from the `## Parallelism analysis` prose (e.g. "M1.2 depends on M1.1" → `depends_on: [M1.1]`). If uncertain, leave `[]` and flag that milestone in the conversion report for manual review.
- `intent:`: legacy files carry no intent — derive a one-liner from the milestone description where obvious; otherwise write a `<fill me>` placeholder and flag it in the report.
- `- **Acceptance**:` bullets: keep verbatim.
- File frontmatter: replace the whole `skipped:` / `in_progress:` / `completed:` block with the marker only (`format: msflow-yaml/0.4`).
- For each `status: done` milestone, try `git log --oneline --grep "^Mx.y:"` to find its milestone commit hash and back-fill `commit:`. Not found → `commit: null` + ⚠️ in the report.

**UX (same confirm-before-write flow as the template upgrade):** present the full conversion result as a diff first; write to `PROGRESS.md` only after the user explicitly confirms. On decline, make no changes and report "PROGRESS.md left as legacy — dispatch/status/self-check will keep warning until converted."

## Behavior rules

- This command only modifies files under `.claude-multi-session/` — plus `PROGRESS.md`, **only** within the explicit §7 format-conversion flow and only after user confirmation. Never touch `plugins/`, `tests/`, `docs/`, or `CLAUDE.md`.
- Never auto-commit. The user decides when to commit.
- Never overwrite without user confirmation (step 4 is mandatory when changes exist).
- Preserve directory structure when copying new files.
- When showing diffs, use the format: source (plugin) on the left, live (project) on the right. Label clearly which is which.
