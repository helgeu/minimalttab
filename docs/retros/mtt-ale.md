# Step checks: mtt-ale

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-29 mtt-ale.15: close.sh: reset the retros branch after its step-check PR merges
- Went wrong: First version could drop a step check written after the merge
- Slowed us: One review round for the data-loss fix
- Change: nothing

## 2026-12-30 mtt-ale.22: Your decision: auto-update scope, dependency, and default
- Went wrong: nothing
- Slowed us: The owner needed comparison data before choosing.
- Change: nothing

## 2026-12-31 mtt-ale.1: Esc cancels the switcher without switching
- Went wrong: the first e2e hotkey runs failed on a focus race in the new step and one run failed in step 1 for an unproven environment reason
- Slowed us: run lock waits
- Change: nothing

## 2027-01-01 mtt-ale.29: Esc held before Option+Tab: app gets key-down with no key-up
- Went wrong: nothing
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel
- Change: nothing
