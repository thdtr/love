#!/usr/bin/env bash
# pr-state.sh
# Shared by love (Claude Code) and love-antigravity: keep both copies the same.
# What /wrap needs to know about the current branch, in one call: its spec's
# progress and review, whether the full gate can be skipped, the PR's risk,
# the issue it closes and the open pull request with its checks.
# One "key: value" line each. The "next:" lines list what to do before the PR.

set -uo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "Not a git repository."; exit 1; }
cd "$root" || exit 1

branch="$(git symbolic-ref --short -q HEAD)" || { echo "branch: detached HEAD"; exit 1; }
remote=0
git remote get-url origin >/dev/null 2>&1 && remote=1
default=""
((remote)) && default="$(git symbolic-ref --short -q refs/remotes/origin/HEAD 2>/dev/null)"
default="${default#origin/}"
if [[ -z "$default" ]]; then
  default=main
  git show-ref -q --verify refs/heads/main || { git show-ref -q --verify refs/heads/master && default=master; }
fi
base_ref="$default"
((remote)) && git rev-parse -q --verify "origin/$default" >/dev/null && base_ref="origin/$default"
base="$(git merge-base "$base_ref" HEAD 2>/dev/null)"

next=()
echo "branch: $branch"
echo "default: $default"
[[ "$branch" == "$default" ]] && next+=("You're on the default branch. Wrap runs on a feat/ or fix/ branch.")

dirty="$(git status --porcelain | wc -l)"
if ((dirty)); then
  echo "uncommitted: $dirty file(s)"
  next+=("Commit what's left.")
else
  echo "uncommitted: none"
fi

code_files() { # files on stdin, code ones on stdout
  local files
  files="$(tr '\n' ' ')"
  [[ -n "${files// /}" ]] || return 0
  if [[ -f scripts/gate.sh ]]; then
    LOVE_CHANGED="$files" bash scripts/gate.sh --code 2>/dev/null
  else
    tr ' ' '\n' <<<"$files" | grep -vE '(^docs/|\.md$|^$)'
  fi
}

kind="${branch%%/*}"
echo "kind: $kind"
slug="${branch#*/}"
spec="docs/specs/$slug.md"
issue=""
review_sha=""
gate_passed=0

if [[ "$kind" == feat ]]; then
  if [[ -f "$spec" ]]; then
    echo "spec: $spec"
    read -r checked total < <(awk '/^## /{on = ($0 ~ /^## Slices/); next} on && /^- \[[xX]\] done/{d++} on && /^- \[[ xX]\] done/{t++} END{print d+0, t+0}' "$spec")
    echo "slices: $checked/$total checked"
    ((total && checked == total)) || next+=("Finish the slices with build, then come back.")
    issue="$(sed -n 's/^Issue:[[:space:]]*#\([0-9][0-9]*\).*/\1/p' "$spec" | head -1)"
    review="$(awk '/^## /{on = ($0 ~ /^## Review/); next} on && NF {print; exit}' "$spec")"
    review_sha="$(grep -oE '\b[0-9a-f]{7,40}\b' <<<"$review" | head -1)"
    if [[ -z "$review_sha" ]] || ! git rev-parse -q --verify "$review_sha^{commit}" >/dev/null; then
      echo "review: none"
      next+=("Run the build skill's Finish step (review and full gate), then come back.")
    else
      after="$(git diff --name-only "$review_sha" HEAD | code_files)"
      if [[ -n "$after" ]]; then
        echo "review: $review_sha, code changed after it: $(tr '\n' ' ' <<<"$after")"
        next+=("Code changed after the review. Run the build skill's Finish step again.")
      else
        echo "review: $review_sha, no code changes after it"
        grep -qi 'full gate passed' <<<"$review" && gate_passed=1
      fi
    fi
  else
    echo "spec: none at $spec"
  fi
fi
[[ -z "$issue" ]] && issue="$(git log --format=%s "${base:+$base..}HEAD" 2>/dev/null | grep -oE '\(#[0-9]+\)' | head -1 | tr -d '(#)')"
echo "issue: ${issue:+#$issue}${issue:-none}"
if ((gate_passed)); then
  echo "full gate: passed at the review, no need to run it again"
else
  echo "full gate: run scripts/gate.sh --all"
fi

if [[ -n "$base" ]]; then
  mapfile -t changed < <(git diff --name-only "$base" HEAD)
  code="$(printf '%s\n' "${changed[@]}" | code_files)"
  lines=0
  if [[ -n "$code" ]]; then
    mapfile -t code_list <<<"$code"
    lines="$(git diff --numstat "$base" HEAD -- "${code_list[@]}" | awk '{a += $1; d += $2} END{print a + d + 0}')"
  fi
  sensitive="$(printf '%s\n' "${changed[@]}" | grep -iE 'auth|login|session|passw|token|payment|billing|checkout|stripe|invoice|permission|role|acl|polic|migration|migrate' | head -5 | tr '\n' ' ')"
  risk=low
  why="$lines code lines changed"
  if [[ -n "$sensitive" ]]; then
    risk=high
    why="touches $sensitive"
  elif ((lines > 800)); then
    risk=high
  fi
  echo "risk: $risk, $why"
  behind="$(git rev-list --count "HEAD..$base_ref" 2>/dev/null || echo 0)"
  echo "behind $base_ref: $behind commit(s)"
fi

if ((remote == 0)); then
  echo "remote: none"
elif command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  echo "remote: $(git remote get-url origin)"
  pr="$(gh pr view --json number,url,state,isDraft --jq '"#\(.number) \(.state | ascii_downcase)\(if .isDraft then " draft" else "" end) \(.url)"' 2>/dev/null)"
  if [[ -n "$pr" ]]; then
    echo "pr: $pr"
    checks="$(gh pr checks 2>&1)"
    case $? in
      0) echo "checks: passing" ;;
      8) echo "checks: running" ;;
      *) if grep -qi 'no checks reported' <<<"$checks"; then echo "checks: none reported"; else echo "checks: failing"; fi ;;
    esac
  else
    echo "pr: none"
  fi
else
  echo "remote: $(git remote get-url origin), gh not available"
fi

for n in "${next[@]}"; do echo "next: $n"; done
exit 0
