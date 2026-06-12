---
allowed-tools: Read, Bash(echo:*), Bash(pwd), Bash(test:*), mcp__claude-peers__list_peers, mcp__claude-peers__send_message, mcp__claude-peers__set_summary, mcp__claude-peers__check_messages
description: Reviewer roll-call — broadcast introduction to all worker peers and collect their acks
---

## Context

- Your env-assigned peer ID: !`echo "${CLAUDE_PEERS_PEER_ID:-(not set — are you launched via claude-peers?)}"`
- Project root: !`pwd`
- `PROGRESS.md` exists: !`test -f PROGRESS.md && echo "yes" || echo "no (run /multi-session:audit first)"`

## Your task

You are the **Reviewer**. Run a roll-call ceremony: introduce yourself to all worker peers, ask them to ack with their own self-introduction, and produce a roster.

### 1. Sanity check role

- If your `CLAUDE_PEERS_PEER_ID` is not `reviewer` (or you have no env ID at all), warn the user that this command is for the Reviewer session, but proceed if they explicitly tell you to.
- If `PROGRESS.md` doesn't exist or its 「現在進度」 line says audit is incomplete: warn the user that they probably want to run `/multi-session:audit` first so workers have something to dispatch from. Ask whether to proceed anyway.

### 2. Set your own summary

```
set_summary("Reviewer — dispatching tasks + reviewing commits on <project name>. PROGRESS.md ready.")
```

(Replace `<project name>` with the actual project name from `pwd` basename or `package.json` name.)

### 3. Discover peers

```
list_peers({"scope": "machine"})
```

(Use `"directory"` or `"repo"` if `"machine"` returns peers from unrelated projects.)

If 0 peers found: tell the user no workers are visible yet, suggest they open more terminals and run `claude-peers -id sessionA` / `sessionB` / etc., then re-run this command. Stop here.

### 4. Broadcast introduction to each peer

Read `PROGRESS.md` first to fill in the milestone count, the milestone ID range, and the recommended worker count. Then, for every peer (excluding yourself), `send_message`:

```
👋 Roll-call — I'm the Reviewer for <project name>.

PROGRESS.md is ready with N milestones (M1.1 ... Mx.y). Recommended worker count: <N>.

Please ack with:
1. Your role declaration (use set_summary to set your own summary to "Worker — awaiting dispatch on <project>")
2. A brief self-introduction message back to me: which milestones you've already glanced at (if any), any preference, or just "ready, no preference"

I'll start dispatching as soon as the roster is complete.

Workflow reference: .claude-multi-session/roles/worker.md
```

Send sequentially (not in a single batch) so each Worker gets a unique addressed message. Track which peers you sent to.

### 5. Collect acks

Acks arrive as inbound `<channel source="claude-peers" ...>` messages, but broker push delivery can lag — and you cannot `sleep` to wait (the harness blocks foreground sleep). Instead, **poll**: call `check_messages` up to 3 times, doing something useful between polls (e.g. re-read `PROGRESS.md` to prep the milestone→worker mapping for the upcoming dispatch).

Build a roster table as acks come in:

| Peer ID | Summary | Ack received? | Preference (if any) |
|---|---|---|---|
| sessionA | "Worker — awaiting dispatch on cs2-demo-service" | ✅ 14:32:15 | M1.1 |
| sessionB | (unchanged from generated default) | ⏳ pending | — |
| sessionC | "Worker — awaiting dispatch on cs2-demo-service" | ✅ 14:32:18 | no preference |

After the polling rounds, print the roster + status:
- All peers acked → ready to dispatch
- Some peers still pending after 3 `check_messages` polls → name them explicitly and stop. Let the **user** decide what to do: call `check_messages` again later, check whether those terminals are alive, or re-launch the missing worker with `claude-peers -id <name>`. Do not dispatch to a worker that never acked without the user's explicit go-ahead.

### 6. Stop

After roster is printed, stop. **Do not** start dispatching milestones unilaterally — the user picks which Worker gets which milestone (or tells you to use the audit's recommendation).

The Reviewer dispatches via `/multi-session:dispatch`, which auto-generates the "don't touch" list and conflict checks. The Reviewer still reviews and edits the generated message before sending — dispatch is assisted, not fully automatic.

## Behavior rules

- Stick to the tools listed in `allowed-tools`: `Read` is for pulling milestone/worker counts out of `PROGRESS.md`, `check_messages` is for polling acks during the wait window (never `sleep` — the harness blocks it), and the narrow `Bash` allowances (`echo`/`pwd`/`test`) exist only so the Context lines above can render. Do not start writing code, editing files, or doing audit work — those are separate commands.
- If a Worker's ack contradicts the audit (e.g. "I want M1.1 but I'm already in another repo"), surface this to the user before dispatching.
- If a peer's `summary` field still looks like an auto-generated description from `claude-peers-mcp` (not the human-readable role name expected via `CLAUDE_PEERS_PEER_ID`), call this out — the worker's launcher may not have set the env var correctly. Suggest they relaunch with `claude-peers -id <name>`.
