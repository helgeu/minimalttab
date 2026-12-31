# Step checks: mtt-ale.23

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-30 mtt-ale.23.3: Auto-update 2: setup-update-key.sh stores the EdDSA key as a CI secret
- Went wrong: The first test used macOS-only `stat` and `lsof`, and the Linux lint job caught it.
- Slowed us: One review round.
- Change: none

## 2026-12-30 mtt-ale.23.2: Auto-update 1: add Sparkle 2.11.2 (off), signing, clean-room exception
- Went wrong: The Release run could not run on the PR branch because of the Require main guard
- Slowed us: Two runs got no runner during a GitHub Actions incident; the proof moved to after the merge
- Change: none

## 2026-12-30 mtt-ale.23.3: Auto-update 2: setup-update-key.sh stores the EdDSA key as a CI secret
- Went wrong: The first test used macOS-only stat and lsof, and the Linux lint job caught it
- Slowed us: One review round
- Change: none

## 2026-12-31 mtt-ale.23.1: Your decision: auto-update behaviour (5 choices)
- Went wrong: nothing
- Slowed us: The owner decision round.
- Change: nothing

## 2026-12-31 mtt-ale.23.4: Your action: create the Sparkle update signing key (one script run)
- Went wrong: the owner did not know what the backup step meant
- Slowed us: one explanation round
- Change: explain the purpose of a key before asking the owner to store it

## 2026-12-31 mtt-ale.23.6: Auto-update 4: menu items, opt-in toggle, gentle update reminder
- Went wrong: nothing
- Slowed us: PR #112 got a docs/PLAN.md conflict once #110 merged; it needs a manual merge and a fresh review
- Change: nothing

## 2026-12-31 mtt-ale.23.5: Auto-update 3: signed appcast in release.yml, uploaded by publish.sh
- Went wrong: PR #112 conflicted in docs/PLAN.md after PR #110 merged and needed a re-review; the PR body had no acceptance checkboxes
- Slowed us: manual merge and fresh review, about 20 min
- Change: nothing
