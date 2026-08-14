# claude-multi-session

Multi-session parallel coding workflow for Claude Code, built on top of [`louislva/claude-peers-mcp`](https://github.com/louislva/claude-peers-mcp).

One Claude Code session plays **Reviewer** (dispatches tasks + reviews commits), other sessions play **Worker** (write code in non-overlapping file regions). The plugin provides the role definitions, dispatch / review / completion-report message templates, and atomic / daily / reviewer-master / pitfall log structures.

## Quick start

If you're setting this up on a Windows machine where only Claude Code is installed: see **[QUICKSTART.md](QUICKSTART.md)** for the zero-baseline guide (Bun + claude-peers-mcp + plugin install, ~15 minutes).

If you already have Bun + `claude-peers-mcp` working and just want to install the plugin:

```sh
claude /plugin marketplace add grant1004/claude-multi-session
claude /plugin install claude-multi-session
```

Then in a project root:

```sh
claude
```

```
/multi-session:init
```

This scaffolds:

- `.claude-multi-session/` — role definitions, message templates, workflow doc
- `docs/session-logs/`, `docs/review-logs/`, `docs/pitfalls/` — output dirs
- Appends a "Multi-session parallel workflow" section to your `CLAUDE.md`

Then start N Claude Code sessions in the same repo, designate one as Reviewer, the rest as Workers (each reads `.claude-multi-session/roles/<role>.md`), and use `claude-peers` MCP `send_message` / `list_peers` to coordinate.

## Commands

| Command | Description |
|---|---|
| `/multi-session:init` | Scaffold `.claude-multi-session/` + `docs/` structure in the current project (auto-checks git, offers `git init` if missing) |
| `/multi-session:audit` | Reviewer audit phase — survey a project and produce PROGRESS.md with milestone candidates + recommended worker count |
| `/multi-session:roll-call` | Reviewer roll-call — broadcast introduction to all worker peers and collect their acks |
| `/multi-session:dispatch` | Reviewer dispatch helper — generates a pre-filled dispatch message with automatic file-region conflict detection |
| `/multi-session:review` | Reviewer review helper — reads git diff, compares against acceptance criteria, generates review verdict message, optionally merges on pass |
| `/multi-session:self-check` | Worker pre-commit validation — checks auto-pass criteria before sending completion report |
| `/multi-session:status` | Print a concise status dashboard from PROGRESS.md — current phase, milestone table, counts |
| `/multi-session:pending` | List decisions waiting on you (and recently auto-applied ones); `--resolve <id> <key>` rules on one and unblocks the Worker |
| `/multi-session:bootstrap` | Manual onboarding ritual (escape hatch — usually not needed; audit primes Reviewer, first dispatch primes Worker) |
| `/multi-session:upgrade` | Upgrade `.claude-multi-session/` templates to match the current plugin version |

## Why

A single Claude Code session is bottlenecked by its own context window and reasoning serialization. With `claude-peers-mcp` you can run N sessions on the same repo and have them talk to each other — but without a shared protocol you get race conditions on `PROGRESS.md`, ambiguous task boundaries, dropped review work, and inconsistent log artifacts.

This plugin codifies a workflow that has been battle-tested on a real WPF project (9 code milestones + 1 user acceptance / 1 hour wall time / 0 git conflicts, 3 Worker sessions running in parallel).

## What you get

**Role definitions** (in `.claude-multi-session/roles/`)
- `reviewer.md` — dispatches tasks, file-region partitioning rules, review process, master log maintenance
- `worker.md` — single-milestone execution, build-before-commit, atomic log per milestone
- `project-manager.md` — reserved for 4+ Worker setups

**Message templates** (in `.claude-multi-session/messages/`)
- `dispatch.md` — Reviewer → Worker task assignment
- `review-pass.md` — Reviewer → Worker review verdict + next assignment
- `completion-report.md` — Worker → Reviewer milestone complete

**Log templates** (in `.claude-multi-session/log-templates/`)
- `atomic.md` — one per milestone (frontmatter + change summary + design decisions + acceptance criteria + pitfalls)
- `daily.md` — Worker daily summary, acts as a handoff package for the next session
- `reviewer-master.md` — Reviewer's daily review log, one heading per milestone
- `pitfall.md` — cross-session permanent pitfall knowledge base entry

**Workflow doc** (`.claude-multi-session/workflow.md`)
- Full state machine: dispatch → execute → commit → review → next dispatch / hold / escalate
- Includes design-decision skip-list mechanism, abort/redirect protocol

## Dependencies

- [`claude-peers-mcp`](https://github.com/louislva/claude-peers-mcp) — peer discovery + messaging. On **all platforms**, use the patched fork [`grant1004/claude-peers-mcp` branch `feat/desired-peer-id`](https://github.com/grant1004/claude-peers-mcp/tree/feat/desired-peer-id) until both fixes are upstreamed: it adds (a) the [Windows broker auto-spawn fix](https://github.com/louislva/claude-peers-mcp/pull/62) and (b) caller-supplied peer IDs (`CLAUDE_PEERS_PEER_ID` env var read by `server.ts`) — the launcher and roll-call flow depend on (b) everywhere, not just Windows. See [QUICKSTART.md](QUICKSTART.md) §3.
- Git (commits are the synchronization primitive; Worker → Reviewer handoff is "commit + send_message")
- Obsidian (optional but recommended) — log templates use wikilink syntax (`[[Mx.y-sessionN]]` etc.). `/multi-session:init` creates `docs/.obsidian/` so `docs/` opens as an Obsidian vault out of the box: graph view shows the milestone/atomic-log/pitfall network, backlinks auto-populate the pitfall "出現紀錄" section, and the four log types (atomic / daily / reviewer-master / pitfall) form a navigable knowledge base.

## Launcher

Two launcher scripts are provided in `plugins/claude-multi-session/scripts/` — they do the same thing (set `CLAUDE_PEERS_PEER_ID`, launch `claude` with the right flags, pass extra args through):

| Script | Platform | Install |
|---|---|---|
| `claude-peers.ps1` | Windows (PowerShell) | Copy to a `PATH` directory, ensure `PATHEXT` includes `.PS1` |
| `claude-peers` | macOS / Linux (bash) | Copy to a `PATH` directory (e.g. `~/.local/bin`), `chmod +x` |

```sh
claude-peers -id reviewer
claude-peers -id sessionA --resume abc123
```

See [QUICKSTART.md](QUICKSTART.md) §5 for platform-specific install details.

## Status

**Pre-release / iterating.** This plugin is not yet on Anthropic's official marketplace; install directly from this repo for now.

## License

MIT. See [LICENSE](LICENSE).
