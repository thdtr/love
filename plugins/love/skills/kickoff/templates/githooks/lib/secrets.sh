#!/usr/bin/env bash
# Blocks the commit when gitleaks finds a secret in the staged changes.
# Does nothing without gitleaks. Its output is never trimmed to a summary.

set -uo pipefail

command -v gitleaks >/dev/null 2>&1 || exit 0
root="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$root" || exit 0

if ! out="$(gitleaks git --pre-commit --staged --redact --no-banner 2>&1)"; then
  {
    echo "Commit blocked. gitleaks found what looks like a secret in the staged changes. Move it to an environment variable and commit again."
    echo "$out"
  } >&2
  exit 1
fi
exit 0
