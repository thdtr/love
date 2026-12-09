#!/usr/bin/env bash
# inbox.sh
# Shared by love (Claude Code) and love-antigravity: keep both copies the same.
# Everything that waits for the user, in one call: decisions, pull requests,
# the board and the goals in Direction. Without GitHub, the local branches
# with their specs' progress instead. Empty sections are left out.

set -uo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "Not a git repository."; exit 1; }
cd "$root" || exit 1

direction() {
  [[ -f docs/PROJECT.md ]] || return 0
  awk '/^## /{on = ($0 ~ /^## Direction/); next} on && /^[-*] /{sub(/^[-*] +/, ""); print}' docs/PROJECT.md
}

slices() { # <ref> <spec path>: "checked/total"
  git show "$1:$2" 2>/dev/null | awk '
    /^## /{on = ($0 ~ /^## Slices/); next}
    on && /^- \[[xX]\] done/{d++} on && /^- \[[ xX]\] done/{t++}
    END{printf "%d/%d", d, t}'
}

github=0
if git remote get-url origin 2>/dev/null | grep -q github.com && command -v gh >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  gh auth status >/dev/null 2>&1 && github=1
fi

if ((github == 0)); then
  echo "Mode: local (no GitHub remote or gh not logged in)"
  mapfile -t branches < <(git for-each-ref --format='%(refname:short)' 'refs/heads/feat/*' 'refs/heads/fix/*')
  if ((${#branches[@]})); then
    echo
    echo "## Branches"
    for b in "${branches[@]}"; do
      slug="${b#*/}"
      spec="docs/specs/$slug.md"
      if git cat-file -e "$b:$spec" 2>/dev/null; then
        echo "- $b: $(slices "$b" "$spec") slices done"
      else
        echo "- $b: no spec"
      fi
    done
  fi
  mapfile -t goals < <(direction)
  if ((${#goals[@]})); then
    echo
    echo "## Direction"
    printf -- '- %s\n' "${goals[@]}"
  fi
  exit 0
fi

echo "Mode: GitHub"

decisions="$(gh issue list --label needs-decision --state open --limit 50 --json number,title,url,comments \
  --jq '.[] | "- #\(.number) \(.title) \(.url)\n  Question: \((.comments | last | .body // "no comment") | gsub("\\s+"; " ") | .[0:500])"' 2>/dev/null)"
if [[ -n "$decisions" ]]; then
  echo
  echo "## Decisions"
  echo "$decisions"
fi

prs="$(gh pr list --state open --limit 50 --json number,title,headRefName,isDraft,url,body,statusCheckRollup --jq '
  .[] |
  (.statusCheckRollup // []) as $c |
  (if ($c | length) == 0 then "no checks"
   elif any($c[]; ((.conclusion // .state // "") | ascii_upcase) as $s | $s == "FAILURE" or $s == "ERROR" or $s == "TIMED_OUT" or $s == "CANCELLED" or $s == "ACTION_REQUIRED") then "failing"
   elif any($c[]; ((.status // "COMPLETED") != "COMPLETED") or (((.state // "") | ascii_upcase) == "PENDING")) then "running"
   else "passing" end) as $checks |
  ((.body // "") | split("\n") | map(select(startswith("Risk:"))) | first // "Risk: not stated") as $risk |
  "- #\(.number) \(.title)\(if .isDraft then " (draft)" else "" end) [\($checks)] \($risk) \(.url)"' 2>/dev/null)"
if [[ -n "$prs" ]]; then
  echo
  echo "## Pull requests"
  echo "$prs"
fi

ready="$(gh issue list --label ready --state open --limit 200 --json number --jq length 2>/dev/null || echo 0)"
building="$(gh issue list --label building --state open --limit 200 --json number --jq length 2>/dev/null || echo 0)"
if ((ready + building)); then
  echo
  echo "## Board"
  echo "ready $ready, building $building (at most 3 building)"
fi

mapfile -t goals < <(direction)
if ((${#goals[@]})); then
  titles="$(gh issue list --state open --limit 200 --json title --jq '.[].title' 2>/dev/null | tr '[:upper:]' '[:lower:]')"
  echo
  echo "## Direction"
  for g in "${goals[@]}"; do
    if grep -qiF -- "$(tr '[:upper:]' '[:lower:]' <<<"$g")" <<<"$titles"; then
      echo "- $g (has an open issue)"
    else
      echo "- $g"
    fi
  done
fi

free="$(gh issue list --state open --limit 50 --json number,title,labels \
  --jq '.[] | select((.labels | map(.name) | any(. == "needs-decision" or . == "ready" or . == "building" or . == "review")) | not) | "- #\(.number) \(.title)"' 2>/dev/null)"
if [[ -n "$free" ]]; then
  echo
  echo "## Issues without a label"
  echo "$free"
fi
