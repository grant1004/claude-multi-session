#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COMMANDS_DIR="$REPO_ROOT/plugins/claude-multi-session/commands"
TEMPLATES_DIR="$REPO_ROOT/plugins/claude-multi-session/templates/.claude-multi-session"

failures=0
passes=0

pass() { passes=$((passes + 1)); printf "  ✓ %s\n" "$1"; }
fail() { failures=$((failures + 1)); printf "  ✗ %s\n" "$1"; }

# ---------- Check 1: command files have allowed-tools + description ----------
echo "── Check 1: Command files have allowed-tools and description in frontmatter"

while IFS= read -r -d '' f; do
  rel="${f#"$REPO_ROOT/"}"
  head_block=$(head -20 "$f")

  if ! echo "$head_block" | head -1 | grep -q '^---'; then
    fail "$rel — missing YAML frontmatter"
    continue
  fi

  fm=$(awk 'NR==1 && /^---$/{found=1; next} found && /^---$/{exit} found{print}' "$f")

  has_at=0; has_desc=0
  echo "$fm" | grep -q '^allowed-tools:' && has_at=1
  echo "$fm" | grep -q '^description:' && has_desc=1

  if [ "$has_at" -eq 1 ] && [ "$has_desc" -eq 1 ]; then
    pass "$rel"
  else
    [ "$has_at" -eq 0 ] && fail "$rel — missing allowed-tools"
    [ "$has_desc" -eq 0 ] && fail "$rel — missing description"
  fi
done < <(find "$COMMANDS_DIR" -name '*.md' -print0)

# ---------- Check 2: init.md copy-list files exist in templates ----------
echo "── Check 2: All files referenced in init.md copy list exist in templates/"

init_copy_files=(
  "workflow.md"
  "roles/reviewer.md"
  "roles/worker.md"
  "roles/project-manager.md"
  "messages/dispatch.md"
  "messages/review-pass.md"
  "messages/completion-report.md"
  "log-templates/atomic.md"
  "log-templates/daily.md"
  "log-templates/reviewer-master.md"
  "log-templates/pitfall.md"
)

for relpath in "${init_copy_files[@]}"; do
  if [ -f "$TEMPLATES_DIR/$relpath" ]; then
    pass "$relpath"
  else
    fail "$relpath — not found in templates/"
  fi
done

# ---------- Check 3: No WPF/XAML terms in template files (regression guard) ----------
echo "── Check 3: No WPF/XAML/DataTrigger terms in template files (regression guard)"

wpf_pattern='WPF|XAML|DataTrigger|DependencyProperty|MultiBinding|App\.xaml|\.csproj'
wpf_hits=0

while IFS= read -r -d '' f; do
  rel="${f#"$REPO_ROOT/"}"
  if grep -Pn "$wpf_pattern" "$f" > /dev/null 2>&1; then
    wpf_hits=1
    while IFS= read -r line; do
      fail "$rel:$line"
    done < <(grep -Pn "$wpf_pattern" "$f")
  fi
done < <(find "$TEMPLATES_DIR" -name '*.md' -print0)

# Also check the extra template file outside the .claude-multi-session tree
extra_template="$REPO_ROOT/plugins/claude-multi-session/templates/claude-md-snippet.md"
if [ -f "$extra_template" ]; then
  rel="${extra_template#"$REPO_ROOT/"}"
  if grep -Pn "$wpf_pattern" "$extra_template" > /dev/null 2>&1; then
    wpf_hits=1
    while IFS= read -r line; do
      fail "$rel:$line"
    done < <(grep -Pn "$wpf_pattern" "$extra_template")
  fi
fi

if [ "$wpf_hits" -eq 0 ]; then
  pass "No WPF/XAML terms found in any template file"
fi

# ---------- Check 4: Role files have # Role: heading ----------
echo "── Check 4: Role files have a '# Role:' H1 heading"

while IFS= read -r -d '' f; do
  rel="${f#"$REPO_ROOT/"}"
  if grep -q '^# Role:' "$f"; then
    pass "$rel"
  else
    fail "$rel — missing '# Role:' H1 heading"
  fi
done < <(find "$TEMPLATES_DIR/roles" -name '*.md' -print0)

# ---------- Check 5: Message templates have a fenced code block ----------
echo "── Check 5: Message templates have a fenced code block"

while IFS= read -r -d '' f; do
  rel="${f#"$REPO_ROOT/"}"
  if grep -q '^ *```' "$f"; then
    pass "$rel"
  else
    fail "$rel — no fenced code block found"
  fi
done < <(find "$TEMPLATES_DIR/messages" -name '*.md' -print0)

# ---------- Check 6: Log template files have YAML frontmatter ----------
echo "── Check 6: Log template files have YAML frontmatter"

while IFS= read -r -d '' f; do
  rel="${f#"$REPO_ROOT/"}"
  # Log templates are documentation files — they contain a YAML frontmatter
  # example inside a fenced code block, not at the file's top level.
  # Check that the file demonstrates frontmatter (at least two '---' lines).
  delim_count=$(grep -c '^---$' "$f" || true)
  if [ "$delim_count" -ge 2 ]; then
    pass "$rel"
  else
    fail "$rel — no YAML frontmatter block found (need at least opening + closing '---')"
  fi
done < <(find "$TEMPLATES_DIR/log-templates" -name '*.md' -print0)

# ---------- Check 7: atomic.md commits target worker/<id>, not session/<id> (regression guard) ----------
echo "── Check 7: atomic.md commit target is worker/<id>, not session/<id> (regression guard)"

ROOT_TEMPLATES_DIR="$REPO_ROOT/.claude-multi-session"

for atomic in "$TEMPLATES_DIR/log-templates/atomic.md" "$ROOT_TEMPLATES_DIR/log-templates/atomic.md"; do
  rel="${atomic#"$REPO_ROOT/"}"
  if [ ! -f "$atomic" ]; then
    fail "$rel — file not found"
    continue
  fi

  ok=1
  if grep -qn 'branch: session/' "$atomic"; then
    fail "$rel — stale 'branch: session/' frontmatter (workers commit to worker/<id>)"
    ok=0
  fi
  if grep -qn 'Committed to `session/<id>`' "$atomic"; then
    fail "$rel — stale compliance line 'Committed to \`session/<id>\`' (should be worker/<id>)"
    ok=0
  fi
  if ! grep -q 'worker/<id>' "$atomic"; then
    fail "$rel — missing 'worker/<id>' commit target"
    ok=0
  fi
  [ "$ok" -eq 1 ] && pass "$rel"
done

# ---------- Check 8: cross-file branch-name consistency (workers commit to worker/<id>) ----------
echo "── Check 8: worker.md / dispatch.md / atomic.md agree workers commit to worker/<id>"

branch_consistency_files=(
  "roles/worker.md"
  "messages/dispatch.md"
  "log-templates/atomic.md"
)

for relpath in "${branch_consistency_files[@]}"; do
  f="$TEMPLATES_DIR/$relpath"
  rel="${f#"$REPO_ROOT/"}"
  if [ ! -f "$f" ]; then
    fail "$rel — file not found"
    continue
  fi
  # Matches both worker/<id> and worker/<your-id> spellings
  if grep -Eq 'worker/<(your-)?id>' "$f"; then
    pass "$rel — references worker/<id> commit target"
  else
    fail "$rel — no worker/<id> commit-target reference found"
  fi
done

# ---------- Check 9: DECISIONS.yml template exists and has required keys ----------
echo "── Check 9: DECISIONS.yml template exists with required top-level keys"

# The decision queue (see workflow.md「決策佇列」) stores blocking user-decisions as a
# file instead of a chat message, so they can't be scrolled out of view. init.md and
# upgrade.md both copy this template into the project root — if it goes missing or
# loses a key, both commands silently produce a queue nothing can parse.
DECISIONS_TEMPLATE="$REPO_ROOT/plugins/claude-multi-session/templates/DECISIONS.yml"
decisions_rel="${DECISIONS_TEMPLATE#"$REPO_ROOT/"}"

if [ ! -f "$DECISIONS_TEMPLATE" ]; then
  fail "$decisions_rel — not found (init.md / upgrade.md copy this into the project root)"
else
  decisions_ok=1
  for key in "version:" "gate_threshold:" "revert_window_days:" "decisions:"; do
    if ! grep -q "^$key" "$DECISIONS_TEMPLATE"; then
      fail "$decisions_rel — missing top-level key '$key'"
      decisions_ok=0
    fi
  done
  [ "$decisions_ok" -eq 1 ] && pass "$decisions_rel — all top-level keys present"
fi

# ---------- Check 10: decision-queue wiring is present in the files that need it ----------
echo "── Check 10: decision-queue wiring present in commands + templates"

# Each of these files owns one link in the chain: worker raises a decision, the queue
# file holds it, pending lists it, dispatch gates on it. If any one drops its reference
# the chain breaks silently — nothing errors, decisions just stop being visible.
declare -a wiring=(
  "plugins/claude-multi-session/commands/multi-session/pending.md|DECISIONS.yml"
  "plugins/claude-multi-session/commands/multi-session/dispatch.md|DECISIONS.yml"
  "plugins/claude-multi-session/commands/multi-session/status.md|DECISIONS.yml"
  "plugins/claude-multi-session/commands/multi-session/init.md|DECISIONS.yml"
  "plugins/claude-multi-session/commands/multi-session/upgrade.md|DECISIONS.yml"
  "plugins/claude-multi-session/templates/.claude-multi-session/roles/worker.md|DECISIONS.yml"
  "plugins/claude-multi-session/templates/.claude-multi-session/roles/reviewer.md|DECISIONS.yml"
  "plugins/claude-multi-session/templates/.claude-multi-session/workflow.md|DECISIONS.yml"
)

for entry in "${wiring[@]}"; do
  relpath="${entry%%|*}"
  needle="${entry##*|}"
  f="$REPO_ROOT/$relpath"
  if [ ! -f "$f" ]; then
    fail "$relpath — file not found"
  elif grep -q "$needle" "$f"; then
    pass "$relpath — references $needle"
  else
    fail "$relpath — no reference to $needle (decision-queue wiring lost)"
  fi
done

# ---------- Summary ----------
echo ""
total=$((passes + failures))
echo "── Summary: $passes passed, $failures failed ($total checks)"

if [ "$failures" -gt 0 ]; then
  exit 1
fi
exit 0
