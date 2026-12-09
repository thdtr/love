#!/usr/bin/env bash
# PreToolUse on Bash. Claude Code adapter for commit-check.sh and merge-check.sh:
# a refusal is exit 2 with the reason on stderr.

set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
if ! command -v jq >/dev/null 2>&1; then
  echo "love: jq not found, commit and merge checks skipped" >&2
  exit 0
fi

input="$(cat)"
cwd="$(jq -r '.cwd // empty' <<<"$input")"
cmd="$(jq -r '.tool_input.command // empty' <<<"$input")"
[[ -n "$cmd" ]] || exit 0

for check in commit-check.sh merge-check.sh; do
  if ! reason="$(bash "$here/$check" "${cwd:-$PWD}" "$cmd")"; then
    echo "$reason" >&2
    exit 2
  fi
done
exit 0
