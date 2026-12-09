<div align="center">
  <img src="assets/logo.svg" width="240" alt="love">
  <p>You decide. Claude does the work.</p>
  <p><a href="README.pt-BR.md">Português</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="CONTRIBUTING.md">Contributing</a></p>
  <p>
    <a href="https://github.com/thdtr/love/actions/workflows/ci.yml"><img src="https://github.com/thdtr/love/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
    <a href="https://github.com/thdtr/love/releases/latest"><img src="https://img.shields.io/github/v/release/thdtr/love" alt="Release"></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License"></a>
  </p>
</div>

love is a [Claude Code](https://code.claude.com/docs/en/overview) plugin for building software with agents. You approve a short spec, Claude builds it in small tested steps and opens the pull request. Checks run on every edit and every commit, and ready work can go to bots.

## Requirements

- Linux
- Claude Code
- git, bash 5 and jq
- [GitHub CLI](https://cli.github.com/), logged in with `gh auth login`
- [gitleaks](https://github.com/gitleaks/gitleaks), if you want secrets caught before each commit
- [Podman](https://podman.io/), only for bots

## Install

```sh
claude plugin marketplace add thdtr/love
claude plugin install love@love
```

Open Claude Code in your project and run `/kickoff`. It asks only what the code can't tell it and shows every change before writing. In a project that already uses love, it only sets up your machine.

## Commands

| Command | What it does |
|---|---|
| `/kickoff` | Sets up the project, or just your machine when the project is already set up |
| `/spec` | Alone, shows your inbox. With a description or `#42`, interviews you and writes the spec |
| `/build` | Builds the spec slice by slice, each with a test and a commit, then reviews it |
| `/fix` | Finds the root cause of a bug before touching the code. Also takes small changes |
| `/wrap` | Opens the pull request and waits for CI. Merges only when you say so |
| `/bot` | Sends ready issues to bots |

## A feature from start to finish

```text
> /spec "customers can save products to a wishlist"
> /clear
> /build wishlist
> /clear
> /wrap
```

- `/spec` asks only what matters, each question with a suggested answer, and writes `docs/specs/wishlist.md` on a new branch.
- `/build` gives each slice a test that fails first, the code and a commit. It asks you first about data, permissions or money. At the end two reviewers that never saw the conversation check the diff, one against the spec and one for bugs.
- `/wrap` opens the pull request with the decisions Claude made alone, the places worth your attention and the proof that it works. You merge.

For a bug, run `/fix "the cart total ignores the coupon"`.

## Inbox and board

`/spec` alone lists what's waiting for you: questions from bots, pull requests ready to merge and failing CI.

GitHub issues are the board, and a label shows where each card is.

```text
needs-decision  →  ready  →  building  →  review
     you            you       Claude       you
```

## Bots

A bot builds a `ready` issue inside a Podman container that only reaches GitHub, Anthropic and your package registries, then opens the pull request. It asks on the issue when it needs a decision. Bots never merge.

Set it up once per machine.

1. Run `/kickoff` and say yes to bots.
2. Run `claude setup-token` and copy the token.
3. Create a [fine-grained GitHub token](https://github.com/settings/personal-access-tokens/new) for this repository only, with read and write on contents, issues and pull requests.
4. Save both tokens.

```sh
mkdir -p ~/.config/love
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\nGH_TOKEN=%s\n' 'claude-token' 'github-token' > ~/.config/love/bot.env
chmod 600 ~/.config/love/bot.env
```

`/bot` sends the oldest ready issue and `/bot 3` sends up to three. At most three run at once. Logs go to `.love/bot/logs/<issue>.log`.

## What runs on its own

| When | What happens |
|---|---|
| After each edit | The file gets formatted |
| Before each commit | Types, lint and the tests for what changed run, gitleaks looks for secrets, code can't go straight to main, a spec must have its sections and a Verify command per slice, and an existing C# test can't be removed, skipped or changed without a `Test-change:` line |
| At the end of each turn | The same check runs on what wasn't committed |
| Before a merge | The merge waits for CI to pass |

A failed check stops the commit and Claude fixes the cause. The commit checks are git hooks in your project's `.githooks/`, so they also run from a terminal or another agent, and `--no-verify` is refused. The checks themselves live in `scripts/gate.sh`, and CI runs it with `--all`.

## What it adds to your project

| Path | What it's for |
|---|---|
| `AGENTS.md` and `CLAUDE.md` | How to work in this project, in under 6 KB |
| `docs/PROJECT.md` | Product, business rules and architecture, in under 16 KB |
| `docs/specs/` | Specs in progress. `/wrap` folds each into `PROJECT.md` |
| `REVIEW.md` | What `/code-review` checks beyond bugs |
| `scripts/gate.sh` and `scripts/format.sh` | The checks and the formatters |
| `.githooks/` | The commit checks, turned on per clone with `git config core.hooksPath .githooks` |
| `.claude/` | Permissions, plugin setup and rules for tests and UI |
| `.github/workflows/ci.yml` | CI |
| `.love/bot/` | The bot container, if you use bots |

## Safety

Claude can't read your SSH keys, cloud credentials or gh token, and force push is blocked. Push, merge and new issues ask you first. Keep only development credentials in `.env`.

## Updating

Projects set up by `/kickoff` update love on their own. By hand, open `/plugin`, then Marketplaces, `love` and Update. Changes are in the [changelog](CHANGELOG.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
