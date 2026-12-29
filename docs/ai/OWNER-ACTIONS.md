# Owner actions

Use this file before any action that shows UI, shows a system prompt, needs
the owner's hands, or loads the machine (a load or stress test).

## Announce in chat, then wait

Write these four points in the chat text. Put the full context in the chat; use
a popup only to repeat the choice.

1. **What will appear.**
2. **Why.**
3. **What the owner clicks.** Use the checked name of the button or pane.
4. **What happens if the owner says no.**

Then wait for "yes".

## Load and stress tests

A load or stress test uses CPU, memory, disk, or many processes. A load test
through `scripts/load.sh` with at most 2 workers and 2 seconds needs no OK.
For anything larger, announce it with the four points above and wait for
"yes". Run every load test only through
`scripts/load.sh`: it records PIDs, stops all workers with a trap, and has a
hard time limit. A trap cannot catch SIGKILL; each worker also stops by itself at its time limit (60 s at most). The load test of `load.sh` (2 workers, 2 seconds) runs in the local gate and is skipped in CI (`CI=true`). After the test, check that no worker runs.

## Preflight checks

- **UI names.** Run `sw_vers`. Search the web for the exact UI name and path on
  that macOS version. Add the source link. Use the checked name in the text.
- **Plain language.** Follow `AGENTS.md` "Plain language".
- **Past actions.** Before a claim about your own past actions, quote the source
  (your earlier message or command) first. If the claim was wrong, start with
  "I was wrong".
