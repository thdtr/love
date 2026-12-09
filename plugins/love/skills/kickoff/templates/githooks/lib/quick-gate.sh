#!/usr/bin/env bash
# quick-gate.sh [--repeat-ok]
# Runs before each commit (pre-commit) and at the end of each turn (the
# Claude Code and Antigravity Stop hooks). Formats the changed files with
# scripts/format.sh, checks the size of the docs agents read and the shape of
# changed specs, and runs scripts/gate.sh with LOVE_CHANGED set to them.
# Exits 1 with the reason on stderr. A state that already passed isn't run
# again. --repeat-ok lets the same failure through a second time, so a Stop
# hook doesn't loop.

set -uo pipefail

repeat_ok=0
[[ "${1:-}" == --repeat-ok ]] && repeat_ok=1

root="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$root" || exit 0
lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
gate="${LOVE_GATE:-scripts/gate.sh}"
format="${LOVE_FORMAT:-}"
[[ -z "$format" && -f scripts/format.sh ]] && format=scripts/format.sh
[[ -n "${LOVE_GATE:-}" || -f "$gate" ]] || exit 0

mapfile -t changed < <(
  git -c core.quotepath=off status --porcelain -uall 2>/dev/null |
    sed -E 's/^.{3}//; s/.* -> //' | sort -u
)
((${#changed[@]})) || exit 0
existing=()
for f in "${changed[@]}"; do [[ -f "$f" ]] && existing+=("$f"); done

git_dir="$(git rev-parse --absolute-git-dir)"
ok_file="$git_dir/love-gate-ok"
fail_file="$git_dir/love-gate-fail"
state_hash() {
  {
    printf '%s\n' "${changed[@]}"
    ((${#existing[@]})) && cat -- "${existing[@]}"
    printf '%s' "$gate"
  } 2>/dev/null | git hash-object --stdin
}
hash="$(state_hash)"

[[ "$hash" == "$(cat "$ok_file" 2>/dev/null)" ]] && exit 0
((repeat_ok)) && [[ "$hash" == "$(cat "$fail_file" 2>/dev/null)" ]] && exit 0

# Most edits arrive through the shell, which no format-on-edit hook sees.
# Format every changed file here, and stage again the ones that were fully
# staged so the commit takes the formatted version.
if [[ -n "$format" ]] && ((${#existing[@]})); then
  restage=()
  for f in "${existing[@]}"; do
    git diff --quiet -- "$f" 2>/dev/null &&
      ! git diff --cached --quiet -- "$f" 2>/dev/null &&
      restage+=("$f")
    bash -c "$format \"\$1\"" _ "$root/$f" >/dev/null 2>&1 || true
  done
  ((${#restage[@]})) && git add -- "${restage[@]}" 2>/dev/null
  hash="$(state_hash)"
  [[ "$hash" == "$(cat "$ok_file" 2>/dev/null)" ]] && exit 0
fi

# Limits are in bytes: a line limit only made the lines longer.
limit_for() {
  case "$1" in
    AGENTS.md) echo 6000 ;;
    docs/PROJECT.md) echo 16000 ;;
    docs/specs/*.md) echo 16000 ;;
    *) echo 0 ;;
  esac
}

msg=""
specs=()
for f in "${existing[@]}"; do
  [[ "$f" == docs/specs/*.md ]] && specs+=("$f")
  max="$(limit_for "$f")"
  ((max)) || continue
  size="$(wc -c <"$f")"
  ((size > max)) && msg+="$f has $size bytes, the limit is $max."$'\n'
done
[[ -n "$msg" ]] && msg+="Cut what the code, the tests or git history already say. Don't move the text to another file."$'\n'
if ((${#specs[@]})) && ! lint="$(bash "$lib/spec-lint.sh" "${specs[@]}" 2>&1)"; then
  msg+="$lint"$'\n'
fi

if [[ -z "$msg" ]]; then
  if out="$(LOVE_CHANGED="${existing[*]:-}" bash -c "$gate" 2>&1)"; then
    echo "$hash" >"$ok_file"
    rm -f "$fail_file"
    exit 0
  fi
  msg="Quick gate failed. Fix the cause. Don't weaken tests or silence errors."$'\n'"$(tail -n 60 <<<"$out")"
fi

echo "$hash" >"$fail_file"
printf '%s\n' "${msg%$'\n'}" >&2
exit 1
