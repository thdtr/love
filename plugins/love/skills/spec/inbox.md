# Inbox

Run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/inbox.sh"`. It gathers everything that waits for the user in one call and leaves out empty sections. Don't run the `gh` commands it already ran. Show its result in one message, as short numbered lists with links, then resolve it in batches.

## Mode: local

No GitHub remote, or `gh` isn't logged in. It lists the local `feat/*` and `fix/*` branches with each spec's checked and total slices, and the goals in Direction. Ask which one to pick up, a branch or a goal with no branch, and stop.

## Mode: GitHub

Work through the sections in this order, with AskUserQuestion, up to 4 questions per call.

1. Decisions. Each one comes with its question, the issue's last comment. Offer the recommended answer as the first option. Post the answer as a comment on the issue, then move the label from `needs-decision` to `ready`.
2. Pull requests marked `[passing]`. Options are merge now, I'll review it first, and send it back. Merge with `gh pr merge <n> --squash --delete-branch`. Send it back by asking what to change, posting that as a comment on its issue and moving the issue label to `ready`.
3. Pull requests marked `[failing]`. Offer to fix one now with `/fix`.
4. With `ready` issues and fewer than 3 `building` on the Board line, offer `/bot`.
5. Offer to spec the next goal in Direction without an open issue, or an issue without a label.
