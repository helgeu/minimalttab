# Owner actions

Use this file before any action that shows UI, shows a system prompt, or needs
the owner's hands.

## Announce in chat, then wait

Write these four points in the chat text. Put the full context in the chat; use
a popup only to repeat the choice.

1. **What will appear.**
2. **Why.**
3. **What the owner clicks.** Use the checked name of the button or pane.
4. **What happens if the owner says no.**

Then wait for "yes".

## Preflight checks

- **UI names.** Run `sw_vers`. Search the web for the exact UI name and path on
  that macOS version. Add the source link. Use the checked name in the text.
- **Plain language.** Give each technical term a one-line plain meaning the
  first time. Say each point once; link back to it later.
- **Past actions.** Before a claim about your own past actions, quote the source
  (your earlier message or command) first. If the claim was wrong, start with
  "I was wrong".
