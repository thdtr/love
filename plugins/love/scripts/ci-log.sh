#!/usr/bin/env bash
# ci-log.sh [run id]
# Shared by love (Claude Code) and love-antigravity: keep both copies the same.
# The failure of a CI run without the whole log: saves the full failed-steps
# log under .git/love/ and prints the lines around each error, at most 80.
# With no run id, takes the latest failed run of the current branch.

set -uo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "Not a git repository."; exit 1; }
cd "$root" || exit 1
command -v gh >/dev/null 2>&1 || { echo "gh not found."; exit 1; }

run="${1:-}"
if [[ -z "$run" ]]; then
  branch="$(git symbolic-ref --short -q HEAD)"
  run="$(gh run list --branch "$branch" --status failure --limit 1 --json databaseId --jq '.[0].databaseId // empty' 2>/dev/null)"
  [[ -n "$run" ]] || { echo "No failed run on $branch."; exit 0; }
fi

info="$(gh run view "$run" --json name,url,headSha,conclusion --jq '"\(.name) \(.conclusion) \(.headSha[0:7]) \(.url)"' 2>/dev/null)"
dir="$(git rev-parse --absolute-git-dir)/love"
mkdir -p "$dir"
log="$dir/ci-$run.log"
if ! gh run view "$run" --log-failed >"$log" 2>&1; then
  echo "Could not read the log of run $run:"
  tail -n 5 "$log"
  exit 1
fi

echo "run: $run $info"
echo "full log: $log ($(wc -l <"$log") lines)"
echo

# gh prefixes each line with "job<TAB>step<TAB>timestamp ". Print a header when
# the step changes, drop the timestamps, colors and step scripts, and keep 2
# lines of context around each error line.
awk -F'\t' '
  {
    head = $1 " / " $2
    line = $0
    sub(/^[^\t]*\t[^\t]*\t/, "", line)
    sub(/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z ?/, "", line)
    gsub(/(\033|\^\[)\[[0-9;]*[A-Za-z]/, "", line)
    # The script and environment of each step sit between the group markers.
    if (line ~ /^##\[endgroup\]/) { group = 0; next }
    if (group) next
    if (line ~ /^##\[group\]/) { group = 1; sub(/^##\[group\]/, "", line) }
    n++; heads[n] = head; lines[n] = line
    if (line ~ /([Ee]rror|ERROR|FAIL|[Ff]ailed|[Ff]ailure|panic|[Ee]xception|[Aa]ssert|✗|✕|Process completed with exit code)/) hit[n] = 1
  }
  END {
    for (i = 1; i <= n; i++) if (hit[i]) for (j = i - 2; j <= i + 2; j++) if (j >= 1 && j <= n) keep[j] = 1
    if (!length(keep)) for (j = (n > 40 ? n - 39 : 1); j <= n; j++) keep[j] = 1
    out = 0; last = 0
    for (i = 1; i <= n && out < 80; i++) {
      if (!keep[i]) continue
      if (heads[i] != shown) { print "== " heads[i]; shown = heads[i]; out++ }
      else if (last && i > last + 1) { print "..."; out++ }
      print lines[i]; out++; last = i
    }
    if (out >= 80) print "(cut at 80 lines, the rest is in the full log)"
  }' "$log"
