#!/usr/bin/env bash
# PreToolUse on git commit. In C# test files (.cs under tests/ or in a *.Tests
# project, or named *Tests.cs), blocks a commit that removes or changes lines of a test
# that already exists, deletes a test file, or adds an xUnit skip, unless the
# commit message has a "Test-change: <why>" line.
# New tests and new lines in existing test files pass. Conditional skips
# (SkipWhen, SkipUnless) are allowed.

set -uo pipefail

[[ -n "${LOVE_GATE:-}" ]] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

input="$(cat)"
cwd="$(jq -r '.cwd // empty' <<<"$input")"
cmd="$(jq -r '.tool_input.command // empty' <<<"$input")"

commit_re='(^|[;&|[:space:](])git[[:space:]]([^;&|]*[[:space:]])?commit([[:space:];&|)]|$)'
[[ "$cmd" =~ $commit_re ]] || exit 0

root="$(git -C "${cwd:-.}" rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$root" || exit 0

# Finishing a merge, cherry-pick or revert brings changes already reviewed.
git_dir="$(git rev-parse --absolute-git-dir)"
for f in MERGE_HEAD SQUASH_MSG CHERRY_PICK_HEAD REVERT_HEAD; do
  [[ -f "$git_dir/$f" ]] && exit 0
done

reason_re='Test-change:[[:space:]]*[^[:space:]"'\'']'
[[ "$cmd" =~ $reason_re ]] && exit 0
file_re='(^|[[:space:]])(-F|--file)(=|[[:space:]]+)([^[:space:];&|]+)'
if [[ "$cmd" =~ $file_re ]]; then
  msg_file="${BASH_REMATCH[4]}"
  msg_file="${msg_file//[\"\']/}"
  [[ "$msg_file" == /* ]] || msg_file="${cwd:-$root}/$msg_file"
  [[ -f "$msg_file" ]] && grep -Eq "$reason_re" "$msg_file" && exit 0
fi

amend=0
[[ "$cmd" =~ (^|[[:space:]])--amend([[:space:]]|$) ]] && amend=1
if ((amend)); then
  git log -1 --format=%B HEAD 2>/dev/null | grep -Eq "$reason_re" && exit 0
  base="$(git rev-parse -q --verify 'HEAD^' 2>/dev/null)"
else
  base="$(git rev-parse -q --verify HEAD 2>/dev/null)"
fi
# No commit yet: compare with the empty tree.
[[ -n "$base" ]] || base="$(git hash-object -t tree /dev/null)"

# git commit -a also takes modified tracked files.
if [[ "$cmd" =~ (^|[[:space:]])(-[[:alnum:]]*a[[:alnum:]]*|--all)([[:space:]]|$) ]]; then
  diff_args=("$base")
else
  diff_args=(--cached "$base")
fi

export LOVE_TEST_RE='((^|/)tests/|\.Tests/).*\.cs$|Tests?\.cs$'
export LOVE_SKIP_RE='(^|[^[:alnum:]_])Skip[[:space:]]*=([^=]|$)|Explicit[[:space:]]*=[[:space:]]*true|Assert\.Skip\(|\.WithSkip\('

findings="$(
  git -c core.quotepath=off diff "${diff_args[@]}" -M -w --ignore-blank-lines -U0 --no-color --no-ext-diff 2>/dev/null |
    awk '
      BEGIN { re = ENVIRON["LOVE_TEST_RE"]; skip = ENVIRON["LOVE_SKIP_RE"] }
      /^diff --git / { path = ""; head = 1; next }
      /^@@/ { head = 0; next }
      head && /^--- / { old = substr($0, 5); sub(/\t$/, "", old); sub(/^a\//, "", old); next }
      head && /^\+\+\+ / {
        new = substr($0, 5); sub(/\t$/, "", new); sub(/^b\//, "", new)
        gone = (new == "/dev/null")
        path = gone ? old : new
        if (path !~ re) path = ""
        else if (gone) { print "- " path ": deleted"; path = "" }
        next
      }
      path == "" { next }
      /^-/ { removed[path]++; next }
      /^\+/ && $0 ~ skip { skipped[path]++ }
      END {
        for (p in removed) print "- " p ": " removed[p] " line(s) removed or changed"
        for (p in skipped) print "- " p ": skip added"
      }'
)"
[[ -n "$findings" ]] || exit 0

{
  echo "Commit blocked. It removes, changes or skips tests:"
  sort <<<"$findings"
  echo "Fix the code, not the test. If the test itself has to change (the spec changed, the test was wrong, a rename), add this line to the commit message: Test-change: <why>"
} >&2
exit 2
