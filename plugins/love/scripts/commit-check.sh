#!/usr/bin/env bash
# commit-check.sh <cwd> <shell command>
# Shared by love (Claude Code) and love-antigravity: keep both copies the same.
# The commit checks live in the project's git hooks (.githooks/). This keeps
# them on: it refuses commands that skip or move the hooks, and commits in a
# love project whose hooks aren't turned on in this clone.
# Prints the reason and exits 1 to refuse.

set -uo pipefail

cwd="${1:-.}"
cmd="${2:-}"

# Turning the hooks on is the only change to core.hooksPath allowed.
shopt -s nocasematch
if [[ "$cmd" == *core.hookspath* ]]; then
  allowed_re='^[[:space:]]*git[[:space:]]+config[[:space:]]+(--local[[:space:]]+)?core\.hooksPath[[:space:]]+\.githooks[[:space:]]*$'
  if ! [[ "$cmd" =~ $allowed_re ]]; then
    echo "Refused. Changing core.hooksPath turns love's commit checks off. The only change allowed is: git config core.hooksPath .githooks"
    exit 1
  fi
fi
shopt -u nocasematch

commit_re='(^|[;&|[:space:](])git[[:space:]]([^;&|]*[[:space:]])?(commit|merge|cherry-pick|revert|am|rebase)([[:space:];&|)]|$)'
[[ "$cmd" =~ $commit_re ]] || exit 0

if [[ "$cmd" =~ (^|[[:space:]])--no-verify([[:space:]=]|$) || "$cmd" =~ (^|[[:space:]])git[[:space:]]([^;&|]*[[:space:]])?commit[[:space:]]([^;&|]*[[:space:]])?-[[:alpha:]]*n[[:alpha:]]*([[:space:]]|$) ]]; then
  echo "Refused. --no-verify skips love's commit checks. Fix what they report and commit again."
  exit 1
fi

root="$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)" || exit 0

if [[ -f "$root/.githooks/pre-commit" ]]; then
  problems=()
  path="$(git -C "$root" config --get core.hooksPath 2>/dev/null)"
  [[ "$path" == .githooks || "$path" == "$root/.githooks" ]] ||
    problems+=("git config core.hooksPath .githooks")
  for hook in pre-commit commit-msg; do
    [[ ! -f "$root/.githooks/$hook" || -x "$root/.githooks/$hook" ]] ||
      problems+=("chmod +x .githooks/$hook")
  done
  if ((${#problems[@]})); then
    echo "Refused. love's commit checks aren't turned on in this clone. Run this, then commit again:"
    printf '%s\n' "${problems[@]}"
    exit 1
  fi
  exit 0
fi

# A branch started before the hooks were added to the default branch. The
# merge that brings them is let through.
merge_re='(^|[;&|[:space:](])git[[:space:]]([^;&|]*[[:space:]])?merge([[:space:];&|)]|$)'
[[ "$cmd" =~ $merge_re ]] && exit 0
default="$(git -C "$root" symbolic-ref --short -q refs/remotes/origin/HEAD 2>/dev/null)"
default="${default#origin/}"
for ref in ${default:+"$default"} main master; do
  if git -C "$root" cat-file -e "$ref:.githooks/pre-commit" 2>/dev/null; then
    echo "Refused. This branch started before love's git hooks were added to $ref, so nothing checks its commits. Run git merge $ref to bring them, then commit again."
    exit 1
  fi
done

# A project set up by love before the checks moved to .githooks/.
if [[ -f "$root/AGENTS.md" && -f "$root/scripts/gate.sh" ]] &&
  grep -q LOVE_GATE "$root/.claude/settings.json" 2>/dev/null; then
  echo "Refused. This project was set up by an older love and has no .githooks/, so nothing checks the commit. Run /kickoff in Claude Code to add them, then commit again."
  exit 1
fi
exit 0
