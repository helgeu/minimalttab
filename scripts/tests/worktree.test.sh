#!/usr/bin/env bash
# Tests for worktree.sh in a temp git repo. Changes nothing outside $TMPDIR.
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

pass=0
failed=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1"; failed=$((failed + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q -b main "$tmp/seed"
git -C "$tmp/seed" -c commit.gpgsign=false commit -q --allow-empty -m init
git clone -q "$tmp/seed" "$tmp/root"
mkdir "$tmp/root/scripts"
cp scripts/worktree.sh "$tmp/root/scripts/"
cp scripts/commit-types.txt "$tmp/root/scripts/"
sha="$(git -C "$tmp/root" rev-parse HEAD)"
wt() { "$tmp/root/scripts/worktree.sh" "$@"; }

wt create rev --detach "$sha" >/dev/null
if [ -d "$tmp/root/.worktrees/rev" ]; then ok "detached worktree created"; else bad "detached worktree created"; fi
if [ "$(git -C "$tmp/root/.worktrees/rev" rev-parse HEAD)" = "$sha" ]; then ok "HEAD at sha"; else bad "HEAD at sha"; fi
if git -C "$tmp/root/.worktrees/rev" symbolic-ref -q HEAD >/dev/null; then bad "HEAD detached"; else ok "HEAD detached"; fi
if [ -z "$(git -C "$tmp/root" branch --list rev)" ]; then ok "no local branch"; else bad "no local branch"; fi
if wt create rev --detach "$sha" >/dev/null 2>&1; then bad "existing folder rejected"; else ok "existing folder rejected"; fi
if wt create bad --detach deadbeef >/dev/null 2>&1; then bad "bad sha rejected"; else ok "bad sha rejected"; fi
if wt create bad --detach >/dev/null 2>&1; then bad "missing sha rejected"; else ok "missing sha rejected"; fi
wt remove rev >/dev/null
if [ ! -e "$tmp/root/.worktrees/rev" ] && ! git -C "$tmp/root" worktree list --porcelain | grep -Fq rev; then ok "remove cleans up"; else bad "remove cleans up"; fi
if [ "$(git -C "$tmp/root" branch --list | wc -l | tr -d ' ')" = 1 ]; then ok "no leftover branch"; else bad "no leftover branch"; fi

wt create fix/x >/dev/null
if [ -d "$tmp/root/.worktrees/fix-x" ]; then ok "folder uses dash"; else bad "folder uses dash"; fi
if [ "$(git -C "$tmp/root/.worktrees/fix-x" branch --show-current)" = "fix/x" ]; then ok "branch keeps slash"; else bad "branch keeps slash"; fi
wt remove fix-x >/dev/null
wt create wt-a docs/y >/dev/null
if [ "$(git -C "$tmp/root/.worktrees/wt-a" branch --show-current)" = "docs/y" ]; then ok "explicit branch kept"; else bad "explicit branch kept"; fi
wt remove wt-a >/dev/null
if out="$(wt create review-post 2>&1)"; then bad "no prefix rejected"; else ok "no prefix rejected"; fi
if grep -q "feat fix docs" <<<"$out"; then ok "message lists prefixes"; else bad "message lists prefixes"; fi
if [ ! -e "$tmp/root/.worktrees/review-post" ]; then ok "no folder on refusal"; else bad "no folder on refusal"; fi
if wt create nope/x >/dev/null 2>&1; then bad "unknown prefix rejected"; else ok "unknown prefix rejected"; fi

# remove refuses while a process runs from the folder (stub ps lists the processes).
stubs="$tmp/stubs"
mkdir -p "$stubs"
wt create fix/busy >/dev/null
wt create fix/busy2 >/dev/null
busy="$(cd "$tmp/root/.worktrees/fix-busy" && pwd -P)"
busy2="$(cd "$tmp/root/.worktrees/fix-busy2" && pwd -P)"
cat >"$stubs/ps" <<S
#!/usr/bin/env bash
echo "  111 /bin/bash"
echo "  4242 $busy/build/Build/Products/Debug/MinimAltTab Dev.app/Contents/MacOS/MinimAltTab Dev"
S
chmod +x "$stubs/ps"
if out="$(PATH="$stubs:$PATH" wt remove fix-busy 2>&1)"; then bad "remove refused while a process runs"; else ok "remove refused while a process runs"; fi
if grep -q "pid 4242" <<<"$out"; then ok "message names the pid"; else bad "message names the pid"; fi
if [ -d "$tmp/root/.worktrees/fix-busy" ]; then ok "folder kept on refusal"; else bad "folder kept on refusal"; fi
cat >"$stubs/ps" <<S
#!/usr/bin/env bash
echo "  4243 $busy2/build/Build/Products/Debug/MinimAltTab Dev.app/Contents/MacOS/MinimAltTab Dev"
S
if PATH="$stubs:$PATH" wt remove fix-busy >/dev/null 2>&1; then ok "a process of fix-busy2 does not block fix-busy"; else bad "a process of fix-busy2 does not block fix-busy"; fi
if PATH="$stubs:$PATH" wt remove fix-busy2 >/dev/null 2>&1; then bad "a process of fix-busy2 blocks fix-busy2"; else ok "a process of fix-busy2 blocks fix-busy2"; fi
cat >"$stubs/ps" <<S
#!/usr/bin/env bash
echo "  111 /bin/bash"
S
if PATH="$stubs:$PATH" wt remove fix-busy2 >/dev/null 2>&1; then ok "remove works when no process runs from it"; else bad "remove works when no process runs from it"; fi

echo "$pass passed, $failed failed"
[ "$failed" -eq 0 ]
