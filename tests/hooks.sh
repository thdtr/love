#!/usr/bin/env bash
# Feeds each hook script the JSON Claude Code sends and checks the result.
#   bash tests/hooks.sh

set -uo pipefail

scripts="$(cd "$(dirname "$0")/../plugins/love/scripts" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=0

pass() { echo "ok   $1"; }
fail() {
  echo "FAIL $1"
  echo "     $2"
  failures=$((failures + 1))
}

new_repo() {
  repo="$tmp/repo-$RANDOM"
  git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com
  git -C "$repo" config user.name t
  git -C "$repo" config commit.gpgsign false
}

payload() { # event, last message, stop_hook_active, command
  jq -cn --arg e "$1" --arg cwd "$repo" --arg m "${2:-Finished.}" --argjson s "${3:-false}" \
    --arg c "${4:-git commit -m x}" \
    '{hook_event_name: $e, cwd: $cwd, last_assistant_message: $m, stop_hook_active: $s, tool_input: {command: $c}}'
}

run() { # script, stdin. Sets code, out, err.
  out="$(printf '%s' "$2" | bash "$scripts/$1" 2>"$tmp/err")"
  code=$?
  err="$(<"$tmp/err")"
}

reset_gate() { rm -f "$repo/.git/love-gate-ok" "$repo/.git/love-gate-fail"; }

# gate.sh

new_repo
echo 'x = 1' >"$repo/app.py"

LOVE_GATE=false run gate.sh "$(payload PreToolUse)"
if [[ $code == 2 && "$err" == *"Quick gate failed"* ]]; then pass "failed gate blocks the commit"; else fail "failed gate blocks the commit" "code=$code err=$err"; fi

reset_gate
LOVE_GATE=false run gate.sh "$(payload PreToolUse Finished. false 'for c in git jq; do command -v "$c"; done')"
if [[ $code == 0 && -z "$err" ]]; then pass "a command that isn't a commit is not gated"; else fail "a command that isn't a commit is not gated" "code=$code err=$err"; fi

reset_gate
LOVE_GATE=false run gate.sh "$(payload PreToolUse Finished. false 'git add app.py && git -C . commit -m "$MSG"')"
if [[ $code == 2 ]]; then pass "a commit inside a compound command is gated"; else fail "a commit inside a compound command is gated" "code=$code"; fi

reset_gate
LOVE_GATE=false run gate.sh "$(payload Stop)"
if [[ $code == 0 && "$out" == *additionalContext* ]]; then pass "a failed gate goes back to Claude on Stop"; else fail "a failed gate goes back to Claude on Stop" "code=$code out=$out"; fi

LOVE_GATE=false run gate.sh "$(payload Stop Finished. true)"
if [[ $code == 0 && -z "$out" ]]; then pass "the same failure after a block lets the turn end"; else fail "the same failure after a block lets the turn end" "code=$code out=$out"; fi

reset_gate
LOVE_GATE=false run gate.sh "$(payload Stop 'Which one do you want?')"
if [[ $code == 0 && -z "$out" ]]; then pass "a turn ending in a question is not blocked"; else fail "a turn ending in a question is not blocked" "code=$code out=$out"; fi

reset_gate
: >"$tmp/runs"
LOVE_GATE="echo run >>'$tmp/runs'" run gate.sh "$(payload Stop)"
LOVE_GATE="echo run >>'$tmp/runs'" run gate.sh "$(payload Stop)"
runs="$(wc -l <"$tmp/runs")"
if [[ $code == 0 && $runs == 1 ]]; then pass "a passing gate is not run again for the same files"; else fail "a passing gate is not run again for the same files" "code=$code runs=$runs"; fi

reset_gate
LOVE_GATE='echo "$LOVE_CHANGED" >"'"$tmp"'/changed"' run gate.sh "$(payload PreToolUse)"
if [[ $code == 0 && "$(cat "$tmp/changed")" == "app.py" ]]; then pass "the gate gets the changed files in LOVE_CHANGED"; else fail "the gate gets the changed files in LOVE_CHANGED" "code=$code changed=$(cat "$tmp/changed")"; fi

run gate.sh "$(payload PreToolUse)"
if [[ $code == 0 && -z "$err" ]]; then pass "without LOVE_GATE the gate does nothing"; else fail "without LOVE_GATE the gate does nothing" "code=$code err=$err"; fi

bytes() { head -c "$1" /dev/zero | tr '\0' x; }

new_repo
mkdir -p "$repo/docs/specs"
bytes 16001 >"$repo/docs/specs/big.md"
LOVE_GATE=true run gate.sh "$(payload PreToolUse)"
if [[ $code == 2 && "$err" == *"docs/specs/big.md has 16001 bytes, the limit is 16000"* ]]; then pass "a spec over 16000 bytes blocks the commit"; else fail "a spec over 16000 bytes blocks the commit" "code=$code err=$err"; fi

new_repo
mkdir -p "$repo/docs"
bytes 6001 >"$repo/AGENTS.md"
bytes 16000 >"$repo/docs/PROJECT.md"
bytes 90000 >"$repo/PROJECT.md"
LOVE_GATE=true run gate.sh "$(payload PreToolUse)"
if [[ $code == 2 && "$err" == *"AGENTS.md has 6001 bytes"* && "$err" != *"PROJECT.md"* ]]; then pass "AGENTS.md over 6000 bytes blocks, PROJECT.md at its limit and other files pass"; else fail "AGENTS.md over 6000 bytes blocks, PROJECT.md at its limit and other files pass" "code=$code err=$err"; fi

new_repo
seq 1 200 | sed 's/$/ a line much longer than the old limits ever looked at/' >"$repo/AGENTS.md"
LOVE_GATE=true run gate.sh "$(payload PreToolUse)"
if [[ $code == 2 && "$err" == *"AGENTS.md has"*"bytes"* ]]; then pass "long lines count against the limit"; else fail "long lines count against the limit" "code=$code err=$err"; fi

# gate.sh formats the changed files

new_repo
printf 'x  =  1\n' >"$repo/app.py"
printf 'y  =  2\n' >"$repo/lib.py"
git -C "$repo" add app.py
squeeze='f="$1"; sed -i "s/  */ /g" "$f"'
LOVE_FORMAT="$squeeze" LOVE_GATE=true run gate.sh "$(payload PreToolUse)"
if [[ $code == 0 && "$(cat "$repo/app.py")" == "x = 1" && "$(cat "$repo/lib.py")" == "y = 2" ]]; then pass "the gate formats every changed file"; else fail "the gate formats every changed file" "code=$code app=$(cat "$repo/app.py") lib=$(cat "$repo/lib.py")"; fi
if [[ "$(git -C "$repo" show :app.py)" == "x = 1" ]]; then pass "a fully staged file is staged again after formatting"; else fail "a fully staged file is staged again after formatting" "index=$(git -C "$repo" show :app.py)"; fi
if ! git -C "$repo" ls-files --error-unmatch lib.py >/dev/null 2>&1; then pass "an unstaged file stays unstaged"; else fail "an unstaged file stays unstaged" "lib.py was added"; fi

new_repo
printf 'x  =  1\n' >"$repo/app.py"
git -C "$repo" add app.py
printf 'x  =  1\nz  =  3\n' >"$repo/app.py"
LOVE_FORMAT="$squeeze" LOVE_GATE=true run gate.sh "$(payload PreToolUse)"
if [[ "$(git -C "$repo" show :app.py)" == "x  =  1" ]]; then pass "a partly staged file keeps its staged version"; else fail "a partly staged file keeps its staged version" "index=$(git -C "$repo" show :app.py)"; fi

new_repo
printf 'x = 1\n' >"$repo/app.py"
rm -f "$tmp/formats"
LOVE_FORMAT="echo run >>'$tmp/formats'" LOVE_GATE=true run gate.sh "$(payload Stop)"
LOVE_FORMAT="echo run >>'$tmp/formats'" LOVE_GATE=true run gate.sh "$(payload Stop)"
runs="$(wc -l <"$tmp/formats")"
if [[ $runs == 1 ]]; then pass "files that already passed are not formatted again"; else fail "files that already passed are not formatted again" "runs=$runs"; fi

new_repo
printf 'x = 1\n' >"$repo/app.py"
LOVE_FORMAT='echo boom >&2; exit 1' LOVE_GATE=true run gate.sh "$(payload PreToolUse)"
if [[ $code == 0 && -z "$err" ]]; then pass "a formatter failure doesn't block the commit"; else fail "a formatter failure doesn't block the commit" "code=$code err=$err"; fi

# format.sh

new_repo
echo 'x = 1' >"$repo/app.py"
file_payload="$(jq -cn --arg p "$repo/app.py" '{tool_input: {file_path: $p}}')"

rm -f "$tmp/formatted"
MARK="$tmp/formatted" LOVE_FORMAT='touch "$MARK"; true' run format.sh "$file_payload"
if [[ $code == 0 && -f "$tmp/formatted" ]]; then pass "format runs on the edited file"; else fail "format runs on the edited file" "code=$code err=$err"; fi

LOVE_FORMAT='echo boom >&2; exit 1' run format.sh "$file_payload"
if [[ $code == 0 && -z "$err" ]]; then pass "a formatter failure stays silent"; else fail "a formatter failure stays silent" "code=$code err=$err"; fi

# secrets.sh

bin="$tmp/bin"
mkdir -p "$bin"
printf '#!/usr/bin/env bash\necho "leak found"; exit 1\n' >"$bin/gitleaks"
chmod +x "$bin/gitleaks"

PATH="$bin:$PATH" run secrets.sh "$(payload PreToolUse)"
if [[ $code == 2 && "$err" == *"Commit blocked"* ]]; then pass "a secret blocks the commit"; else fail "a secret blocks the commit" "code=$code err=$err"; fi

PATH="$bin:$PATH" run secrets.sh "$(payload PreToolUse Finished. false 'echo "$HOME"')"
if [[ $code == 0 ]]; then pass "the secret scan skips commands that aren't a commit"; else fail "the secret scan skips commands that aren't a commit" "code=$code err=$err"; fi

# main-guard.sh

code_gate="$tmp/code-gate.sh"
cat >"$code_gate" <<'EOF'
#!/usr/bin/env bash
[[ "${1:-}" == --code ]] || exit 0
for f in $LOVE_CHANGED; do [[ "$f" == *.py ]] && echo "$f"; done
exit 0
EOF
chmod +x "$code_gate"

new_repo
echo seed >"$repo/README.md"
git -C "$repo" add README.md && git -C "$repo" commit -qm seed
echo 'x = 1' >"$repo/app.py"
git -C "$repo" add app.py
LOVE_GATE="$code_gate" run main-guard.sh "$(payload PreToolUse)"
if [[ $code == 2 && "$err" == *"app.py"* ]]; then pass "code committed on main is blocked"; else fail "code committed on main is blocked" "code=$code err=$err"; fi

git -C "$repo" reset -q
echo more >>"$repo/README.md"
git -C "$repo" add README.md
LOVE_GATE="$code_gate" run main-guard.sh "$(payload PreToolUse)"
if [[ $code == 0 ]]; then pass "docs committed on main pass"; else fail "docs committed on main pass" "code=$code err=$err"; fi

git -C "$repo" commit -qm docs
echo 'y = 2' >>"$repo/README.md"
echo 'x = 1' >"$repo/app.py"
git -C "$repo" add app.py && git -C "$repo" commit -qm code-sneak 2>/dev/null
echo 'x = 2' >"$repo/app.py"
LOVE_GATE="$code_gate" run main-guard.sh "$(payload PreToolUse Finished. false 'git commit -am x')"
if [[ $code == 2 ]]; then pass "git commit -a on main with modified code is blocked"; else fail "git commit -a on main with modified code is blocked" "code=$code err=$err"; fi

git -C "$repo" switch -qc feat/x
LOVE_GATE="$code_gate" run main-guard.sh "$(payload PreToolUse Finished. false 'git commit -am x')"
if [[ $code == 0 ]]; then pass "code committed on a branch passes"; else fail "code committed on a branch passes" "code=$code err=$err"; fi

git -C "$repo" switch -q main
: >"$repo/.git/SQUASH_MSG"
LOVE_GATE="$code_gate" run main-guard.sh "$(payload PreToolUse Finished. false 'git commit -am x')"
if [[ $code == 0 ]]; then pass "finishing a squash merge on main passes"; else fail "finishing a squash merge on main passes" "code=$code err=$err"; fi
rm -f "$repo/.git/SQUASH_MSG"

# test-guard.sh

new_repo
mkdir -p "$repo/src/Shop" "$repo/tests/Shop.Tests"
printf 'public static class Price { public static int Of(int x) => x; }\n' >"$repo/src/Shop/Price.cs"
cat >"$repo/tests/Shop.Tests/PriceTests.cs" <<'CS'
public sealed class PriceTests
{
    [Fact]
    public void Keeps_the_price()
    {
        Assert.Equal(1, Price.Of(1));
        Assert.Equal(2, Price.Of(2));
    }
}
CS
printf 'public sealed class OldTests { [Fact] public void Works() => Assert.True(true); }\n' >"$repo/tests/Shop.Tests/OldTests.cs"
git -C "$repo" add -A && git -C "$repo" commit -qm seed
tests_file="$repo/tests/Shop.Tests/PriceTests.cs"

guard() { LOVE_GATE=true run test-guard.sh "$(payload PreToolUse Finished. false "$1")"; }
reset_repo() { git -C "$repo" reset -q --hard && git -C "$repo" clean -qfd; }

sed -i '/Price.Of(2)/d' "$tests_file"
git -C "$repo" add -A
guard 'git commit -m "feat: x"'
if [[ $code == 2 && "$err" == *"PriceTests.cs: 1 line(s) removed or changed"* && "$err" == *"Test-change:"* ]]; then pass "a removed assert blocks the commit"; else fail "a removed assert blocks the commit" "code=$code err=$err"; fi

guard "git commit -m \"\$(cat <<'EOF'
feat: x

Test-change: Of(2) is no longer supported, see the spec
EOF
)\""
if [[ $code == 0 ]]; then pass "a Test-change line lets it through"; else fail "a Test-change line lets it through" "code=$code err=$err"; fi

printf 'Test-change: renamed\n' >"$repo/msg.txt"
guard 'git commit -F msg.txt'
if [[ $code == 0 ]]; then pass "a Test-change line in a -F file lets it through"; else fail "a Test-change line in a -F file lets it through" "code=$code err=$err"; fi

guard 'git commit -m "Test-change: "'
if [[ $code == 2 ]]; then pass "an empty Test-change line doesn't count"; else fail "an empty Test-change line doesn't count" "code=$code"; fi

reset_repo
sed -i 's/^}$/    [Fact]\n    public void Keeps_zero() => Assert.Equal(0, Price.Of(0));\n}/' "$tests_file"
printf 'public static class Tax { public static int Of(int x) => x; }\n' >"$repo/src/Shop/Tax.cs"
git -C "$repo" add -A
guard 'git commit -m "feat: b"'
if [[ $code == 0 ]]; then pass "new tests in an existing file pass"; else fail "new tests in an existing file pass" "code=$code err=$err"; fi

for marker in '[Fact(Skip = "flaky")]' '[Theory(Explicit = true)]' 'Assert.Skip("later");' 'new TheoryDataRow<int>(1).WithSkip("later");'; do
  reset_repo
  printf 'public sealed class NewTests\n{\n    %s\n    public void A() { }\n}\n' "$marker" >"$repo/tests/Shop.Tests/NewTests.cs"
  git -C "$repo" add -A
  guard 'git commit -m x'
  if [[ $code == 2 && "$err" == *"NewTests.cs: skip added"* ]]; then pass "$marker blocks the commit"; else fail "$marker blocks the commit" "code=$code err=$err"; fi
done

reset_repo
cat >"$repo/tests/Shop.Tests/EnvTests.cs" <<'CS'
public sealed class EnvTests
{
    [Fact]
    public void Needs_the_font()
    {
        Assert.SkipWhen(font is null, "needs git lfs pull");
        Assert.SkipUnless(OnPath("godot"), "needs Godot");
        Assert.Equal([1, 2], items.Skip(1).Take(2));
        Assert.True(Skip == count);
    }
}
CS
git -C "$repo" add -A
guard 'git commit -m x'
if [[ $code == 0 ]]; then pass "conditional skips and LINQ Skip pass"; else fail "conditional skips and LINQ Skip pass" "code=$code err=$err"; fi

reset_repo
git -C "$repo" rm -q tests/Shop.Tests/OldTests.cs
guard 'git commit -m x'
if [[ $code == 2 && "$err" == *"OldTests.cs: deleted"* ]]; then pass "a deleted test file blocks the commit"; else fail "a deleted test file blocks the commit" "code=$code err=$err"; fi

reset_repo
printf 'public static class Price { public static int Of(int x) => x + 0; }\n' >"$repo/src/Shop/Price.cs"
git -C "$repo" add -A
guard 'git commit -m x'
if [[ $code == 0 ]]; then pass "code changes alone pass"; else fail "code changes alone pass" "code=$code err=$err"; fi

reset_repo
printf '{"version": 1}\n' >"$repo/tests/Shop.Tests/packages.lock.json"
git -C "$repo" add -A && git -C "$repo" commit -qm lock
printf '{"version": 2}\n' >"$repo/tests/Shop.Tests/packages.lock.json"
git -C "$repo" add -A
guard 'git commit -m x'
if [[ $code == 0 ]]; then pass "files in tests/ that aren't C# pass"; else fail "files in tests/ that aren't C# pass" "code=$code err=$err"; fi

reset_repo
sed -i 's/^        Assert.Equal(1/\tAssert.Equal(1/' "$tests_file"
git -C "$repo" add -A
guard 'git commit -m x'
if [[ $code == 0 ]]; then pass "whitespace changes in a test pass"; else fail "whitespace changes in a test pass" "code=$code err=$err"; fi

reset_repo
sed -i 's/Assert.Equal(2, Price.Of(2))/Assert.Equal(3, Price.Of(2))/' "$tests_file"
guard 'git commit -am x'
if [[ $code == 2 ]]; then pass "git commit -a sees an unstaged expected value change"; else fail "git commit -a sees an unstaged expected value change" "code=$code err=$err"; fi

guard 'git commit -m x'
if [[ $code == 0 ]]; then pass "without -a only staged changes count"; else fail "without -a only staged changes count" "code=$code err=$err"; fi

git -C "$repo" add -A && git -C "$repo" commit -qm "change" -m "Test-change: x"
guard 'git commit --amend --no-edit'
if [[ $code == 0 ]]; then pass "amending a commit that has a Test-change line passes"; else fail "amending a commit that has a Test-change line passes" "code=$code err=$err"; fi

run test-guard.sh "$(payload PreToolUse Finished. false 'git commit -am x')"
if [[ $code == 0 && -z "$err" ]]; then pass "without LOVE_GATE the test guard does nothing"; else fail "without LOVE_GATE the test guard does nothing" "code=$code err=$err"; fi

guard 'git status'
if [[ $code == 0 ]]; then pass "the test guard skips commands that aren't a commit"; else fail "the test guard skips commands that aren't a commit" "code=$code err=$err"; fi

# merge-guard.sh

fake_gh() { # exit code, output
  printf '#!/usr/bin/env bash\necho "$*" >"%s/gh-args"\necho "%s"\nexit %s\n' "$tmp" "$2" "$1" >"$bin/gh"
  chmod +x "$bin/gh"
}

fake_gh 0 "all checks passed"
PATH="$bin:$PATH" run merge-guard.sh "$(payload PreToolUse Finished. false 'gh pr merge 12 --squash --delete-branch')"
if [[ $code == 0 && "$(cat "$tmp/gh-args")" == "pr checks 12" ]]; then pass "a merge with every check green passes"; else fail "a merge with every check green passes" "code=$code args=$(cat "$tmp/gh-args")"; fi

fake_gh 8 "build pending"
PATH="$bin:$PATH" run merge-guard.sh "$(payload PreToolUse Finished. false 'gh pr merge --squash')"
if [[ $code == 2 && "$err" == *"still running"* && "$(cat "$tmp/gh-args")" == "pr checks" ]]; then pass "a merge with a running check is blocked"; else fail "a merge with a running check is blocked" "code=$code err=$err"; fi

fake_gh 1 "build fail"
PATH="$bin:$PATH" run merge-guard.sh "$(payload PreToolUse Finished. false 'gh pr merge 12 --squash')"
if [[ $code == 2 && "$err" == *"failed"* ]]; then pass "a merge with a failing check is blocked"; else fail "a merge with a failing check is blocked" "code=$code err=$err"; fi

fake_gh 1 "no checks reported on the 'x' branch"
PATH="$bin:$PATH" run merge-guard.sh "$(payload PreToolUse Finished. false 'gh pr merge 12')"
if [[ $code == 0 ]]; then pass "a repository with no checks can merge"; else fail "a repository with no checks can merge" "code=$code err=$err"; fi

fake_gh 1 "build fail"
PATH="$bin:$PATH" run merge-guard.sh "$(payload PreToolUse Finished. false 'gh pr view 12')"
if [[ $code == 0 ]]; then pass "other gh commands are not guarded"; else fail "other gh commands are not guarded" "code=$code err=$err"; fi

echo
if ((failures == 0)); then echo "all passed"; else
  echo "$failures failed"
  exit 1
fi
