# Changelog

Each version is the `version` in `plugins/love/.claude-plugin/plugin.json`. Installed copies only update when that number changes.

## 0.5.1 - 2026-12-08

### Fixed

- The merge guard reads the checks of the pull request the command names. It follows `-R`/`--repo`, a PR URL, and a `cd` earlier in the command, instead of always using the folder Claude is in. A merge from another folder was refused as "checks failed" because the guard looked for the PR in the wrong repository.
- When gh can't find the PR, the refusal says so and how to name its repository, instead of "Some checks failed".

## 0.5.0 - 2026-12-08

Checks that must hold now live in code instead of in the prompt, and the steps that only gather facts run as one script instead of many tool calls.

### Changed

- The commit checks are git hooks in the project's `.githooks/`: the quick gate, the main branch guard, the secret scan and the C# test guard. They run the same from Claude Code, the Antigravity CLI and a terminal. The test guard reads the real commit message instead of guessing it from the command line.
- The plugin's hooks keep them on. Commands with `--no-verify`, or that change `core.hooksPath`, are refused, and so is a commit in a love project whose hooks aren't turned on in that clone.
- `/kickoff` starts from `doctor.sh`, which checks the machine and the project in one call and gives each missing item its install command for the distro.
- `/spec` with no argument starts from `inbox.sh`, which gathers decisions, pull requests with their checks and Risk line, the board and the goals in one call.
- `/wrap` starts from `pr-state.sh`: slices, review, whether the full gate can be skipped, risk, issue and the open PR with its checks. When CI fails, `ci-log.sh` prints the lines around each error and saves the full log under `.git/love/`. A 190-line failed log came down to 9 lines with the error.
- gitleaks' findings are shown whole when a commit is blocked, instead of the last 30 lines.

### Added

- A spec's shape is checked on each commit that changes it: the sections, the `Branch:` line, at least one Done when item, and one box and one Verify command per slice. `/spec` runs the same check before the spec checker.
- `.githooks/pre-commit.local` and `.githooks/commit-msg.local` run after love's checks, for hooks the project already had.
- The bot turns on the hooks in its clone.

### Upgrading

- Run `/kickoff` in each project. It offers to add `.githooks/` and turns the hooks on in that clone. Until then, commits in that project are refused with that instruction.
- A branch started before the upgrade has no `.githooks/`. Run `git merge main` on it before its next commit. A commit there is refused with that instruction.
- Each new clone needs `git config core.hooksPath .githooks` once. `/kickoff` and `doctor.sh --fix` do it, and a commit without it is refused with the command.
- A spec in progress that doesn't have the full format is blocked at its next commit until it's fixed. `/kickoff` lists what to fix on each `feat/` branch.
- Git hooks run inside the shell command, so give `git commit` up to 5 minutes. `AGENTS.md` from the template says so. Add the line to your project's `AGENTS.md`.

## 0.4.0 - 2026-12-07

Based on the sessions of 15 features built with love: where the tokens went and what each check found.

### Changed

- `/build` always runs `code-review` with `high` next to the reviewer, instead of only for risky or large diffs. It ran on 14 of 15 features anyway and found 40 Important bugs in 17 runs. Its Important findings get fixed like reviewer blockers.
- The reviewer checks the diff against the spec and the business rules only. Bugs that don't break either are left to `code-review`, which overlapped 14 of the reviewer's 34 findings.
- `/build` ends with the commands to try the feature by hand and points to `/clear` before `/wrap`. `/wrap` needs only the spec and git, and running it on top of the build's context took 29% of all tokens. A fresh session cuts the build sessions' tokens by 12% to 19%.
- `/wrap` skips the full gate when the spec's Review section says it passed on a sha with no code commits after it.
- `AGENTS.md`, `docs/PROJECT.md` and specs are limited by size instead of lines: 6 KB, 16 KB and 16 KB. At 80 lines, `PROJECT.md` went from 17.7 KB to 34.3 KB as lines grew longer.
- The quick gate formats every changed file before it runs, and stages again the files that were fully staged. Most edits arrive through Bash, which the format-on-edit hook never sees.
- `/kickoff` tells you to commit the setup on `fix/set-up-love` when it includes files the gate counts as code, since the main branch guard blocks them on main.

### Added

- `/kickoff` writes `REVIEW.md`, so `/code-review` also checks the business rules in `docs/PROJECT.md`. Needs Claude Code 2.1.333 or newer to take effect; older versions ignore it.

### Removed

- `/wrap` no longer runs `security-review`. It found nothing in 7 runs that `code-review` had not already covered. Run it yourself when you want it.

### Upgrading

- The new size limits apply on their own, the next time a commit touches one of these files. A `docs/PROJECT.md` over 16 KB blocks that commit until it's cut.
- Copy `templates/REVIEW.md` from the plugin to the project root and fill it in. Without it, `/code-review` works as before.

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
