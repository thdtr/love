#!/usr/bin/env bash
# Tests for the scripts the skills run instead of many tool calls:
# doctor.sh, inbox.sh, pr-state.sh and ci-log.sh.
#   bash tests/scripts.sh

set -uo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
scripts="$here/plugins/love/scripts"
githooks="$here/plugins/love/skills/kickoff/templates/githooks"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=0

pass() { echo "ok   $1"; }
fail() {
  echo "FAIL $1"
  echo "     $2"
  failures=$((failures + 1))
}
check() { # name, condition result (0 = pass), detail
  if [[ "$2" == 0 ]]; then pass "$1"; else fail "$1" "$3"; fi
}

new_repo() {
  repo="$tmp/repo-$RANDOM$RANDOM"
  git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com
  git -C "$repo" config user.name t
  git -C "$repo" config commit.gpgsign false
}
run() { # script, arguments. Runs inside $repo with $bin first on PATH. Sets code, out.
  local script="$1"
  shift
  out="$(cd "$repo" && PATH="$bin:$PATH" bash "$scripts/$script" "$@" 2>&1)"
  code=$?
}

# A gh that answers from files: $tmp/gh/<first two args joined by _>, plus the
# exit code in <name>.code. It also logs its arguments.
bin="$tmp/bin"
mkdir -p "$bin" "$tmp/gh"
cat >"$bin/gh" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$tmp/gh-log"
[[ "\$1 \$2" == "auth status" ]] && exit 0
key="\$1_\$2"
[[ "\$1 \$2 \$3" == "run view "* && " \$* " == *" --log-failed "* ]] && key=run_log
[[ "\$1 \$2" == "issue list" ]] && for l in needs-decision ready building; do [[ " \$* " == *" --label \$l "* ]] && key="issue_list_\$l"; done
if [[ -f "$tmp/gh/\$key" ]]; then
  out="\$(cat "$tmp/gh/\$key")"
  # --jq runs on the canned JSON like gh would.
  jq_filter=""
  args=("\$@")
  for ((i = 0; i < \${#args[@]}; i++)); do [[ "\${args[i]}" == --jq ]] && jq_filter="\${args[i+1]}"; done
  if [[ -n "\$jq_filter" ]]; then jq -r "\$jq_filter" <<<"\$out"; else echo "\$out"; fi
fi
exit "\$(cat "$tmp/gh/\$key.code" 2>/dev/null || echo 0)"
EOF
chmod +x "$bin/gh"

# doctor.sh

new_repo
run doctor.sh
check "doctor reports a repository love didn't set up" "$([[ "$out" == *"not set up by love"* && "$out" == *"ok    git"* ]]; echo $?)" "code=$code out=$out"

mkdir -p "$repo/scripts"
touch "$repo/AGENTS.md"
printf '#!/usr/bin/env bash\n' >"$repo/scripts/gate.sh"
chmod +x "$repo/scripts/gate.sh"
run doctor.sh
check "doctor sends a project without .githooks to /kickoff" "$([[ $code == 1 && "$out" == *"miss  git hooks: no .githooks/"* ]]; echo $?)" "code=$code out=$out"

cp -r "$githooks" "$repo/.githooks"
chmod +x "$repo/.githooks/pre-commit" "$repo/.githooks/commit-msg"
run doctor.sh
check "doctor gives the command that turns the hooks on" "$([[ $code == 1 && "$out" == *"git config core.hooksPath .githooks"* ]]; echo $?)" "code=$code out=$out"

run doctor.sh --fix
check "doctor --fix turns the hooks on" "$([[ "$out" == *"turned on now"* && "$(git -C "$repo" config core.hooksPath)" == .githooks ]]; echo $?)" "code=$code out=$out"

chmod -x "$repo/.githooks/commit-msg"
run doctor.sh
check "doctor reports a hook that isn't executable" "$([[ $code == 1 && "$out" == *"chmod +x .githooks/commit-msg"* ]]; echo $?)" "code=$code out=$out"

# inbox.sh

new_repo
mkdir -p "$repo/docs/specs"
printf '# Shop\n\n## Direction\n\n- Checkout with card payment\n- Wishlist\n\n## Other\n\n- not a goal\n' >"$repo/docs/PROJECT.md"
git -C "$repo" add -A && git -C "$repo" commit -qm seed
git -C "$repo" switch -qc feat/checkout
printf '# Checkout\n\n## Slices\n\n### 1. Cart\n\n- [x] done\n\n### 2. Pay\n\n- [ ] done\n' >"$repo/docs/specs/checkout.md"
git -C "$repo" add -A && git -C "$repo" commit -qm spec
git -C "$repo" switch -qc fix/typo main
run inbox.sh
check "inbox without GitHub lists branches with their slices and the goals" "$([[ "$out" == *"Mode: local"* && "$out" == *"feat/checkout: 1/2 slices done"* && "$out" == *"fix/typo: no spec"* && "$out" == *"- Wishlist"* && "$out" != *"not a goal"* ]]; echo $?)" "out=$out"

git -C "$repo" remote add origin https://github.com/acme/shop.git
cat >"$tmp/gh/issue_list_needs-decision" <<'EOF'
[{"number": 4, "title": "Refunds", "url": "https://github.com/acme/shop/issues/4", "comments": [{"body": "old"}, {"body": "Decision needed: full or partial refunds?\nRecommended: full."}]}]
EOF
echo '[{"number": 1}, {"number": 2}]' >"$tmp/gh/issue_list_ready"
echo '[{"number": 3}]' >"$tmp/gh/issue_list_building"
cat >"$tmp/gh/issue_list" <<'EOF'
[{"number": 9, "title": "Checkout with card payment", "labels": [{"name": "ready"}]}, {"number": 10, "title": "Dark mode", "labels": []}]
EOF
cat >"$tmp/gh/pr_list" <<'EOF'
[
 {"number": 7, "title": "Wishlist", "headRefName": "feat/wishlist", "isDraft": false, "url": "u7", "body": "Risk: low, small\n\n## Decide", "statusCheckRollup": [{"status": "COMPLETED", "conclusion": "SUCCESS"}]},
 {"number": 8, "title": "Search", "headRefName": "feat/search", "isDraft": false, "url": "u8", "body": "", "statusCheckRollup": [{"status": "COMPLETED", "conclusion": "FAILURE"}, {"status": "IN_PROGRESS", "conclusion": null}]},
 {"number": 11, "title": "Tags", "headRefName": "feat/tags", "isDraft": true, "url": "u11", "body": "Risk: high, auth", "statusCheckRollup": [{"status": "QUEUED", "conclusion": null}]}
]
EOF
run inbox.sh
check "inbox shows each decision with its last comment" "$([[ "$out" == *"#4 Refunds"* && "$out" == *"Question: Decision needed: full or partial refunds? Recommended: full."* && "$out" != *"old"* ]]; echo $?)" "out=$out"
check "inbox gives each PR its check state and Risk line" "$([[ "$out" == *"#7 Wishlist [passing] Risk: low, small u7"* && "$out" == *"#8 Search [failing] Risk: not stated"* && "$out" == *"#11 Tags (draft) [running] Risk: high, auth"* ]]; echo $?)" "out=$out"
check "inbox counts the board and marks goals that have an issue" "$([[ "$out" == *"ready 2, building 1"* && "$out" == *"- Checkout with card payment (has an open issue)"* && "$out" == *$'\n- Wishlist'* ]]; echo $?)" "out=$out"
check "inbox lists issues without a board label" "$([[ "$out" == *"#10 Dark mode"* && "$out" != *"#9 Checkout"* ]]; echo $?)" "out=$out"

# pr-state.sh

new_repo
mkdir -p "$repo/scripts" "$repo/docs/specs" "$repo/src"
cat >"$repo/scripts/gate.sh" <<'EOF'
#!/usr/bin/env bash
[[ "${1:-}" == --code ]] && for f in $LOVE_CHANGED; do [[ "$f" == src/* ]] && echo "$f"; done
exit 0
EOF
echo seed >"$repo/README.md"
git -C "$repo" add -A && git -C "$repo" commit -qm seed
git -C "$repo" switch -qc feat/wishlist
seq 1 10 >"$repo/src/app.ts"
spec() { # review line
  printf '# Wishlist\n\nIssue: #12\nBranch: feat/wishlist\n\n## Slices\n\n### 1. Save\n\n- [x] done\n- Verify: `t`\n\n### 2. List\n\n- [%s] done\n- Verify: `t`\n%s' "$1" "${2:+$'\n## Review\n\n'$2$'\n'}" >"$repo/docs/specs/wishlist.md"
}
spec " " ""
git -C "$repo" add -A && git -C "$repo" commit -qm "feat(wishlist): save"
run pr-state.sh
check "pr-state counts slices and asks to finish them" "$([[ "$out" == *"slices: 1/2 checked"* && "$out" == *"next: Finish the slices"* && "$out" == *"issue: #12"* && "$out" == *"review: none"* ]]; echo $?)" "out=$out"
check "pr-state counts code lines and sees no remote" "$([[ "$out" == *"risk: low, 10 code lines changed"* && "$out" == *"remote: none"* ]]; echo $?)" "out=$out"

spec x ""
git -C "$repo" commit -qam "feat(wishlist): list"
sha="$(git -C "$repo" rev-parse --short HEAD)"
spec x "$sha, no blockers, full gate passed"
git -C "$repo" commit -qam "docs: review"
run pr-state.sh
check "a review with no code after it skips the full gate" "$([[ "$out" == *"review: $sha, no code changes after it"* && "$out" == *"full gate: passed at the review"* && "$out" != *"next:"* ]]; echo $?)" "out=$out"

mkdir -p "$repo/src/auth"
echo x >"$repo/src/auth/login.ts"
git -C "$repo" add -A && git -C "$repo" commit -qm "feat(wishlist): login"
run pr-state.sh
check "code after the review asks for the review again" "$([[ "$out" == *"code changed after it: src/auth/login.ts"* && "$out" == *"full gate: run scripts/gate.sh --all"* && "$out" == *"next: Code changed after the review"* ]]; echo $?)" "out=$out"
check "an auth path makes the risk high" "$([[ "$out" == *"risk: high, touches src/auth/login.ts"* ]]; echo $?)" "out=$out"

git -C "$repo" switch -q main
echo dirty >>"$repo/README.md"
run pr-state.sh
check "pr-state flags the default branch and uncommitted files" "$([[ "$out" == *"next: You're on the default branch"* && "$out" == *"uncommitted: 1 file(s)"* ]]; echo $?)" "out=$out"

# ci-log.sh

new_repo
git -C "$repo" commit -q --allow-empty -m seed
echo '[{"databaseId": 99}]' >"$tmp/gh/run_list"
echo '{"name": "ci", "url": "https://x/99", "headSha": "abcdef123", "conclusion": "failure"}' >"$tmp/gh/run_view"
{
  for i in $(seq 1 300); do printf 'gate\tTest\t2026-12-05T20:35:11.0000000Z noise line %s\n' "$i"; done
  printf 'gate\tTest\t2026-12-05T20:35:12.0000000Z ##[group]Run scripts/gate.sh --all\n'
  printf 'gate\tTest\t2026-12-05T20:35:12.0000000Z ^[[36;1mecho "error in the script source"^[[0m\n'
  printf 'gate\tTest\t2026-12-05T20:35:12.0000000Z ##[endgroup]\n'
  printf 'gate\tTest\t2026-12-05T20:35:13.0000000Z FAIL src/cart.test.ts > adds an item\n'
  printf 'gate\tTest\t2026-12-05T20:35:13.0000000Z \033[31mexpected 2, got 3\033[0m\n'
  printf 'gate\tTest\t2026-12-05T20:35:14.0000000Z ##[error]Process completed with exit code 1.\n'
} >"$tmp/gh/run_log"
run ci-log.sh
lines="$(wc -l <<<"$out")"
check "ci-log keeps the failure and its context, not the noise" "$([[ "$out" == *"== gate / Test"* && "$out" == *"FAIL src/cart.test.ts > adds an item"* && "$out" == *"expected 2, got 3"* && "$out" != *"noise line 100"* && $lines -lt 20 ]]; echo $?)" "lines=$lines out=$out"
check "ci-log drops step scripts, timestamps and colors" "$([[ "$out" == *"Run scripts/gate.sh --all"* && "$out" != *"error in the script source"* && "$out" != *"2026-12-05T"* && "$out" != *$'\033'* ]]; echo $?)" "out=$out"
check "ci-log saves the full log under .git/love" "$([[ "$out" == *"full log: $repo/.git/love/ci-99.log (306 lines)"* && -f "$repo/.git/love/ci-99.log" ]]; echo $?)" "out=$out"

echo '[]' >"$tmp/gh/run_list"
run ci-log.sh
check "ci-log says when there is no failed run" "$([[ $code == 0 && "$out" == "No failed run on main." ]]; echo $?)" "code=$code out=$out"

echo
if ((failures == 0)); then echo "all passed"; else
  echo "$failures failed"
  exit 1
fi
