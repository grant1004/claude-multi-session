# Quickstart

For a fresh machine where only Claude Code is installed. End state: you can run `/multi-session:init` in any project and spin up parallel Worker sessions with `claude-peers -id <name>`.

Estimated time: ~15 minutes.

## Prerequisites you'll install

1. **Bun** (JS runtime, needed by `claude-peers-mcp`)
2. **Git** (likely already there — verify)
3. **claude-peers-mcp** (peer messaging MCP server, patched fork)
4. **claude-multi-session** (this plugin)
5. **claude-peers launcher** (`claude-peers.ps1` on Windows, `claude-peers` on macOS/Linux — shipped in this plugin's `scripts/`)

## 1. Install Bun

### Windows (PowerShell)

```powershell
powershell -c "irm bun.sh/install.ps1 | iex"
```

Restart PowerShell, then verify:

```powershell
bun --version
```

If `bun` is not recognized, add `%USERPROFILE%\.bun\bin` to `PATH` manually (Bun installer usually does this, but a session restart is needed for it to apply).

### macOS / Linux (bash/zsh)

```bash
curl -fsSL https://bun.sh/install | bash
```

Restart your shell (or `source ~/.bashrc` / `source ~/.zshrc`), then verify:

```bash
bun --version
```

## 2. Verify Git

```sh
git --version
```

If not installed:
- **Windows**: download from <https://git-scm.com/download/win> and install with defaults
- **macOS**: `xcode-select --install` (installs Git as part of Command Line Tools), or `brew install git`
- **Linux**: `sudo apt install git` (Debian/Ubuntu), `sudo dnf install git` (Fedora), or your distro's package manager

## 3. Install claude-peers-mcp (patched fork)

The upstream `louislva/claude-peers-mcp` has two issues this workflow depends on fixing:

- **Windows broker bug** — the broker daemon doesn't auto-spawn (see [PR #62](https://github.com/louislva/claude-peers-mcp/pull/62))
- **No user-supplied peer ID** — `list_peers` shows opaque 8-char random IDs instead of nicknames like `reviewer` / `sessionA`

Both fixes live in the `feat/desired-peer-id` branch of `grant1004/claude-peers-mcp` (which is built on top of the Windows fix branch).

### Windows (PowerShell)

```powershell
cd $HOME
git clone https://github.com/grant1004/claude-peers-mcp.git
cd claude-peers-mcp
git checkout feat/desired-peer-id
bun install
```

Register the MCP server with Claude Code (user scope, so it works in any project):

```powershell
claude mcp add --scope user claude-peers bun "$HOME\claude-peers-mcp\server.ts"
```

### macOS / Linux (bash/zsh)

```bash
cd ~
git clone https://github.com/grant1004/claude-peers-mcp.git
cd claude-peers-mcp
git checkout feat/desired-peer-id
bun install
```

Register the MCP server:

```bash
claude mcp add --scope user claude-peers bun ~/claude-peers-mcp/server.ts
```

### Verify (all platforms)

```sh
claude mcp list
```

You should see `claude-peers` listed without a ✗ Failed-to-connect status. If you see ✗ on the first try, kill the orphan **broker** process — and only that one. The broker is shared by every session on the machine, so **never kill `bun` by name** (`pkill bun` / Task Manager "end all bun") — that would take down other live Reviewer/Worker sessions. Find the specific PID via the broker's port (7899):

- **Windows**: `Get-NetTCPConnection -LocalPort 7899 | Select-Object -ExpandProperty OwningProcess | Sort-Object -Unique | ForEach-Object { Stop-Process -Id $_ }`
- **macOS/Linux**: `kill $(lsof -ti TCP:7899 -sTCP:LISTEN)` (the `-sTCP:LISTEN` filter matters — a bare `lsof -ti :7899` also matches clients *connected* to the broker, i.e. your live sessions)

Then try opening Claude Code again.

## 4. Install the claude-multi-session plugin

Platform-neutral — same commands everywhere:

```sh
claude /plugin marketplace add grant1004/claude-multi-session
claude /plugin install claude-multi-session
```

(If the slash-command form doesn't work in your terminal, open Claude Code and run `/plugin marketplace add grant1004/claude-multi-session` then `/plugin install claude-multi-session` inside it.)

Verify `~/.claude/settings.json` has:

```json
"enabledPlugins": {
  ...,
  "claude-multi-session@<source>": true
}
```

## 5. Install the `claude-peers` launcher

The plugin ships two launcher scripts in `scripts/` — pick the one for your OS. Both wrap `claude` with the right flags and the `CLAUDE_PEERS_PEER_ID` env var.

### Windows (PowerShell)

#### 5a. Put the script in your PATH

Easiest: copy it to a directory already in `PATH`. Most setups use `%USERPROFILE%\bin` (create it if missing):

```powershell
$bin = "$HOME\bin"
if (-not (Test-Path $bin)) { New-Item -ItemType Directory $bin | Out-Null }
# Locate the installed plugin (the path depends on your marketplace source);
# easiest is to clone the repo too if you don't want to dig:
git clone https://github.com/grant1004/claude-multi-session.git "$HOME\claude-multi-session"
Copy-Item "$HOME\claude-multi-session\scripts\claude-peers.ps1" $bin
```

#### 5b. Ensure `~/bin` is in PATH and `.PS1` runs without `.ps1`

PowerShell will execute `~/bin/claude-peers.ps1` as `claude-peers` only if:
1. `~/bin` (or wherever you put the script) is on `PATH`
2. `PATHEXT` includes `.PS1`

Check `PATH`:

```powershell
$env:PATH -split ';' | Select-String 'bin'
```

If `~/bin` is missing, add it (per-user, permanent):

```powershell
[Environment]::SetEnvironmentVariable(
  'PATH',
  "$([Environment]::GetEnvironmentVariable('PATH','User'));$HOME\bin",
  'User'
)
```

Check `PATHEXT`:

```powershell
$env:PATHEXT
```

If `.PS1` is missing, add it:

```powershell
[Environment]::SetEnvironmentVariable(
  'PATHEXT',
  "$([Environment]::GetEnvironmentVariable('PATHEXT','User'));.PS1",
  'User'
)
```

**Restart PowerShell** for both changes to apply.

### macOS / Linux (bash/zsh)

#### 5a. Put the script in your PATH

Copy the extensionless bash launcher to a directory on your `PATH` (e.g. `~/.local/bin` or `~/bin`):

```bash
mkdir -p ~/.local/bin
# Clone the repo if you haven't already:
git clone https://github.com/grant1004/claude-multi-session.git ~/claude-multi-session
cp ~/claude-multi-session/scripts/claude-peers ~/.local/bin/
chmod +x ~/.local/bin/claude-peers
```

#### 5b. Ensure the directory is on PATH

Check if `~/.local/bin` is already on your `PATH`:

```bash
echo "$PATH" | tr ':' '\n' | grep -E '(local/bin|~/bin)'
```

If not, add it to your shell config:

```bash
# For bash (~/.bashrc):
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc

# For zsh (~/.zshrc):
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

### Verify (all platforms)

```sh
claude-peers -id reviewer
```

Inside the spawned Claude Code, call `list_peers` — you should see the peer registered with `id: reviewer` (not a random string).

## 6. First project setup

Platform-neutral from here on — commands work the same on all platforms.

Pick a real project to try this on (or `mkdir test-multi-session` for a sandbox).

```sh
cd <project root>
claude
```

Inside Claude Code:

```
/multi-session:init
```

This will:
- Create `.claude-multi-session/` with role definitions, message templates, and log templates
- Create `docs/session-logs/`, `docs/review-logs/`, `docs/pitfalls/` (empty, with `.gitkeep`)
- Create `docs/.obsidian/` so you can open `docs/` as an Obsidian vault (log templates use wikilink syntax — see §0 below)
- Append a "Multi-session parallel workflow" section to your project's `CLAUDE.md` (creates the file if missing)

Review the diff before committing. If anything looks wrong, you can `git restore .` to revert and re-run with adjustments.

### 6a. (Optional) Open `docs/` as an Obsidian vault

If you have Obsidian installed: `File → Open vault → Open folder as vault → <project root>/docs`. The graph view will visualize the milestone / atomic-log / pitfall network as the workers fill it in. Backlinks auto-populate the pitfall "出現紀錄" section without manual maintenance.

You don't have to use Obsidian — the markdown files are plain text and work fine read with any editor. But the wikilink structure was designed for graph navigation.

## 7. Start a multi-session session

The flow has two onboarding paths baked into the workflow itself — you don't run a separate "bootstrap" step:

- **Reviewer** primes itself when it runs `/multi-session:audit` (the audit command's step 0 forces it to read its role file, workflow, and message templates before producing PROGRESS.md).
- **Worker** is primed by the Reviewer's first dispatch message, which carries an explicit "first-dispatch pre-block" telling the worker to read `roles/worker.md`, the log templates, and set_summary before touching code.

This means: don't ask Reviewer / Workers to manually `Read roles/...` — the commands and messages handle it.

### 7a. Reviewer terminal

```sh
cd <project root>
claude-peers -id reviewer
```

Inside Claude Code:

```
/multi-session:audit
```

This (a) primes the Reviewer with role context, (b) walks the project, (c) produces `PROGRESS.md` with milestone candidates + a recommended worker count, and (d) creates a **session branch** (`session/<YYYY-MM-DD>-<slug>`) from main, commits `PROGRESS.md` to it, and leaves the Reviewer checked out on that branch (the Reviewer stays there for the whole session). All multi-session work happens on this session branch — main stays untouched until finalization. Review the output and decide how many workers to spin up.

### 7b. Worker terminals (one per parallel worker)

Open another terminal for each worker:

```sh
cd <project root>
claude-peers -id sessionA
```

Then inside that Claude Code, just say:

> Standing by. Waiting for the Reviewer to dispatch.

No manual file reads needed — the Reviewer's first dispatch will include the onboarding pre-block and will create each Worker's worktree on a `worker/<id>` branch cut from the session branch. Repeat for `sessionB`, `sessionC`, etc. up to the recommended count.

### 7c. Back in the Reviewer terminal — roll-call + dispatch

```
/multi-session:roll-call
```

This broadcasts an introduction to each worker peer, collects acks, and prints a roster. After the roster is complete, decide which milestones go to which worker (based on the audit's parallelism analysis) and dispatch each via `send_message`. Use `/multi-session:dispatch` to auto-generate the dispatch message with file-region conflict checks and "don't touch" lists — review and edit the generated message before sending. Include the first-dispatch pre-block for each worker on their first task.

From there the Reviewer drives: dispatch → Worker executes on `worker/<id>` branch → Worker `send_message` completion-report → Reviewer reviews via `git log --stat` + `git diff` → pass: merge `worker/<id>` into session branch (`--ff-only` fast path, regular merge fallback) → next dispatch. Workers rebase on the session branch (not main) before each milestone.

### 7c-2. When a Worker needs your judgement

Workers do not stop and ask in chat — a chat question gets buried by the next dispatch and
the Worker stalls where nobody can see it. Instead they write the question to `DECISIONS.yml`
at the project root:

- **Reversible** (naming, file placement, log format) — the Worker records a default and
  **keeps going**. You can overturn it within `revert_window_days` (default 7).
- **Irreversible** (public interfaces, data migrations, anything sent outward or paid for) —
  that milestone stops and waits for you. The Worker moves to other work.

```
/multi-session:pending                        # what is waiting on me, and for how long
/multi-session:pending --resolve D-... B      # rule on it; the Worker is notified automatically
```

While anything is open, every dispatch message the Reviewer generates starts with a ⏸ list
of it — so new work pushes old questions up rather than burying them. Raise
`gate_threshold` in `DECISIONS.yml` from its default `999` (remind only) to e.g. `3` once
you want dispatch to actually stop while decisions pile up.

### 7d. Finalize — merge session to main

After all milestones are complete and daily summaries verified, the Reviewer finalizes the session:

```sh
git checkout main
git merge --no-ff session/<slug>
```

The `--no-ff` flag preserves a merge commit that marks the session boundary on main's history. The Reviewer will ask for your confirmation before executing this merge. After finalization, the session branch and all worker branches are deleted.

## 8. Troubleshooting

**`claude mcp list` shows `claude-peers ✗ Failed to connect`**
- Make sure you used the patched fork (step 3). The upstream repo will reproduce this exact symptom on Windows.
- Kill the orphan broker process **by PID, not by name** — the broker is shared by all sessions, and `pkill bun` would kill other live Reviewer/Worker sessions too. Find it via port 7899:
  - **Windows**: `Get-NetTCPConnection -LocalPort 7899 | Select-Object -ExpandProperty OwningProcess | Sort-Object -Unique | ForEach-Object { Stop-Process -Id $_ }`
  - **macOS/Linux**: `kill $(lsof -ti TCP:7899 -sTCP:LISTEN)` (the `-sTCP:LISTEN` filter matters — a bare `lsof -ti :7899` also matches clients *connected* to the broker, i.e. your live sessions)
- Manually start the broker once and check health:
  - **Windows**: `bun "$HOME\claude-peers-mcp\broker.ts"` then `Invoke-WebRequest http://127.0.0.1:7899/health`
  - **macOS/Linux**: `bun ~/claude-peers-mcp/broker.ts` then `curl -s http://127.0.0.1:7899/health`

**`claude-peers` command not recognized**
- **Windows**: Step 5b not complete — either `~/bin` is not on `PATH` or `PATHEXT` does not include `.PS1`. Restart PowerShell after env var changes. Workaround: `& "$HOME\bin\claude-peers.ps1" -id reviewer`.
- **macOS/Linux**: `~/.local/bin` is not on `PATH`, or the script is missing `chmod +x`. Workaround: `bash ~/.local/bin/claude-peers -id reviewer`.

**`list_peers` shows random ID instead of the requested name**
- Either the broker is from the un-patched upstream (step 3 was skipped or pointed at the wrong branch), or another live session already holds that ID.
- Check stderr: server.ts logs a warning when it had to fall back to a random ID. Pick a different `-id`.

**`list_peers` returns empty inside Claude Code**
- Other sessions might not have called `set_summary` yet — they won't show up until they do (actually they show up at register, but `list_peers` filters require some context). Try `list_peers` with explicit `scope: "machine"`.

**`/multi-session:init` complains "no plugin found"**
- Re-check `~/.claude/settings.json` has the plugin under `enabledPlugins`.
- Try `claude /plugin list` to confirm.

**`send_message` between sessions is delayed**
- Known limitation of the broker. Fallback: Reviewer can `git log --oneline` to see whether a Worker has actually committed even if the message hasn't arrived yet.

**A Worker session crashes mid-milestone**
- Re-open the session with the same `claude-peers -id sessionN`. The new instance registers under the same ID (the dead-pid takeover branch kicks in), then reads `CLAUDE.md` + `PROGRESS.md` + `.claude-multi-session/roles/worker.md` and waits for a fresh dispatch.

## 9. What to read next

- `.claude-multi-session/workflow.md` — full state machine and invariants
- `.claude-multi-session/roles/reviewer.md` and `worker.md` — role-specific job descriptions
- `.claude-multi-session/log-templates/*.md` — log structure for sessions
