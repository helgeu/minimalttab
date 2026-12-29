---
name: resume
description: Use at the start of a session, after a restart, or when you resume work on MinimAltTab. Loads the owner rules, RESUME notes, open PRs, in-progress work, worktrees, and the process/feature balance in one run, before you plan.
---

# Resume

1. Run `scripts/resume.sh` from the repo. It is read only.
2. Read all of the output. It holds:
   - owner rules (`owner-*` memories) in full,
   - RESUME memories,
   - open PRs: head sha7, latest review verdict, and whether it matches the head,
   - in-progress and owner-labelled beads items,
   - worktrees and their dirty state,
   - the balance of process and feature tasks in progress.
3. Follow every owner rule. Obey a `WARNING` line: start feature work before more process work.
4. Then read `docs/PLAN.md` and `bd ready`, and plan.

Add a new owner rule with `bd remember` and a key that starts with `owner-rule`. The script prints it from then on.
