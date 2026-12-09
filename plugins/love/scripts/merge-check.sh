#!/usr/bin/env bash
# merge-check.sh <cwd> <shell command>
# Shared by love (Claude Code) and love-antigravity: keep both copies the same.
# Refuses `gh pr merge` while any check is pending or failing. A repository
# with no checks at all is let through. Prints the reason and exits 1 to refuse.

set -uo pipefail

cwd="${1:-.}"
cmd="${2:-}"

merge_re='(^|[;&|[:space:]])gh[[:space:]]+pr[[:space:]]+merge([[:space:]]|$)'
[[ "$cmd" =~ $merge_re ]] || exit 0
command -v gh >/dev/null 2>&1 || exit 0
cd "$cwd" 2>/dev/null || exit 0

# The PR is a number or URL after "merge". Without one, gh uses the current branch.
pr=""
read -ra words <<<"${cmd#*pr merge}"
for w in "${words[@]}"; do
  [[ "$w" =~ ^#?[0-9]+$ || "$w" =~ ^https:// ]] && { pr="${w#\#}"; break; }
  [[ "$w" =~ ^[\;\&\|] ]] && break
done

out="$(gh pr checks ${pr:+"$pr"} 2>&1)"
code=$?
((code == 0)) && exit 0
grep -qi 'no checks reported' <<<"$out" && exit 0

if ((code == 8)); then
  echo "Merge refused. Some checks are still running. Wait for them with gh pr checks --watch and merge after they pass."
else
  echo "Merge refused. Some checks failed. Run ci-log.sh from the love plugin to read the failure and fix it before merging."
fi
tail -n 20 <<<"$out"
exit 1
