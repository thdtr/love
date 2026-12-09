#!/usr/bin/env bash
# .love/bot/run.sh <issue>   builds one ready issue inside a container and opens its PR
#
# Needs podman, gh and ~/.config/love/bot.env (chmod 600) with
#   CLAUDE_CODE_OAUTH_TOKEN=...   from `claude setup-token`
#   GH_TOKEN=...                  fine-grained token for this repository only
#                                 (contents, issues and pull requests, read and write)

set -euo pipefail

issue="${1:?usage: run.sh <issue>}"
here="$(cd "$(dirname "$0")" && pwd)"
root="$(git -C "$here" rev-parse --show-toplevel)"
env_file="${LOVE_BOT_ENV:-$HOME/.config/love/bot.env}"
[[ -r "$env_file" ]] || { echo "Missing $env_file" >&2; exit 2; }

repo="$(cd "$root" && gh repo view --json nameWithOwner -q .nameWithOwner)"
image="love-bot-$(basename "$root" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9\n' '-')"
mkdir -p "$here/logs"
log="$here/logs/$issue.log"

podman build -q -t "$image" "$here" >/dev/null

podman run --rm -i \
  --cap-add NET_ADMIN --cap-add NET_RAW \
  --env-file "$env_file" \
  -e LOVE_BOT=1 -e REPO="$repo" -e ISSUE="$issue" \
  "$image" bash -s >"$log" 2>&1 <<'INNER'
set -euo pipefail
sudo /usr/local/bin/firewall.sh
gh auth setup-git
branch="$(gh issue view "$ISSUE" -R "$REPO" --json body -q .body | sed -n 's/^Branch: *//p' | head -1)"
[[ -n "$branch" ]] || { echo "Issue #$ISSUE has no Branch line"; exit 1; }
git clone -q --branch "$branch" "https://github.com/$REPO.git" work
cd work
# Ask rules still apply with --dangerously-skip-permissions and nobody can answer them here.
# --settings can only add rules, so the clone rewrites them: the bot needs push and issue create, every other ask becomes a deny.
if [[ -f .claude/settings.json ]]; then
  jq '.permissions.deny = ((.permissions.deny // []) + ((.permissions.ask // []) - ["Bash(git push *)", "Bash(gh issue create *)"])) | .permissions.ask = []' \
    .claude/settings.json >/tmp/settings.json
  mv /tmp/settings.json .claude/settings.json
  git update-index --skip-worktree .claude/settings.json
fi
# The commit checks are git hooks, turned on per clone.
[[ -d .githooks ]] && git config core.hooksPath .githooks
git config user.name "love bot"
git config user.email "love-bot@users.noreply.github.com"
claude plugin marketplace add thdtr/love >/dev/null
claude plugin install love@love >/dev/null
deny='{"permissions":{"deny":["Bash(gh pr merge *)","Bash(git push --force*)","Bash(git push -f*)"]}}'
run_claude() {
  local out status=0
  out="$(mktemp)"
  claude -p "$1" --dangerously-skip-permissions --permission-prompts none \
    --output-format json --settings "$deny" </dev/null >"$out" || status=$?
  jq -r '.result // empty' "$out" 2>/dev/null || cat "$out"
  if jq -e '(.permission_denials // []) | length > 0' "$out" >/dev/null 2>&1; then
    echo "Permission denials:"
    jq -c '.permission_denials[]' "$out"
    [[ $status != 0 ]] || status=1
  fi
  return "$status"
}
status=0
run_claude "/love:build #$ISSUE" || status=$?
# The container is removed on exit, so the commits reach the remote even when the build failed.
git push -u origin HEAD
[[ $status == 0 ]] || exit "$status"
labels="$(gh issue view "$ISSUE" -R "$REPO" --json labels -q '[.labels[].name] | join(",")')"
[[ ",$labels," == *",needs-decision,"* ]] && exit 0
run_claude "/love:wrap"
INNER
