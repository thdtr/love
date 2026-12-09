#!/usr/bin/env bash
# Stop. Claude Code adapter for the project's .githooks/lib/quick-gate.sh: a
# failure goes back to Claude as additionalContext.

set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

input="$(cat)"
cwd="$(jq -r '.cwd // empty' <<<"$input")"
stop_active="$(jq -r '.stop_hook_active // false' <<<"$input")"
last_msg="$(jq -r '.last_assistant_message // empty' <<<"$input")"

# A turn that ends with a question for the user is left alone.
trimmed="${last_msg%"${last_msg##*[![:space:]]}"}"
[[ "$trimmed" == *"?" ]] && exit 0

root="$(git -C "${cwd:-.}" rev-parse --show-toplevel 2>/dev/null)" || exit 0
gate="$root/.githooks/lib/quick-gate.sh"
[[ -f "$gate" ]] || exit 0

args=()
[[ "$stop_active" == true ]] && args+=(--repeat-ok)
if ! out="$(cd "$root" && bash "$gate" "${args[@]}" 2>&1)"; then
  jq -n --arg c "$out" '{hookSpecificOutput: {hookEventName: "Stop", additionalContext: $c}}'
fi
exit 0
