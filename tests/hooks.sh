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
if [[ $code != 0 && "$err" == *"Quick gate failed"* ]]; then pass "a failed quick gate blocks the commit"; else fail "a failed quick gate blocks the commit" "code=$code err=$err"; fi

CHECK='echo "$LOVE_CHANGED" >'"$tmp/changed" commit -m x
if [[ $code == 0 && "$(cat "$tmp/changed")" == "app.py" ]]; then pass "the quick gate gets the changed files in LOVE_CHANGED and lets the commit through"; else fail "the quick gate gets the changed files in LOVE_CHANGED and lets the commit through" "code=$code changed=$(cat "$tmp/changed") err=$err"; fi

echo 'y = 2' >"$repo/lib.py"
: >"$tmp/runs"
CHECK="echo run >>'$tmp/runs'" gate
CHECK="echo run >>'$tmp/runs'" gate
if [[ $code == 0 && $(wc -l <"$tmp/runs") == 1 ]]; then pass "a passing state is not run again"; else fail "a passing state is not run again" "code=$code runs=$(wc -l <"$tmp/runs")"; fi

reset_gate
CHECK=false gate
CHECK=false gate --repeat-ok
if [[ $code == 0 ]]; then pass "--repeat-ok lets the same failure through"; else fail "--repeat-ok lets the same failure through" "code=$code err=$err"; fi

echo 'y = 3' >"$repo/lib.py"
CHECK=false gate --repeat-ok
if [[ $code == 1 ]]; then pass "--repeat-ok still stops a new failure"; else fail "--repeat-ok still stops a new failure" "code=$code"; fi

new_repo
echo 'x = 1' >"$repo/app.py"
err="$(cd "$repo" && bash "$githooks/lib/quick-gate.sh" 2>&1)"
code=$?
if [[ $code == 0 && -z "$err" ]]; then pass "without scripts/gate.sh the quick gate does nothing"; else fail "without scripts/gate.sh the quick gate does nothing" "code=$code err=$err"; fi

bytes() { head -c "$1" /dev/zero | tr '\0' x; }

new_project
mkdir -p "$repo/docs"
bytes 6001 >"$repo/AGENTS.md"
bytes 16000 >"$repo/docs/PROJECT.md"
bytes 90000 >"$repo/PROJECT.md"
gate
if [[ $code == 1 && "$err" == *"AGENTS.md has 6001 bytes"* && "$err" != *"PROJECT.md has"* ]]; then pass "AGENTS.md over 6000 bytes fails, PROJECT.md at its limit and other files pass"; else fail "AGENTS.md over 6000 bytes fails, PROJECT.md at its limit and other files pass" "code=$code err=$err"; fi

new_project
mkdir -p "$repo/docs/specs"
bytes 16001 >"$repo/docs/specs/big.md"
gate
if [[ $code == 1 && "$err" == *"docs/specs/big.md has 16001 bytes, the limit is 16000"* ]]; then pass "a spec over 16000 bytes fails"; else fail "a spec over 16000 bytes fails" "code=$code err=$err"; fi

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
if [[ $code == 0 ]]; then pass "a well-formed spec commits"; else fail "a well-formed spec commits" "code=$code err=$err"; fi

good_spec | sed '/^- Verify/d; s/^Branch: .*/Branch: feat\/other/' >"$repo/docs/specs/wishlist.md"
git -C "$repo" add -A
commit -m "docs: break it"
if [[ $code != 0 && "$err" == *'has no "- Verify'* && "$err" == *"Branch: feat/wishlist"* ]]; then pass "a slice without Verify or a wrong Branch line blocks the commit"; else fail "a slice without Verify or a wrong Branch line blocks the commit" "code=$code err=$err"; fi

good_spec | sed '/^## Out of scope/d; /^## Risks/d' >"$repo/docs/specs/wishlist.md"
printf '### 2. List them\n\n- [ ] done\n- [x] done\n- Verify: `pnpm test list`\n' >>"$repo/docs/specs/wishlist.md"
git -C "$repo" add -A
commit -m "docs: break it"
if [[ $code != 0 && "$err" == *'no "## Out of scope" section'* && "$err" == *'needs one "- [ ] done" line, it has 2'* ]]; then pass "a missing section and a slice with two boxes block the commit"; else fail "a missing section and a slice with two boxes block the commit" "code=$code err=$err"; fi

git -C "$repo" commit -qm wip --no-verify
git -C "$repo" switch -qc feat/wishlist
good_spec >"$repo/docs/specs/wishlist.md"
git -C "$repo" add -A && git -C "$repo" commit -qm "docs: spec wishlist"
git -C "$repo" switch -qc feat/bare main
mkdir -p "$repo/docs/specs"
printf '# Bare\n\nBranch: feat/bare\n' >"$repo/docs/specs/bare.md"
git -C "$repo" add -A && git -C "$repo" -c core.hooksPath=/dev/null commit -qm "docs: spec bare"
git -C "$repo" switch -q main
err="$(cd "$repo" && bash .githooks/lib/spec-lint.sh --branches 2>&1)"
code=$?
if [[ $code == 1 && "$err" == *'feat/bare:docs/specs/bare.md: no "## Problem" section'* && "$err" != *wishlist* ]]; then pass "--branches checks the spec on each feat/ branch"; else fail "--branches checks the spec on each feat/ branch" "code=$code err=$err"; fi

# pre-commit: formatting

new_project
git -C "$repo" switch -qc feat/x
printf 'x  =  1\n' >"$repo/app.py"
printf 'y  =  2\n' >"$repo/lib.py"
git -C "$repo" add app.py
squeeze='f="$1"; sed -i "s/  */ /g" "$f"'
LOVE_FORMAT="$squeeze" gate
if [[ $code == 0 && "$(cat "$repo/app.py")" == "x = 1" && "$(cat "$repo/lib.py")" == "y = 2" ]]; then pass "the quick gate formats every changed file"; else fail "the quick gate formats every changed file" "code=$code app=$(cat "$repo/app.py") lib=$(cat "$repo/lib.py")"; fi
if [[ "$(git -C "$repo" show :app.py)" == "x = 1" ]]; then pass "a fully staged file is staged again after formatting"; else fail "a fully staged file is staged again after formatting" "index=$(git -C "$repo" show :app.py)"; fi
if ! git -C "$repo" ls-files --error-unmatch lib.py >/dev/null 2>&1; then pass "an unstaged file stays unstaged"; else fail "an unstaged file stays unstaged" "lib.py was added"; fi

reset_gate
printf 'z  =  1\n' >"$repo/new.py"
git -C "$repo" add new.py
printf 'z  =  1\nw  =  2\n' >"$repo/new.py"
LOVE_FORMAT="$squeeze" gate
if [[ "$(git -C "$repo" show :new.py)" == "z  =  1" ]]; then pass "a partly staged file keeps its staged version"; else fail "a partly staged file keeps its staged version" "index=$(git -C "$repo" show :new.py)"; fi

reset_gate
LOVE_FORMAT='echo boom >&2; exit 1' gate
if [[ $code == 0 && -z "$err" ]]; then pass "a formatter failure doesn't fail the gate"; else fail "a formatter failure doesn't fail the gate" "code=$code err=$err"; fi

# pre-commit: main guard

new_project
echo 'x = 1' >"$repo/app.py"
git -C "$repo" add app.py
commit -m x
if [[ $code != 0 && "$err" == *"these files are code"*"app.py"* ]]; then pass "code committed on main is blocked"; else fail "code committed on main is blocked" "code=$code err=$err"; fi

git -C "$repo" reset -q
echo more >>"$repo/README.md"
git -C "$repo" add README.md
commit -m docs
if [[ $code == 0 ]]; then pass "docs committed on main pass"; else fail "docs committed on main pass" "code=$code err=$err"; fi

git -C "$repo" add app.py
git -C "$repo" -c core.hooksPath=/dev/null commit -qm sneak
echo 'x = 2' >"$repo/app.py"
commit -am x
if [[ $code != 0 ]]; then pass "git commit -a on main with modified code is blocked"; else fail "git commit -a on main with modified code is blocked" "code=$code err=$err"; fi

git -C "$repo" switch -qc feat/x
commit -am x
if [[ $code == 0 ]]; then pass "code committed on a branch passes"; else fail "code committed on a branch passes" "code=$code err=$err"; fi

git -C "$repo" switch -q main
git -C "$repo" merge -q --squash feat/x >/dev/null 2>&1
commit -m "feat: x"
if [[ $code == 0 ]]; then pass "finishing a squash merge on main passes"; else fail "finishing a squash merge on main passes" "code=$code err=$err"; fi

# pre-commit: secrets

bin="$tmp/bin"
mkdir -p "$bin"
printf '#!/usr/bin/env bash\necho "leak found"; exit 1\n' >"$bin/gitleaks"
chmod +x "$bin/gitleaks"

new_project
echo 'token = 1' >>"$repo/README.md"
git -C "$repo" add -A
PATH="$bin:$PATH" commit -m x
if [[ $code != 0 && "$err" == *"gitleaks found"*"leak found"* ]]; then pass "a secret blocks the commit and gitleaks' output is shown"; else fail "a secret blocks the commit and gitleaks' output is shown" "code=$code err=$err"; fi
rm "$bin/gitleaks"

# pre-commit: your own hooks run after love's

new_project
printf '#!/usr/bin/env bash\necho local ran >&2; exit 1\n' >"$repo/.githooks/pre-commit.local"
chmod +x "$repo/.githooks/pre-commit.local"
echo more >>"$repo/README.md"
commit -am x
if [[ $code != 0 && "$err" == *"local ran"* ]]; then pass "pre-commit.local runs and can block"; else fail "pre-commit.local runs and can block" "code=$code err=$err"; fi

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
if [[ $code != 0 && "$err" == *"PriceTests.cs: 1 line(s) removed or changed"* && "$err" == *"Test-change:"* ]]; then pass "a removed assert blocks the commit"; else fail "a removed assert blocks the commit" "code=$code err=$err"; fi

commit -m "feat: x" -m "Test-change: Of(2) is no longer supported, see the spec"
if [[ $code == 0 ]]; then pass "a Test-change line lets it through"; else fail "a Test-change line lets it through" "code=$code err=$err"; fi

reset_repo
git -C "$repo" reset -q --hard HEAD~1
sed -i '/Price.Of(2)/d' "$tests_file"
git -C "$repo" add -A
printf 'refactor: rename\n\nTest-change: renamed\n' >"$tmp/msg.txt"
commit -F "$tmp/msg.txt"
if [[ $code == 0 ]]; then pass "a Test-change line in a -F file lets it through"; else fail "a Test-change line in a -F file lets it through" "code=$code err=$err"; fi

git -C "$repo" reset -q --hard HEAD~1
sed -i '/Price.Of(2)/d' "$tests_file"
git -C "$repo" add -A
commit -m "x" -m "Test-change: "
if [[ $code != 0 ]]; then pass "an empty Test-change line doesn't count"; else fail "an empty Test-change line doesn't count" "code=$code"; fi

reset_repo
sed -i 's/^}$/    [Fact]\n    public void Keeps_zero() => Assert.Equal(0, Price.Of(0));\n}/' "$tests_file"
printf 'public static class Tax { public static int Of(int x) => x; }\n' >"$repo/src/Shop/Tax.cs"
git -C "$repo" add -A
commit -m "feat: b"
if [[ $code == 0 ]]; then pass "new tests in an existing file pass"; else fail "new tests in an existing file pass" "code=$code err=$err"; fi

for marker in '[Fact(Skip = "flaky")]' '[Theory(Explicit = true)]' 'Assert.Skip("later");' 'new TheoryDataRow<int>(1).WithSkip("later");'; do
  reset_repo
  printf 'public sealed class NewTests\n{\n    %s\n    public void A() { }\n}\n' "$marker" >"$repo/tests/Shop.Tests/NewTests.cs"
  git -C "$repo" add -A
  commit -m x
  if [[ $code != 0 && "$err" == *"NewTests.cs: skip added"* ]]; then pass "$marker blocks the commit"; else fail "$marker blocks the commit" "code=$code err=$err"; fi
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
if [[ $code == 0 ]]; then pass "conditional skips and LINQ Skip pass"; else fail "conditional skips and LINQ Skip pass" "code=$code err=$err"; fi

reset_repo
git -C "$repo" rm -q tests/Shop.Tests/OldTests.cs
commit -m x
if [[ $code != 0 && "$err" == *"OldTests.cs: deleted"* ]]; then pass "a deleted test file blocks the commit"; else fail "a deleted test file blocks the commit" "code=$code err=$err"; fi

reset_repo
printf 'public static class Price { public static int Of(int x) => x + 0; }\n' >"$repo/src/Shop/Price.cs"
git -C "$repo" add -A
commit -m x
if [[ $code == 0 ]]; then pass "code changes alone pass"; else fail "code changes alone pass" "code=$code err=$err"; fi

reset_repo
sed -i 's/^        Assert.Equal(1/\tAssert.Equal(1/' "$tests_file"
git -C "$repo" add -A
commit -m x
if [[ $code == 0 ]]; then pass "whitespace changes in a test pass"; else fail "whitespace changes in a test pass" "code=$code err=$err"; fi

reset_repo
sed -i 's/Assert.Equal(2, Price.Of(2))/Assert.Equal(3, Price.Of(2))/' "$tests_file"
commit -am x
if [[ $code != 0 ]]; then pass "git commit -a sees an unstaged expected value change"; else fail "git commit -a sees an unstaged expected value change" "code=$code err=$err"; fi

commit -m x --allow-empty
if [[ $code == 0 ]]; then pass "without -a only staged changes count"; else fail "without -a only staged changes count" "code=$code err=$err"; fi

commit -am "change" -m "Test-change: x"
echo '// note' >>"$repo/src/Shop/Price.cs"
git -C "$repo" add -A
commit --amend --no-edit
if [[ $code == 0 ]]; then pass "amending a commit that has a Test-change line passes"; else fail "amending a commit that has a Test-change line passes" "code=$code err=$err"; fi

git -C "$repo" switch -qc feat/y
sed -i '/Price.Of(1)/d' "$tests_file"
commit -am "y" -m "Test-change: y"
git -C "$repo" switch -q feat/x
err="$(git -C "$repo" merge -q --no-ff -m "Merge feat/y" feat/y 2>&1)"
code=$?
if [[ $code == 0 ]]; then pass "merging a branch whose test changes were already accepted passes"; else fail "merging a branch whose test changes were already accepted passes" "code=$code err=$err"; fi

# commit-check.sh

cc() { # command. Sets code, out.
  out="$(bash "$scripts/commit-check.sh" "$repo" "$1")"
  code=$?
}

new_project
for cmd in 'git commit --no-verify -m x' 'git commit -nm x' 'git add -A && git commit -an -m x' 'git merge --no-verify feat/x'; do
  cc "$cmd"
  if [[ $code == 1 && "$out" == *"--no-verify"* ]]; then pass "refuses: $cmd"; else fail "refuses: $cmd" "code=$code out=$out"; fi
done
for cmd in 'git -c core.hooksPath=/dev/null commit -m x' 'git config core.hooksPath .husky' 'git config --unset core.hooksPath' 'git config core.hookspath ""'; do
  cc "$cmd"
  if [[ $code == 1 && "$out" == *"core.hooksPath"* ]]; then pass "refuses: $cmd"; else fail "refuses: $cmd" "code=$code out=$out"; fi
done
for cmd in 'git config core.hooksPath .githooks' 'git commit -m "feat: x"' 'git status' 'git commit -m "fix: none"'; do
  cc "$cmd"
  if [[ $code == 0 ]]; then pass "allows: $cmd"; else fail "allows: $cmd" "code=$code out=$out"; fi
done

git -C "$repo" config --unset core.hooksPath
cc 'git commit -m x'
if [[ $code == 1 && "$out" == *"git config core.hooksPath .githooks"* ]]; then pass "a commit with the hooks off is refused with the command that turns them on"; else fail "a commit with the hooks off is refused with the command that turns them on" "code=$code out=$out"; fi

git -C "$repo" config core.hooksPath .githooks
chmod -x "$repo/.githooks/commit-msg"
cc 'git commit -m x'
if [[ $code == 1 && "$out" == *"chmod +x .githooks/commit-msg"* ]]; then pass "a hook that isn't executable is refused"; else fail "a hook that isn't executable is refused" "code=$code out=$out"; fi

new_project
git -C "$repo" switch -qc feat/old HEAD~0
git -C "$repo" -c core.hooksPath=/dev/null rm -rq .githooks
git -C "$repo" -c core.hooksPath=/dev/null commit -qm "an old branch"
cc 'git commit -m x'
if [[ $code == 1 && "$out" == *"git merge main"* ]]; then pass "a branch from before the hooks is told to merge main"; else fail "a branch from before the hooks is told to merge main" "code=$code out=$out"; fi
cc 'git merge main'
if [[ $code == 0 ]]; then pass "the merge that brings the hooks is let through"; else fail "the merge that brings the hooks is let through" "code=$code out=$out"; fi

new_repo
mkdir -p "$repo/scripts" "$repo/.claude"
touch "$repo/AGENTS.md" "$repo/scripts/gate.sh"
echo '{"env": {"LOVE_GATE": "scripts/gate.sh"}}' >"$repo/.claude/settings.json"
cc 'git commit -m x'
if [[ $code == 1 && "$out" == *"/kickoff"* ]]; then pass "a project set up by an older love is sent to /kickoff"; else fail "a project set up by an older love is sent to /kickoff" "code=$code out=$out"; fi

new_repo
cc 'git commit -m x'
if [[ $code == 0 ]]; then pass "a repository without love is left alone"; else fail "a repository without love is left alone" "code=$code out=$out"; fi

# merge-check.sh

fake_gh() { # exit code, output
  printf '#!/usr/bin/env bash\necho "$*" >"%s/gh-args"\npwd >"%s/gh-pwd"\necho "%s"\nexit %s\n' "$tmp" "$tmp" "$2" "$1" >"$bin/gh"
  chmod +x "$bin/gh"
}
mc() { out="$(PATH="$bin:$PATH" bash "$scripts/merge-check.sh" "$repo" "$1")"; code=$?; }

fake_gh 0 "all checks passed"
mc 'gh pr merge 12 --squash --delete-branch'
if [[ $code == 0 && "$(cat "$tmp/gh-args")" == "pr checks 12" ]]; then pass "a merge with every check green passes"; else fail "a merge with every check green passes" "code=$code args=$(cat "$tmp/gh-args")"; fi

fake_gh 8 "build pending"
mc 'gh pr merge --squash'
if [[ $code == 1 && "$out" == *"still running"* && "$(cat "$tmp/gh-args")" == "pr checks" ]]; then pass "a merge with a running check is refused"; else fail "a merge with a running check is refused" "code=$code out=$out"; fi

fake_gh 1 "build fail"
mc 'gh pr merge 12 --squash'
if [[ $code == 1 && "$out" == *"failed"* ]]; then pass "a merge with a failing check is refused"; else fail "a merge with a failing check is refused" "code=$code out=$out"; fi

fake_gh 1 "no checks reported on the 'x' branch"
mc 'gh pr merge 12'
if [[ $code == 0 ]]; then pass "a repository with no checks can merge"; else fail "a repository with no checks can merge" "code=$code out=$out"; fi

fake_gh 0 "all checks passed"
mc 'gh pr merge 14 -R thdtr/love --squash'
if [[ "$(cat "$tmp/gh-args")" == "pr checks 14 -R thdtr/love" ]]; then pass "-R names the repository the checks are read from"; else fail "-R names the repository the checks are read from" "args=$(cat "$tmp/gh-args")"; fi

mc 'gh pr merge --repo=thdtr/love --squash 14'
if [[ "$(cat "$tmp/gh-args")" == "pr checks 14 -R thdtr/love" ]]; then pass "--repo= works too, in any order"; else fail "--repo= works too, in any order" "args=$(cat "$tmp/gh-args")"; fi

mc 'gh pr merge https://github.com/thdtr/love/pull/14 --squash'
if [[ "$(cat "$tmp/gh-args")" == "pr checks https://github.com/thdtr/love/pull/14" ]]; then pass "a PR URL is passed on as is"; else fail "a PR URL is passed on as is" "args=$(cat "$tmp/gh-args")"; fi

other="$tmp/other repo"
mkdir -p "$other"
mc "cd '$other' && gh  pr  merge 14 --squash"
if [[ "$(cat "$tmp/gh-pwd")" == "$other" && "$(cat "$tmp/gh-args")" == "pr checks 14" ]]; then pass "a cd before the merge moves where the checks are read"; else fail "a cd before the merge moves where the checks are read" "pwd=$(cat "$tmp/gh-pwd") args=$(cat "$tmp/gh-args")"; fi

mkdir -p "$repo/sub"
mc "cd sub; gh pr merge 3"
if [[ "$(cat "$tmp/gh-pwd")" == "$repo/sub" ]]; then pass "a relative cd is resolved from the cwd"; else fail "a relative cd is resolved from the cwd" "pwd=$(cat "$tmp/gh-pwd")"; fi

mkdir -p "$tmp/home/proj"
out="$(HOME="$tmp/home" PATH="$bin:$PATH" bash "$scripts/merge-check.sh" "$repo" "cd ~/proj && gh pr merge 3")"
if [[ "$(cat "$tmp/gh-pwd")" == "$tmp/home/proj" ]]; then pass "a cd to ~/ is resolved from HOME"; else fail "a cd to ~/ is resolved from HOME" "pwd=$(cat "$tmp/gh-pwd")"; fi

fake_gh 1 "build fail"
mc "cd '$other' && gh pr merge 14"
if [[ $code == 1 ]]; then pass "a failing check in the other repository is refused"; else fail "a failing check in the other repository is refused" "code=$code out=$out"; fi

fake_gh 1 "GraphQL: Could not resolve to a PullRequest with the number of 14. (repository.pullRequest)"
mc 'gh pr merge 14'
if [[ $code == 1 && "$out" == *"Name its repository with -R"* && "$out" != *"checks failed"* ]]; then pass "a PR gh can't find here is refused with how to name its repository"; else fail "a PR gh can't find here is refused with how to name its repository" "code=$code out=$out"; fi

mc 'gh pr view 12'
if [[ $code == 0 ]]; then pass "other gh commands are not checked"; else fail "other gh commands are not checked" "code=$code out=$out"; fi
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
if [[ $code == 2 && "$err" == *"--no-verify"* ]]; then pass "pre-bash.sh refuses with exit 2 and the reason on stderr"; else fail "pre-bash.sh refuses with exit 2 and the reason on stderr" "code=$code err=$err"; fi

adapter pre-bash.sh "$(payload PreToolUse Finished. false 'ls')"
if [[ $code == 0 && -z "$err" ]]; then pass "pre-bash.sh lets other commands through"; else fail "pre-bash.sh lets other commands through" "code=$code err=$err"; fi

git -C "$repo" switch -qc feat/x
echo 'x = 1' >"$repo/app.py"
CHECK=false adapter stop-gate.sh "$(payload Stop)"
if [[ $code == 0 && "$out" == *additionalContext*"Quick gate failed"* ]]; then pass "stop-gate.sh sends a failed gate back as additionalContext"; else fail "stop-gate.sh sends a failed gate back as additionalContext" "code=$code out=$out"; fi

CHECK=false adapter stop-gate.sh "$(payload Stop Finished. true)"
if [[ $code == 0 && -z "$out" ]]; then pass "the same failure after a block lets the turn end"; else fail "the same failure after a block lets the turn end" "code=$code out=$out"; fi

reset_gate
CHECK=false adapter stop-gate.sh "$(payload Stop 'Which one do you want?')"
if [[ $code == 0 && -z "$out" ]]; then pass "a turn ending in a question is not gated"; else fail "a turn ending in a question is not gated" "code=$code out=$out"; fi

new_repo
echo 'x = 1' >"$repo/app.py"
adapter stop-gate.sh "$(payload Stop)"
if [[ $code == 0 && -z "$out" ]]; then pass "stop-gate.sh does nothing without .githooks"; else fail "stop-gate.sh does nothing without .githooks" "code=$code out=$out"; fi

# format.sh

new_repo
echo 'x = 1' >"$repo/app.py"
file_payload="$(jq -cn --arg p "$repo/app.py" '{tool_input: {file_path: $p}}')"

rm -f "$tmp/formatted"
MARK="$tmp/formatted" LOVE_FORMAT='touch "$MARK"; true' adapter format.sh "$file_payload"
if [[ $code == 0 && -f "$tmp/formatted" ]]; then pass "format runs on the edited file"; else fail "format runs on the edited file" "code=$code err=$err"; fi

LOVE_FORMAT='echo boom >&2; exit 1' adapter format.sh "$file_payload"
if [[ $code == 0 && -z "$err" ]]; then pass "a formatter failure stays silent"; else fail "a formatter failure stays silent" "code=$code err=$err"; fi

echo
if ((failures == 0)); then echo "all passed"; else
  echo "$failures failed"
  exit 1
fi
