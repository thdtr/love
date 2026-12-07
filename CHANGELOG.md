# Changelog

Each version is the `version` in `plugins/love/.claude-plugin/plugin.json`. Installed copies only update when that number changes.

## 0.3.1 - 2026-12-07

### Fixed

- The bot no longer gets the commands that ask rules guard, such as `rm -rf`, `git reset --hard` and a project's deploy or database commands. Since 0.2.2, `run.sh` emptied every ask rule in the bot's clone. It now keeps `git push` and `gh issue create` allowed and turns every other ask into a deny, so the bot can push and open issues but is refused the rest, and the refusal fails the run.

### Upgrading

Files that `/kickoff` already copied into a project don't update on their own. In `.love/bot/run.sh`, replace the `jq '.permissions.ask = []'` line with the new `jq` command from `templates/bot/run.sh`.

## 0.3.0 - 2026-12-06

### Added

- In C# test files, a commit that removes or changes lines of an existing test, deletes a test file, or adds an xUnit skip (`Skip =`, `Explicit = true`, `Assert.Skip`, `WithSkip`) is blocked unless its message has a `Test-change: <why>` line. New tests and new cases in existing test files pass. Conditional skips (`SkipWhen`, `SkipUnless`) aren't blocked. The reviewer checks each reason against the spec.
- Each slice commit from `/build`, and each `/fix` commit with a reproduction test, has a `Red: <command> → <failure line>` line showing the test failed first. The reviewer flags slice commits without one.

### Changed

- `/build` doesn't bend a test that turns out wrong. It changes it only when the spec says otherwise and records why in Decisions.

### Upgrading

Files that `/kickoff` already copied into a project don't update on their own. In `.claude/rules/tests.md`, replace the last rule with the one in the new template. The test guard needs nothing.

## 0.2.2 - 2026-12-06

### Fixed

- The bot no longer loses its work. Under `claude -p`, ask rules are refused even with `--dangerously-skip-permissions`, so `git push` always failed and the container took the commits with it. `run.sh` now empties the ask rules in the bot's clone (deny rules stay) and pushes the branch right after `/love:build`, even when the build fails.
- `run.sh` runs Claude with `--permission-prompts none` and fails when the run has permission denials, printing them in the log. Before, a refused call still ended with exit code 0.

### Added

- `stacks.md` lists the hosts the bot firewall needs for .NET, including the ones for NuGet's package signature check.

### Upgrading

Files that `/kickoff` already copied into a project don't update on their own. Copy the new `templates/bot/run.sh` over `.love/bot/run.sh`, keeping any project lines such as toolchain links.

## 0.2.1 - 2026-12-05

### Added

- `/kickoff` knows the C#/.NET stack: gate and format commands, NuGet lock file, EF Core ask rules, CI setup and the weekly dependency audit. The quick check skips tests marked `[Trait("Category", "Slow")]`.

## 0.2.0 - 2026-11-28

### Changed

- `/ship` is now `/wrap`, since Claude Code has its own `/ship`. Same steps as before. Typing `/ship` now runs Claude Code's command, which doesn't fold the spec.
- The bot runs `/love:build` and `/love:wrap`, so a built-in command with the same name can't take their place.
- UI checks use the `run` skill instead of `/verify`, which Claude can't start on its own.
- `/wrap` on a `fix/` branch fixes the findings `/code-review` marks Important.
- The secret scan and the main branch guard block the commit when they crash or time out, instead of letting it through.
- love needs Claude Code 2.1.323 or newer.

### Upgrading

Files that `/kickoff` already copied into a project don't update on their own. In `.love/bot/run.sh`, change `"/build #$ISSUE"` to `"/love:build #$ISSUE"` and `"/ship"` to `"/love:wrap"`. In `.claude/rules/ui.md`, change `` `/verify` `` to `` the `run` skill ``.

## 0.1.1 - 2026-11-21

### Fixed

- `scripts/format.sh`, as `/kickoff` writes it, stops when it can't enter the project folder instead of formatting from the wrong place.

## 0.1.0 - 2026-11-21

First release.

### Added

- `/kickoff` sets up a new or existing project, or only the machine of someone joining it.
- `/spec` interviews you and writes a short spec with vertical slices. Alone, it shows the inbox with decisions waiting, pull requests to merge and failing CI.
- `/build` builds the spec one tested slice at a time and ends with an independent review.
- `/fix` finds the root cause before changing code.
- `/ship` folds the spec into `docs/PROJECT.md`, opens the pull request with a review guide and waits for CI.
- `/bot` sends ready issues to bots running in a Podman container.
- Hooks that format each edit, run the quick gate before each commit and at the end of each turn, scan for secrets, keep code off main and block merges while CI is pending or red.
- Size limits for `AGENTS.md`, `docs/PROJECT.md` and specs.
