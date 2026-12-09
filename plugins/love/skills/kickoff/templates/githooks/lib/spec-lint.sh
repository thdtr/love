#!/usr/bin/env bash
# spec-lint.sh <docs/specs/<slug>.md>...
# Checks the shape of a spec, so the builder doesn't have to: the sections,
# the Branch line, done criteria, and a box and a Verify command per slice.
# Prints one line per problem and exits 1 when there is any.

set -uo pipefail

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
