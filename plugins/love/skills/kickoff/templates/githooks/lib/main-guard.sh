#!/usr/bin/env bash
# On the default branch, blocks a commit that includes code. Code is whatever
# `scripts/gate.sh --code` lists. Docs and data can go straight to main.

set -uo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$root" || exit 0
gate="${LOVE_GATE:-scripts/gate.sh}"
[[ -n "${LOVE_GATE:-}" || -f "$gate" ]] || exit 0

branch="$(git symbolic-ref --short -q HEAD)" || exit 0
default="$(git symbolic-ref --short -q refs/remotes/origin/HEAD 2>/dev/null)"
default="${default#origin/}"
if [[ -z "$default" ]]; then
  default=main
  git show-ref -q --verify refs/heads/main || { git show-ref -q --verify refs/heads/master && default=master; }
fi
[[ "$branch" == "$default" ]] || exit 0

# Finishing a merge of another branch is allowed.
git_dir="$(git rev-parse --absolute-git-dir)"
[[ -f "$git_dir/MERGE_HEAD" || -f "$git_dir/SQUASH_MSG" ]] && exit 0

# The index git hands the hook already holds what `commit -a` adds.
mapfile -t files < <(git diff --cached --name-only)
((${#files[@]})) || exit 0

code="$(LOVE_CHANGED="${files[*]}" bash -c "$gate --code" 2>/dev/null)" || exit 0
[[ -n "$code" ]] || exit 0

{
  echo "Commit blocked. You're on $branch and these files are code:"
  echo "$code"
  echo "Create a branch first (git switch -c fix/<slug> or feat/<slug>) and commit there."
} >&2
exit 1
