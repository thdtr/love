#!/usr/bin/env bash
# spec-lint.sh <docs/specs/<slug>.md>...
# spec-lint.sh --branches
# Checks the shape of a spec, so the builder doesn't have to: the sections,
# the Branch line, done criteria, and a box and a Verify command per slice.
# Prints one line per problem and exits 1 when there is any.
# --branches checks the spec on each local feat/<slug> branch instead, since
# specs in progress live there.

set -uo pipefail

if [[ "${1:-}" == --branches ]]; then
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
  cd "$root" || exit 0
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  status=0
  checked=0
  while read -r branch; do
    slug="${branch#feat/}"
    mkdir -p "$tmp/$slug"
    git show "$branch:docs/specs/$slug.md" >"$tmp/$slug/$slug.md" 2>/dev/null || continue
    checked=$((checked + 1))
    out="$(bash "$0" "$tmp/$slug/$slug.md")" || status=1
    [[ -n "$out" ]] && sed "s|^$tmp/$slug/|$branch:docs/specs/|" <<<"$out" | grep -v '^Fix the spec'
  done < <(git for-each-ref --format='%(refname:short)' 'refs/heads/feat/*')
  if ((status)); then echo "Fix each spec's shape on its branch. The format is in the spec skill."; else echo "$checked spec(s) on feat/ branches, no problems."; fi
  exit "$status"
fi

status=0
for spec in "$@"; do
  [[ -f "$spec" ]] || continue
  slug="$(basename "$spec" .md)"
  problems="$(awk -v slug="$slug" '
    function slice_end() {
      if (slice == "") return
      if (boxes != 1) print "slice \"" slice "\" needs one \"- [ ] done\" line, it has " boxes
      if (!verify) print "slice \"" slice "\" has no \"- Verify: `<command>`\" line"
    }
    NR == 1 && !/^# [^[:space:]]/ { print "the first line must be \"# <Feature>\"" }
    /^```/ { fence = !fence; next }
    fence { next }
    /^Branch:/ {
      branch = 1
      if ($0 !~ "^Branch:[[:space:]]+feat/" slug "[[:space:]]*$") print "the Branch line must be \"Branch: feat/" slug "\""
    }
    /^## / {
      slice_end(); slice = ""
      section = substr($0, 4); sub(/[[:space:]]+$/, "", section)
      seen[section] = 1
      next
    }
    section == "Done when" && /^- \[[ xX]\] / { done_items++ }
    section == "Slices" && /^### / { slice_end(); slice = substr($0, 5); boxes = 0; verify = 0; slices++; next }
    slice != "" && /^- \[[ xX]\] done[[:space:]]*$/ { boxes++ }
    slice != "" && /^- Verify:[[:space:]]*`[^`]+`/ { verify = 1 }
    END {
      slice_end()
      if (!branch) print "no \"Branch: feat/" slug "\" line"
      n = split("Problem|Done when|Out of scope|Decisions|Slices", need, "|")
      for (i = 1; i <= n; i++) if (!(need[i] in seen)) print "no \"## " need[i] "\" section"
      if (("Done when" in seen) && !done_items) print "\"## Done when\" has no \"- [ ] <criterion>\" item"
      if (("Slices" in seen) && !slices) print "\"## Slices\" has no \"### 1. <behavior>\" slice"
    }
  ' "$spec")"
  if [[ -n "$problems" ]]; then
    sed "s|^|$spec: |" <<<"$problems"
    status=1
  fi
done
((status == 0)) || echo "Fix the spec's shape. The format is in the spec skill."
exit "$status"
