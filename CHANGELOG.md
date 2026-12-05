# Changelog

Each version is the `version` in `plugins/love/.claude-plugin/plugin.json`. Installed copies only update when that number changes.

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
