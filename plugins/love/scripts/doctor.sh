#!/usr/bin/env bash
# doctor.sh [--fix]
# Shared by love (Claude Code) and love-antigravity: keep both copies the same.
# Checks that this machine and the project in the current directory are ready
# for love. One line per item: "ok", "miss" (with the command that fixes it)
# or "warn". Exits 1 when anything is missing.
# --fix turns on the project's git hooks in this clone, the one fix that
# changes nothing committed.

set -uo pipefail

fix=0
[[ "${1:-}" == --fix ]] && fix=1
missing=0
warnings=0

ok() { printf 'ok    %s\n' "$1"; }
miss() { printf 'miss  %s: %s\n' "$1" "$2"; missing=$((missing + 1)); }
warn() { printf 'warn  %s: %s\n' "$1" "$2"; warnings=$((warnings + 1)); }

# The install command for this distro, from /etc/os-release.
distro=""
if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  distro="$(. /etc/os-release && echo "${ID:-} ${ID_LIKE:-}")"
fi
install() { # package name, by manager: dnf apt pacman zypper
  local dnf="$1" apt="${2:-$1}" pacman="${3:-$1}" zypper="${4:-$1}"
  case " $distro " in
    *" fedora "* | *" rhel "* | *" centos "*) echo "sudo dnf install -y $dnf" ;;
    *" debian "* | *" ubuntu "*) echo "sudo apt install -y $apt" ;;
    *" arch "*) echo "sudo pacman -S $pacman" ;;
    *" suse "* | *" opensuse "*) echo "sudo zypper install $zypper" ;;
    *) echo "install $dnf with your package manager" ;;
  esac
}

echo "Machine"
if [[ "$(uname -s)" == Linux ]]; then ok "Linux"; else miss "Linux" "love runs on Linux only"; fi

bash_major="$(bash -c 'echo "${BASH_VERSINFO[0]}"' 2>/dev/null)"
if ((${bash_major:-0} >= 5)); then ok "bash $(bash -c 'echo "${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]}"')"; else miss "bash 5" "$(install bash)"; fi

for tool in git jq; do
  if command -v "$tool" >/dev/null 2>&1; then ok "$tool"; else miss "$tool" "$(install "$tool")"; fi
done

if ! command -v gh >/dev/null 2>&1; then
  miss "gh" "$(install gh gh github-cli gh), then gh auth login"
elif gh auth status >/dev/null 2>&1; then
  ok "gh, logged in"
else
  miss "gh login" "gh auth login"
fi

if command -v gitleaks >/dev/null 2>&1; then ok "gitleaks"; else
  warn "gitleaks" "$(install gitleaks). Without it, commits aren't checked for secrets"
fi

root="$(git rev-parse --show-toplevel 2>/dev/null)"
if [[ -z "$root" ]]; then
  echo
  echo "Project"
  echo "none  not a git repository"
else
  cd "$root" || exit 1
  echo
  echo "Project $root"
  if [[ -f AGENTS.md && -f scripts/gate.sh ]]; then
    ok "set up by love (AGENTS.md, scripts/gate.sh)"
  else
    echo "none  not set up by love: run /kickoff in Claude Code"
  fi

  if [[ -f .githooks/pre-commit ]]; then
    for hook in pre-commit commit-msg; do
      if [[ ! -f ".githooks/$hook" ]]; then
        miss ".githooks/$hook" "run /kickoff in Claude Code to add it"
      elif [[ ! -x ".githooks/$hook" ]]; then
        miss ".githooks/$hook executable" "chmod +x .githooks/$hook, then commit the mode change"
      fi
    done
    path="$(git config --get core.hooksPath 2>/dev/null)"
    if [[ "$path" == .githooks || "$path" == "$root/.githooks" ]]; then
      ok "git hooks on (core.hooksPath .githooks)"
    elif ((fix)); then
      git config core.hooksPath .githooks && ok "git hooks on (turned on now)"
    elif [[ -n "$path" ]]; then
      miss "git hooks" "core.hooksPath is $path. Move those hooks to .githooks/<hook>.local, then git config core.hooksPath .githooks"
    else
      miss "git hooks" "git config core.hooksPath .githooks (or doctor.sh --fix)"
    fi
  elif [[ -f AGENTS.md && -f scripts/gate.sh ]]; then
    miss "git hooks" "no .githooks/, set up by an older love: run /kickoff in Claude Code"
  fi

  if [[ -f scripts/gate.sh && ! -x scripts/gate.sh ]]; then
    miss "scripts/gate.sh executable" "chmod +x scripts/gate.sh"
  fi

  if git remote get-url origin >/dev/null 2>&1; then
    ok "remote $(git remote get-url origin)"
  else
    warn "remote" "none, so no CI and no pull requests"
  fi

  if [[ -d .love/bot ]]; then
    if command -v podman >/dev/null 2>&1; then ok "podman"; else miss "podman" "$(install podman)"; fi
    env_file="$HOME/.config/love/bot.env"
    if [[ ! -f "$env_file" ]]; then
      miss "bot.env" "create $env_file, see the Bots setup in love's autonomy reference"
    elif [[ "$(stat -c %a "$env_file")" != 600 ]]; then
      miss "bot.env mode" "chmod 600 $env_file"
    else
      ok "bot.env"
    fi
  fi
fi

echo
if ((missing)); then
  echo "$missing missing, $warnings warning(s)"
  exit 1
fi
echo "ready, $warnings warning(s)"
