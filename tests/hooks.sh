#!/usr/bin/env bash
# Tests for the commit checks: the git hooks /kickoff copies into a project
# (templates/githooks), run through real commits, and the plugin scripts that
# keep them on and adapt them to Claude Code's hooks.
#   bash tests/hooks.sh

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

# A project set up by love: the hooks turned on and a gate that lists .py and
# .cs files as code and runs $CHECK (default true) as the quick check.
new_project() {
  new_repo
  cp -r "$githooks" "$repo/.githooks"
  chmod +x "$repo/.githooks/pre-commit" "$repo/.githooks/commit-msg"
  git -C "$repo" config core.hooksPath .githooks
  mkdir -p "$repo/scripts"
  cat >"$repo/scripts/gate.sh" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == --code ]]; then
  for f in $LOVE_CHANGED; do [[ "$f" == *.py || "$f" == *.cs ]] && echo "$f"; done
  exit 0
fi
bash -c "${CHECK:-true}"
EOF
  chmod +x "$repo/scripts/gate.sh"
  echo seed >"$repo/README.md"
  git -C "$repo" add -A
  git -C "$repo" commit -qm seed
}

commit() { # git commit arguments. Sets code, err.
  err="$(cd "$repo" && git commit "$@" 2>&1 >/dev/null)"
  code=$?
}

gate() { # quick-gate.sh arguments. Sets code, err.
  err="$(cd "$repo" && bash .githooks/lib/quick-gate.sh "$@" 2>&1)"
  code=$?
}

reset_gate() { rm -f "$repo/.git/love-gate-ok" "$repo/.git/love-gate-fail"; }

# pre-commit: quick gate

new_project
git -C "$repo" switch -qc feat/x
echo 'x = 1' >"$repo/app.py"
git -C "$repo" add app.py
CHECK=false commit -m x
check "a failed quick gate blocks the commit" "$([[ $code != 0 && "$err" == *"Quick gate failed"* ]]; echo $?)" "code=$code err=$err"

CHECK='echo "$LOVE_CHANGED" >'"$tmp/changed" commit -m x
check "the quick gate gets the changed files in LOVE_CHANGED and lets the commit through" "$([[ $code == 0 && "$(cat "$tmp/changed")" == "app.py" ]]; echo $?)" "code=$code changed=$(cat "$tmp/changed") err=$err"

echo 'y = 2' >"$repo/lib.py"
: >"$tmp/runs"
CHECK="echo run >>'$tmp/runs'" gate
CHECK="echo run >>'$tmp/runs'" gate
check "a passing state is not run again" "$([[ $code == 0 && $(wc -l <"$tmp/runs") == 1 ]]; echo $?)" "code=$code runs=$(wc -l <"$tmp/runs")"

reset_gate
CHECK=false gate
CHECK=false gate --repeat-ok
check "--repeat-ok lets the same failure through" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

echo 'y = 3' >"$repo/lib.py"
CHECK=false gate --repeat-ok
check "--repeat-ok still stops a new failure" "$([[ $code == 1 ]]; echo $?)" "code=$code"

new_repo
echo 'x = 1' >"$repo/app.py"
err="$(cd "$repo" && bash "$githooks/lib/quick-gate.sh" 2>&1)"
code=$?
check "without scripts/gate.sh the quick gate does nothing" "$([[ $code == 0 && -z "$err" ]]; echo $?)" "code=$code err=$err"

bytes() { head -c "$1" /dev/zero | tr '\0' x; }

new_project
mkdir -p "$repo/docs"
bytes 6001 >"$repo/AGENTS.md"
bytes 16000 >"$repo/docs/PROJECT.md"
bytes 90000 >"$repo/PROJECT.md"
gate
check "AGENTS.md over 6000 bytes fails, PROJECT.md at its limit and other files pass" "$([[ $code == 1 && "$err" == *"AGENTS.md has 6001 bytes"* && "$err" != *"PROJECT.md has"* ]]; echo $?)" "code=$code err=$err"

new_project
mkdir -p "$repo/docs/specs"
bytes 16001 >"$repo/docs/specs/big.md"
gate
check "a spec over 16000 bytes fails" "$([[ $code == 1 && "$err" == *"docs/specs/big.md has 16001 bytes, the limit is 16000"* ]]; echo $?)" "code=$code err=$err"

# pre-commit: spec shape

good_spec() {
  cat <<'EOF'
# Wishlist

Issue: #3
Branch: feat/wishlist

## Problem

Customers lose track of products.

## Done when

- [ ] A customer can save a product

## Out of scope

## Decisions

- Stored per customer

## Slices

### 1. Save one product

- [ ] done
- Verify: `pnpm test wishlist`

## Risks
EOF
}

new_project
mkdir -p "$repo/docs/specs"
good_spec >"$repo/docs/specs/wishlist.md"
git -C "$repo" add -A
commit -m "docs: spec wishlist"
check "a well-formed spec commits" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

good_spec | sed '/^- Verify/d; s/^Branch: .*/Branch: feat\/other/' >"$repo/docs/specs/wishlist.md"
git -C "$repo" add -A
commit -m "docs: break it"
check "a slice without Verify or a wrong Branch line blocks the commit" "$([[ $code != 0 && "$err" == *'has no "- Verify'* && "$err" == *"Branch: feat/wishlist"* ]]; echo $?)" "code=$code err=$err"

good_spec | sed '/^## Out of scope/d; /^## Risks/d' >"$repo/docs/specs/wishlist.md"
printf '### 2. List them\n\n- [ ] done\n- [x] done\n- Verify: `pnpm test list`\n' >>"$repo/docs/specs/wishlist.md"
git -C "$repo" add -A
commit -m "docs: break it"
check "a missing section and a slice with two boxes block the commit" "$([[ $code != 0 && "$err" == *'no "## Out of scope" section'* && "$err" == *'needs one "- [ ] done" line, it has 2'* ]]; echo $?)" "code=$code err=$err"

# pre-commit: formatting

new_project
git -C "$repo" switch -qc feat/x
printf 'x  =  1\n' >"$repo/app.py"
printf 'y  =  2\n' >"$repo/lib.py"
git -C "$repo" add app.py
squeeze='f="$1"; sed -i "s/  */ /g" "$f"'
LOVE_FORMAT="$squeeze" gate
check "the quick gate formats every changed file" "$([[ $code == 0 && "$(cat "$repo/app.py")" == "x = 1" && "$(cat "$repo/lib.py")" == "y = 2" ]]; echo $?)" "code=$code app=$(cat "$repo/app.py") lib=$(cat "$repo/lib.py")"
check "a fully staged file is staged again after formatting" "$([[ "$(git -C "$repo" show :app.py)" == "x = 1" ]]; echo $?)" "index=$(git -C "$repo" show :app.py)"
check "an unstaged file stays unstaged" "$(! git -C "$repo" ls-files --error-unmatch lib.py >/dev/null 2>&1; echo $?)" "lib.py was added"

reset_gate
printf 'z  =  1\n' >"$repo/new.py"
git -C "$repo" add new.py
printf 'z  =  1\nw  =  2\n' >"$repo/new.py"
LOVE_FORMAT="$squeeze" gate
check "a partly staged file keeps its staged version" "$([[ "$(git -C "$repo" show :new.py)" == "z  =  1" ]]; echo $?)" "index=$(git -C "$repo" show :new.py)"

reset_gate
LOVE_FORMAT='echo boom >&2; exit 1' gate
check "a formatter failure doesn't fail the gate" "$([[ $code == 0 && -z "$err" ]]; echo $?)" "code=$code err=$err"

# pre-commit: main guard

new_project
echo 'x = 1' >"$repo/app.py"
git -C "$repo" add app.py
commit -m x
check "code committed on main is blocked" "$([[ $code != 0 && "$err" == *"these files are code"*"app.py"* ]]; echo $?)" "code=$code err=$err"

git -C "$repo" reset -q
echo more >>"$repo/README.md"
git -C "$repo" add README.md
commit -m docs
check "docs committed on main pass" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

git -C "$repo" add app.py
git -C "$repo" -c core.hooksPath=/dev/null commit -qm sneak
echo 'x = 2' >"$repo/app.py"
commit -am x
check "git commit -a on main with modified code is blocked" "$([[ $code != 0 ]]; echo $?)" "code=$code err=$err"

git -C "$repo" switch -qc feat/x
commit -am x
check "code committed on a branch passes" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

git -C "$repo" switch -q main
git -C "$repo" merge -q --squash feat/x >/dev/null 2>&1
commit -m "feat: x"
check "finishing a squash merge on main passes" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

# pre-commit: secrets

bin="$tmp/bin"
mkdir -p "$bin"
printf '#!/usr/bin/env bash\necho "leak found"; exit 1\n' >"$bin/gitleaks"
chmod +x "$bin/gitleaks"

new_project
echo 'token = 1' >>"$repo/README.md"
git -C "$repo" add -A
PATH="$bin:$PATH" commit -m x
check "a secret blocks the commit and gitleaks' output is shown" "$([[ $code != 0 && "$err" == *"gitleaks found"*"leak found"* ]]; echo $?)" "code=$code err=$err"
rm "$bin/gitleaks"

# pre-commit: your own hooks run after love's

new_project
printf '#!/usr/bin/env bash\necho local ran >&2; exit 1\n' >"$repo/.githooks/pre-commit.local"
chmod +x "$repo/.githooks/pre-commit.local"
echo more >>"$repo/README.md"
commit -am x
check "pre-commit.local runs and can block" "$([[ $code != 0 && "$err" == *"local ran"* ]]; echo $?)" "code=$code err=$err"

# commit-msg: test guard

new_project
git -C "$repo" switch -qc feat/x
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
git -C "$repo" add -A
commit -m seed-tests
tests_file="$repo/tests/Shop.Tests/PriceTests.cs"
reset_repo() { git -C "$repo" reset -q --hard && git -C "$repo" clean -qfd; }

sed -i '/Price.Of(2)/d' "$tests_file"
git -C "$repo" add -A
commit -m "feat: x"
check "a removed assert blocks the commit" "$([[ $code != 0 && "$err" == *"PriceTests.cs: 1 line(s) removed or changed"* && "$err" == *"Test-change:"* ]]; echo $?)" "code=$code err=$err"

commit -m "feat: x" -m "Test-change: Of(2) is no longer supported, see the spec"
check "a Test-change line lets it through" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

reset_repo
git -C "$repo" reset -q --hard HEAD~1
sed -i '/Price.Of(2)/d' "$tests_file"
git -C "$repo" add -A
printf 'refactor: rename\n\nTest-change: renamed\n' >"$tmp/msg.txt"
commit -F "$tmp/msg.txt"
check "a Test-change line in a -F file lets it through" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

git -C "$repo" reset -q --hard HEAD~1
sed -i '/Price.Of(2)/d' "$tests_file"
git -C "$repo" add -A
commit -m "x" -m "Test-change: "
check "an empty Test-change line doesn't count" "$([[ $code != 0 ]]; echo $?)" "code=$code"

reset_repo
sed -i 's/^}$/    [Fact]\n    public void Keeps_zero() => Assert.Equal(0, Price.Of(0));\n}/' "$tests_file"
printf 'public static class Tax { public static int Of(int x) => x; }\n' >"$repo/src/Shop/Tax.cs"
git -C "$repo" add -A
commit -m "feat: b"
check "new tests in an existing file pass" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

for marker in '[Fact(Skip = "flaky")]' '[Theory(Explicit = true)]' 'Assert.Skip("later");' 'new TheoryDataRow<int>(1).WithSkip("later");'; do
  reset_repo
  printf 'public sealed class NewTests\n{\n    %s\n    public void A() { }\n}\n' "$marker" >"$repo/tests/Shop.Tests/NewTests.cs"
  git -C "$repo" add -A
  commit -m x
  check "$marker blocks the commit" "$([[ $code != 0 && "$err" == *"NewTests.cs: skip added"* ]]; echo $?)" "code=$code err=$err"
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
commit -m x
check "conditional skips and LINQ Skip pass" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

reset_repo
git -C "$repo" rm -q tests/Shop.Tests/OldTests.cs
commit -m x
check "a deleted test file blocks the commit" "$([[ $code != 0 && "$err" == *"OldTests.cs: deleted"* ]]; echo $?)" "code=$code err=$err"

reset_repo
printf 'public static class Price { public static int Of(int x) => x + 0; }\n' >"$repo/src/Shop/Price.cs"
git -C "$repo" add -A
commit -m x
check "code changes alone pass" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

reset_repo
sed -i 's/^        Assert.Equal(1/\tAssert.Equal(1/' "$tests_file"
git -C "$repo" add -A
commit -m x
check "whitespace changes in a test pass" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

reset_repo
sed -i 's/Assert.Equal(2, Price.Of(2))/Assert.Equal(3, Price.Of(2))/' "$tests_file"
commit -am x
check "git commit -a sees an unstaged expected value change" "$([[ $code != 0 ]]; echo $?)" "code=$code err=$err"

commit -m x --allow-empty
check "without -a only staged changes count" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

commit -am "change" -m "Test-change: x"
echo '// note' >>"$repo/src/Shop/Price.cs"
git -C "$repo" add -A
commit --amend --no-edit
check "amending a commit that has a Test-change line passes" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

git -C "$repo" switch -qc feat/y
sed -i '/Price.Of(1)/d' "$tests_file"
commit -am "y" -m "Test-change: y"
git -C "$repo" switch -q feat/x
err="$(git -C "$repo" merge -q --no-ff -m "Merge feat/y" feat/y 2>&1)"
code=$?
check "merging a branch whose test changes were already accepted passes" "$([[ $code == 0 ]]; echo $?)" "code=$code err=$err"

# commit-check.sh

cc() { # command. Sets code, out.
  out="$(bash "$scripts/commit-check.sh" "$repo" "$1")"
  code=$?
}

new_project
for cmd in 'git commit --no-verify -m x' 'git commit -nm x' 'git add -A && git commit -an -m x' 'git merge --no-verify feat/x'; do
  cc "$cmd"
  check "refuses: $cmd" "$([[ $code == 1 && "$out" == *"--no-verify"* ]]; echo $?)" "code=$code out=$out"
done
for cmd in 'git -c core.hooksPath=/dev/null commit -m x' 'git config core.hooksPath .husky' 'git config --unset core.hooksPath' 'git config core.hookspath ""'; do
  cc "$cmd"
  check "refuses: $cmd" "$([[ $code == 1 && "$out" == *"core.hooksPath"* ]]; echo $?)" "code=$code out=$out"
done
for cmd in 'git config core.hooksPath .githooks' 'git commit -m "feat: x"' 'git status' 'git commit -m "fix: none"'; do
  cc "$cmd"
  check "allows: $cmd" "$([[ $code == 0 ]]; echo $?)" "code=$code out=$out"
done

git -C "$repo" config --unset core.hooksPath
cc 'git commit -m x'
check "a commit with the hooks off is refused with the command that turns them on" "$([[ $code == 1 && "$out" == *"git config core.hooksPath .githooks"* ]]; echo $?)" "code=$code out=$out"

git -C "$repo" config core.hooksPath .githooks
chmod -x "$repo/.githooks/commit-msg"
cc 'git commit -m x'
check "a hook that isn't executable is refused" "$([[ $code == 1 && "$out" == *"chmod +x .githooks/commit-msg"* ]]; echo $?)" "code=$code out=$out"

new_repo
mkdir -p "$repo/scripts" "$repo/.claude"
touch "$repo/AGENTS.md" "$repo/scripts/gate.sh"
echo '{"env": {"LOVE_GATE": "scripts/gate.sh"}}' >"$repo/.claude/settings.json"
cc 'git commit -m x'
check "a project set up by an older love is sent to /kickoff" "$([[ $code == 1 && "$out" == *"/kickoff"* ]]; echo $?)" "code=$code out=$out"

new_repo
cc 'git commit -m x'
check "a repository without love is left alone" "$([[ $code == 0 ]]; echo $?)" "code=$code out=$out"

# merge-check.sh

fake_gh() { # exit code, output
  printf '#!/usr/bin/env bash\necho "$*" >"%s/gh-args"\necho "%s"\nexit %s\n' "$tmp" "$2" "$1" >"$bin/gh"
  chmod +x "$bin/gh"
}
mc() { out="$(PATH="$bin:$PATH" bash "$scripts/merge-check.sh" "$repo" "$1")"; code=$?; }

fake_gh 0 "all checks passed"
mc 'gh pr merge 12 --squash --delete-branch'
check "a merge with every check green passes" "$([[ $code == 0 && "$(cat "$tmp/gh-args")" == "pr checks 12" ]]; echo $?)" "code=$code args=$(cat "$tmp/gh-args")"

fake_gh 8 "build pending"
mc 'gh pr merge --squash'
check "a merge with a running check is refused" "$([[ $code == 1 && "$out" == *"still running"* && "$(cat "$tmp/gh-args")" == "pr checks" ]]; echo $?)" "code=$code out=$out"

fake_gh 1 "build fail"
mc 'gh pr merge 12 --squash'
check "a merge with a failing check is refused" "$([[ $code == 1 && "$out" == *"failed"* ]]; echo $?)" "code=$code out=$out"

fake_gh 1 "no checks reported on the 'x' branch"
mc 'gh pr merge 12'
check "a repository with no checks can merge" "$([[ $code == 0 ]]; echo $?)" "code=$code out=$out"

fake_gh 1 "build fail"
mc 'gh pr view 12'
check "other gh commands are not checked" "$([[ $code == 0 ]]; echo $?)" "code=$code out=$out"
rm "$bin/gh"

# Claude Code adapters

payload() { # event, last message, stop_hook_active, command
  jq -cn --arg e "$1" --arg cwd "$repo" --arg m "${2:-Finished.}" --argjson s "${3:-false}" \
    --arg c "${4:-git commit -m x}" \
    '{hook_event_name: $e, cwd: $cwd, last_assistant_message: $m, stop_hook_active: $s, tool_input: {command: $c}}'
}
adapter() { # script, stdin. Sets code, out, err.
  out="$(printf '%s' "$2" | bash "$scripts/$1" 2>"$tmp/err")"
  code=$?
  err="$(<"$tmp/err")"
}

new_project
adapter pre-bash.sh "$(payload PreToolUse Finished. false 'git commit --no-verify -m x')"
check "pre-bash.sh refuses with exit 2 and the reason on stderr" "$([[ $code == 2 && "$err" == *"--no-verify"* ]]; echo $?)" "code=$code err=$err"

adapter pre-bash.sh "$(payload PreToolUse Finished. false 'ls')"
check "pre-bash.sh lets other commands through" "$([[ $code == 0 && -z "$err" ]]; echo $?)" "code=$code err=$err"

git -C "$repo" switch -qc feat/x
echo 'x = 1' >"$repo/app.py"
CHECK=false adapter stop-gate.sh "$(payload Stop)"
check "stop-gate.sh sends a failed gate back as additionalContext" "$([[ $code == 0 && "$out" == *additionalContext*"Quick gate failed"* ]]; echo $?)" "code=$code out=$out"

CHECK=false adapter stop-gate.sh "$(payload Stop Finished. true)"
check "the same failure after a block lets the turn end" "$([[ $code == 0 && -z "$out" ]]; echo $?)" "code=$code out=$out"

reset_gate
CHECK=false adapter stop-gate.sh "$(payload Stop 'Which one do you want?')"
check "a turn ending in a question is not gated" "$([[ $code == 0 && -z "$out" ]]; echo $?)" "code=$code out=$out"

new_repo
echo 'x = 1' >"$repo/app.py"
adapter stop-gate.sh "$(payload Stop)"
check "stop-gate.sh does nothing without .githooks" "$([[ $code == 0 && -z "$out" ]]; echo $?)" "code=$code out=$out"

# format.sh

new_repo
echo 'x = 1' >"$repo/app.py"
file_payload="$(jq -cn --arg p "$repo/app.py" '{tool_input: {file_path: $p}}')"

rm -f "$tmp/formatted"
MARK="$tmp/formatted" LOVE_FORMAT='touch "$MARK"; true' adapter format.sh "$file_payload"
check "format runs on the edited file" "$([[ $code == 0 && -f "$tmp/formatted" ]]; echo $?)" "code=$code err=$err"

LOVE_FORMAT='echo boom >&2; exit 1' adapter format.sh "$file_payload"
check "a formatter failure stays silent" "$([[ $code == 0 && -z "$err" ]]; echo $?)" "code=$code err=$err"

echo
if ((failures == 0)); then echo "all passed"; else
  echo "$failures failed"
  exit 1
fi
