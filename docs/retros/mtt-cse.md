# Step checks: mtt-cse

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-30 mtt-cse.2: Incident: 0.2.0 release log showed the signing identity name (recurrence of mtt-zp3.143)
- Went wrong: The identity leak came back, and the first retro was never written.
- Slowed us: The 0.2.0 release was delayed.
- Change: Action items mtt-cse.4 to .13 wait for the owner's choice.
- Retro: docs/retros/2026-12-30.md

## 2026-12-30 mtt-zp3.143: Incident: PR #77 body exposed the signing identity and team ID
- Went wrong: Signing identity exposures in CI logs and in local agent output.
- Slowed us: Its retro was never written until mtt-cse.2 came back.
- Change: Action items mtt-cse.4 to mtt-cse.13 wait for the owner.
- Retro: docs/retros/2026-12-30.md

## 2026-12-31 mtt-cse.11: Keep incident retros at P2 under functionality-first; raise a recurrence to P1
- Went wrong: nothing
- Slowed us: nothing
- Change: Rule recorded: incident retros are P2 or higher; a returning incident gets P1.

## 2026-12-31 mtt-cse.17: merge.sh: refuse a PR body with zero acceptance items
- Went wrong: the brief gave a fix type for a tooling PR, so pr-title failed; the approval failed to post twice because the reviewer's script copy predated PR #115
- Slowed us: retitle and two failed review posts
- Change: briefs give chore/ci/build/test types for tooling PRs

## 2026-12-31 mtt-cse.16: Add merge=union for append-only docs (TESTING.md) and a PLAN.md Decisions duplicate check
- Went wrong: the implementer wrote a stray file into the main checkout
- Slowed us: nothing
- Change: nothing

## 2026-12-31 mtt-cse.22: review-post.sh: resolve the jq library path to an absolute path
- Went wrong: the original error could not be reproduced and the new test also passes on the old code; the reviewer edited a script in its own worktree
- Slowed us: several vale-commit retries on the commit message
- Change: nothing

## 2026-12-31 mtt-cse.20: Run lock: hold an instance lease while a worktree's MinimAltTab runs, so e2e waits instead of failing
- Went wrong: the implementer amended the wrong commit locally (recovered via reflog, nothing pushed)
- Slowed us: run lock waits behind other agents' e2e
- Change: nothing

## 2026-12-31 mtt-zp3.149: Squash merges can create gitleaks findings that no PR commit shows
- Went wrong: nothing
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel
- Change: nothing
