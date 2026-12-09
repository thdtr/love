#!/usr/bin/env bash
# merge-check.sh <cwd> <shell command>
# Shared by love (Claude Code) and love-antigravity: keep both copies the same.
# Refuses `gh pr merge` while any check is pending or failing, in the
# repository the command names (-R, --repo, a PR URL or a `cd` before it).
# A repository with no checks at all is let through. Prints the reason and exits 1 to refuse.

set -uo pipefail

cwd="${1:-.}"
cmd="${2:-}"

merge_re='(^|[;&|(][[:space:]]*|[[:space:]])gh[[:space:]]+pr[[:space:]]+merge([[:space:]]|$)'
[[ "$cmd" =~ $merge_re ]] || exit 0
command -v gh >/dev/null 2>&1 || exit 0

# Split the command at the merge: what comes before may `cd` into the
# repository, what comes after names the PR and maybe its repository.
[[ "$cmd" =~ ^(.*)gh[[:space:]]+pr[[:space:]]+merge(.*)$ ]] || exit 0
before="${BASH_REMATCH[1]}"
after="${BASH_REMATCH[2]}"

dir="$cwd"
target="$(grep -oE "(^|[;&|(])[[:space:]]*cd[[:space:]]+('[^']*'|\"[^\"]*\"|[^;&|[:space:]]+)" <<<"$before" | tail -n 1 | sed -E 's/^[;&|(]?[[:space:]]*cd[[:space:]]+//')"
if [[ -n "$target" ]]; then
  target="${target//[\"\']/}"
  # A leading ~ arrives as text, since the command never reached a shell.
  [[ "${target:0:1}" == \~ && ( ${#target} == 1 || "${target:1:1}" == / ) ]] && target="$HOME${target:1}"
  [[ "$target" == /* ]] || target="$cwd/$target"
  dir="$target"
fi
cd "$dir" 2>/dev/null || cd "$cwd" 2>/dev/null || exit 0

# The PR is a number or URL. Without one, gh uses the current branch.
# -R/--repo names the repository, otherwise gh uses the one in the folder.
pr=""
repo=""
read -ra words <<<"$after"
for ((i = 0; i < ${#words[@]}; i++)); do
  w="${words[i]}"
  [[ "$w" =~ ^[\;\&\|] ]] && break
  case "$w" in
    -R | --repo) repo="${words[i + 1]:-}"; i=$((i + 1)) ;;
    --repo=*) repo="${w#--repo=}" ;;
    -R?*) repo="${w#-R}" ;;
    *) [[ -z "$pr" && ( "$w" =~ ^#?[0-9]+$ || "$w" =~ ^https:// ) ]] && pr="${w#\#}" ;;
  esac
done
repo="${repo//[\"\']/}"

args=(pr checks)
[[ -n "$pr" ]] && args+=("$pr")
[[ -n "$repo" ]] && args+=(-R "$repo")

out="$(gh "${args[@]}" 2>&1)"
code=$?
((code == 0)) && exit 0
grep -qi 'no checks reported' <<<"$out" && exit 0

if ((code == 8)); then
  echo "Merge refused. Some checks are still running. Wait for them with gh pr checks --watch and merge after they pass."
elif grep -qiE 'could not resolve to a pullrequest|no pull requests found|not a git repository|could not determine' <<<"$out"; then
  echo "Merge refused. Couldn't read this PR's checks from $PWD. Name its repository with -R <owner>/<repo> or use the PR's URL."
else
  echo "Merge refused. Some checks failed. Run ci-log.sh from the love plugin to read the failure and fix it before merging."
fi
tail -n 20 <<<"$out"
exit 1
