import assert from "node:assert/strict"
import { test } from "node:test"
import { MSG, check, checkShell, sessionStartText } from "./rules.js"

const roots = ["/Users/me/git/minimalttab", "/private/var/folders/ab/cd/T"]

const blocked = [
  ["pkill MinimAltTab", MSG.kill],
  ["killall MinimAltTab", MSG.kill],
  ["sudo pkill -f x", MSG.kill],
  ["echo hi && pkill foo", MSG.kill],
  ["find / -name '*.swift'", MSG.search],
  ["find /Users -name x", MSG.search],
  ["rg foo /", MSG.search],
  ["rg -g '*.swift' foo /Users/me", MSG.search],
  ["grep -r foo /etc", MSG.search],
  ["fd foo /", MSG.search],
  ["du -sh /", MSG.search],
  ["echo hi > /tmp/x", MSG.tmp],
  ["echo hi >> /private/tmp/x", MSG.tmp],
  ["echo hi >/tmp/x", MSG.tmp],
  ["echo hi | tee /tmp/x", MSG.tmp],
  ["cp a.txt /tmp/a.txt", MSG.tmp],
  ["mv -f a.txt /private/tmp/", MSG.tmp],
  ["git worktree add ../x", MSG.worktree],
  ["git -C repo worktree add x", MSG.worktree],
  ["gh pr merge 12 --squash", MSG.merge],
  ["gh api repos/o/r/pulls/12/merge -X PUT", MSG.merge],
  ["gh api /repos/o/r/pulls/12/merge -X PUT", MSG.merge],
  ["gh api pulls/12/merge -X PUT", MSG.merge],
  ["gh pr merge 1 --squash --match-head-commit abc123", MSG.merge],
  ["gh pr merge 1 -R o/r --squash --match-head-commit abc123", MSG.merge],
  ["gh pr merge 1 --repo=o/r --match-head-commit abc123", MSG.merge],
  ["gh pr merge 1 -R helgeu/homebrew-tap-evil --match-head-commit abc123", MSG.merge],
  ["gh pr merge 1 -R helgeu/homebrew-tapx --match-head-commit abc123", MSG.merge],
  ["gh pr merge 1 -R Helgeu/Homebrew-Tap --match-head-commit abc123", MSG.merge],
  ["gh pr merge 1 -R https://github.com/helgeu/homebrew-tap --match-head-commit abc123", MSG.merge],
  ["gh pr merge 1 -R helgeu/homebrew-tap -R o/r --match-head-commit abc123", MSG.merge],
  ["gh pr merge 1 -R o/r --repo helgeu/homebrew-tap --match-head-commit abc123", MSG.merge],
  ["gh pr merge 1 -sR o/r --match-head-commit abc123", MSG.merge],
  ["codesign -dvv build/x.app", MSG.identity],
  ["codesign -d --entitlements - build/x.app", MSG.identity],
  ["codesign -dvvv build/x.app 2>&1", MSG.identity],
  ["codesign --display --verbose=4 build/x.app", MSG.identity],
  ["codesign -dvv build/x.app | scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | grep Authority", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | tee out.txt | scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | ./bin/scripts-redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 || scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | ./myscripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | scripts/redact.sh.bak", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | scripts/xscan-log.sh", MSG.identity],
  ["codesign -dvv build/x.app >&2 | scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>/dev/null | scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1; scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app > out.txt 2>&1", MSG.identity],
  ["sudo codesign -dvv build/x.app", MSG.identity],
  ["env FOO=1 codesign -dvv build/x.app", MSG.identity],
  ["x=$(codesign -dvv build/x.app 2>&1); echo $x", MSG.identity],
  ["bash -c 'codesign -dvv build/x.app'", MSG.identity],
  ["security find-identity -v -p codesigning", MSG.identity],
  ["security find-identity -v -p codesigning | grep -c Developer", MSG.identity],
  ["security -q find-identity", MSG.identity],
  ["scripts/release.sh --dry-run", MSG.identity],
  ["scripts/release.sh --version 1.2.3 --dry-run", MSG.identity],
  ["scripts/release.sh --dry-run | scripts/redact.sh", MSG.identity],
  ["gh run view 123 --log", MSG.identity],
  ["gh run view 123 --log-failed", MSG.identity],
  ["gh run view --log --job 5 -R o/r", MSG.identity],
  ["gh run view 123 --log | grep error", MSG.identity],
  ["gh run view 123 --log | head -n 5 | scripts/scan-log.sh -", MSG.identity],
  ["gh api repos/o/r/actions/runs/123/logs", MSG.identity],
  ["gh api repos/o/r/actions/jobs/123/logs", MSG.identity],
  ["gh pr edit 5 -bTEXT", MSG.pr],
  ["gh pr edit 5 -Ffile.md", MSG.pr],
  ["gh pr edit 5 --title t -bfoo", MSG.pr],
  ["gh pr edit 5 -b=foo", MSG.pr],
  ["gh pr edit 5 -xbfoo", MSG.pr],
  ["gh pr edit 5 --body-file=x.md --title t", MSG.pr],
  ["gh pr edit 5 -R o/r -bfoo", MSG.pr],
  ["gh api repos/o/r/pulls/5 --method=PATCH -f body=y", MSG.pr],
  ["gh api repos/o/r/pulls/5 --method=patch", MSG.pr],
  ["gh api repos/o/r/pulls/5 --method patch", MSG.pr],
  ["gh api repos/o/r/pulls/5 -XPATCH", MSG.pr],
  ["gh api repos/o/r/pulls/5 -X patch", MSG.pr],
  ["gh api repos/o/r/pulls/5 -X DELETE", MSG.pr],
  ["gh api repos/o/r/pulls/5 -sXPATCH", MSG.pr],
  ["gh api repos/o/r/pulls/5 -fbody=x", MSG.pr],
  ["gh api repos/o/r/pulls/5 --field=body=x", MSG.pr],
  ["gh api repos/o/r/pulls/5 --field body=x", MSG.pr],
  ["gh api repos/o/r/pulls/5 --raw-field=body=x", MSG.pr],
  ["gh api repos/o/r/pulls/5 -F body=x", MSG.pr],
  ["gh api repos/o/r/pulls/5 -Fbody=@body.md", MSG.pr],
  ["gh api repos/o/r/pulls/5 --input body.json", MSG.pr],
  ["gh api repos/o/r/pulls/5 --input=body.json", MSG.pr],
  ["gh api repos/o/r/pulls/5?x=1 -f body=y", MSG.pr],
  ["gh api /repos/o/r/pulls/5/ -f body=y", MSG.pr],
  ["gh api https://api.github.com/repos/o/r/pulls/5 -X PATCH", MSG.pr],
  ["gh api repos/o/r/issues/5 -X PATCH -f body=y", MSG.pr],
  ["gh api repos/o/r/issues/5 -fbody=y", MSG.pr],
  ["gh api graphql -f query='mutation { updatePullRequest(input: {}) { clientMutationId } }'", MSG.pr],
  ["gh api graphql -f query='mutation { createPullRequest(input: {}) { clientMutationId } }'", MSG.pr],
  ["gh api graphql -fquery=updatePullRequest", MSG.pr],
  ["gh api repos/helgeu/homebrew-tap-evil/pulls -f title=x", MSG.pr],
  ["gh api repos/xhelgeu/homebrew-tap/pulls -f title=x", MSG.pr],
  ["gh api repos/helgeu/homebrew-tapx/pulls/1 -XPATCH -fbody=y", MSG.pr],
  ["gh api repos/Helgeu/Homebrew-Tap/pulls -f title=x", MSG.pr],
  ["gh api repos/{owner}/{repo}/pulls -f title=x", MSG.pr],
  ["gh api pulls/5 -fbody=y", MSG.pr],
  ["bash scripts/release.sh --dry-run", MSG.identity],
  ["sh ./scripts/release.sh --dry-run", MSG.identity],
  ["bash -x scripts/release.sh --version 1.2.3 --dry-run", MSG.identity],
  ["sudo bash scripts/release.sh --dry-run", MSG.identity],
  ["bash scripts/release.sh --dry-run 2>&1 | ./evil/scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | ./evil/scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | /tmp/x/scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | /Users/me/git/other/scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | /Users/me/git/minimalttab-evil/scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | /Users/me/git/minimalttab/../x/scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | /Users/me/git/minimalttab/.worktrees/a/b/scripts/redact.sh", MSG.identity],
  ["codesign -dvv build/x.app 2>&1 | /Users/me/git/minimalttab/x/scripts/redact.sh", MSG.identity],
  ["gh pr create --title x", MSG.pr],
  ["gh pr create --title x --body-file body.md", MSG.pr],
  ["gh pr create --fill", MSG.pr],
  ["gh -R o/r pr create --title x --body y", MSG.pr],
  ["gh pr create -R o/r --title x", MSG.pr],
  ["cat <<'EOF' | gh pr create --body-file -\nfix & yes\nrun $(yes)\nEOF", MSG.pr],
  ['gh pr create --title x --body "$(cat <<\'EOF\'\nbody & yes\nEOF\n)"', MSG.pr],
  ["bash -c 'gh pr create --title x'", MSG.pr],
  ["gh pr edit 5 --body-file body.md", MSG.pr],
  ["gh pr edit 5 --body x", MSG.pr],
  ["gh pr edit 5 --body=x", MSG.pr],
  ["gh pr edit 5 --body-file=body.md", MSG.pr],
  ["gh pr edit 5 -b x", MSG.pr],
  ["gh pr edit 5 -F body.md", MSG.pr],
  ["gh pr edit 5 -xb y", MSG.pr],
  ["gh pr edit 5 --title x -F body.md", MSG.pr],
  ["gh api repos/o/r/pulls -f title=x -f body=y -f head=h -f base=main", MSG.pr],
  ["gh api -X PATCH repos/o/r/pulls/5 -f body=y", MSG.pr],
  ["gh api repos/o/r/pulls/5 --method PATCH --field body=y", MSG.pr],
  ["gh pr merge 1 -R", MSG.merge],
  ["gh pr -R o/r merge 1 --match-head-commit abc123", MSG.merge],
  ["gh pr merge 1 -R helgeu/homebrew-tap --squash", MSG.tapMerge],
  ["gh pr merge 1 -R helgeu/homebrew-tap --match-head-commit", MSG.tapMerge],
  ["gh pr merge 1 -R helgeu/homebrew-tap --match-head-commit=", MSG.tapMerge],
  ["gh pr merge 1 -R helgeu/homebrew-tap --match-head-commit ''", MSG.tapMerge],
  ["gh pr merge 1 -R helgeu/homebrew-tap --match-head-commit --squash", MSG.tapMerge],
  ["gh pr merge 1 -R helgeu/homebrew-tap --match-head-commits=abc123", MSG.tapMerge],
  ["gh -R o/r pr merge 1 --match-head-commit abc123", MSG.merge],
  ["gh --repo o/r pr merge 1 --match-head-commit abc123", MSG.merge],
  ["gh --repo=o/r pr merge 1", MSG.merge],
  ["gh -R helgeu/minimalttab pr merge 1 --match-head-commit abc", MSG.merge],
  ["gh -R helgeu/homebrew-tap pr merge 1 -R o/r --match-head-commit abc", MSG.merge],
  ["gh -R o/r pr -R helgeu/homebrew-tap merge 1 --match-head-commit abc", MSG.merge],
  ["gh -R helgeu/homebrew-tap pr merge 1 --squash", MSG.tapMerge],
  ["gh pr merge https://github.com/helgeu/minimalttab/pull/1 -R helgeu/homebrew-tap --match-head-commit abc", MSG.tapOperand],
  ["gh pr merge github.com/helgeu/minimalttab/pull/1 -R helgeu/homebrew-tap --match-head-commit abc", MSG.tapOperand],
  ["gh pr merge helgeu/minimalttab#1 -R helgeu/homebrew-tap --match-head-commit abc", MSG.tapOperand],
  ["gh pr merge o:feat -R helgeu/homebrew-tap --match-head-commit abc", MSG.tapOperand],
  ["gh pr merge 1 2 -R helgeu/homebrew-tap --match-head-commit abc", MSG.tapOperand],
  ["gh pr merge -R helgeu/homebrew-tap --match-head-commit abc https://github.com/o/r/pull/1", MSG.tapOperand],
  ["gh api repos/helgeu/homebrew-tap/pulls/1/merge -X PUT", MSG.merge],
  ["gh api repos/helgeu/homebrew-tap/pulls/1/merge -X PUT -f sha=abc123", MSG.merge],
  ["git push --force origin feat/x", MSG.push],
  ["git push -f origin feat/x", MSG.push],
  ["git push --force-with-lease origin feat/x", MSG.push],
  ["git push origin main", MSG.push],
  ["git push origin +main", MSG.push],
  ["git push origin HEAD:main", MSG.push],
  ["git push origin HEAD:refs/heads/main", MSG.push],
  ["git push origin feat/x +feat/x:main", MSG.push],
  ["git commit --no-verify -m x", MSG.verify],
  ["git push --no-verify origin feat/x", MSG.verify],
  ["git commit -n -m x", MSG.verify],
  ["git commit -nm x", MSG.verify],
  ["git commit -anm x", MSG.verify],
  ["yes > /dev/null", MSG.load],
  ["for i in 1 2 3; do yes > /dev/null & done", MSG.background],
  ["yes | head -1", MSG.load],
  ["for i in 1 2; do yes; done", MSG.load],
  ["/usr/bin/yes", MSG.load],
  ["nohup yes", MSG.load],
  ["while true; do :; done", MSG.load],
  ["while :; do sleep 1; done", MSG.load],
  ["until false; do x; done", MSG.load],
  ["stress --cpu 4", MSG.load],
  ["stress-ng --cpu 8", MSG.load],
  ["sleep 100 &", MSG.background],
  ["scripts/load.sh 2 5 &", MSG.background],
  ["sleep 5 & echo done", MSG.background],
  ["sh -c 'yes > /dev/null'", MSG.load],
  ['bash -c "yes | head -1"', MSG.load],
  ["bash -lc 'pkill foo'", MSG.kill],
  ["sh -c 'sleep 1 &'", MSG.background],
  ["eval yes", MSG.load],
  ["echo $(yes)", MSG.load],
  ["echo `yes`", MSG.load],
  ["(yes)", MSG.load],
  ["(yes > /dev/null)", MSG.load],
  ["{ yes; }", MSG.load],
  ["timeout 5 yes", MSG.load],
  ["timeout -s KILL 5 yes", MSG.load],
  ["nice yes", MSG.load],
  ["nice -n 10 yes", MSG.load],
  ["watch yes", MSG.load],
  ["watch -n 1 yes", MSG.load],
  ["while [ 1 ]; do x; done", MSG.load],
  ["while [ true ]; do x; done", MSG.load],
  ["while [[ 1 ]]; do x; done", MSG.load],
  ["cat <<EOF\nhello\nEOF\nyes", MSG.load],
  ["cat <<'EOF' > out.txt\nyes\nEOF\npkill foo", MSG.kill],
  ["echo $((1<<2))\nyes", MSG.load],
  ["echo $(( $(yes) ))", MSG.load],
  ["echo $(( `yes` ))", MSG.load],
  ["echo $((echo hi) ; yes)", MSG.load],
]

const allowed = [
  "scripts/load.sh 2 5",
  "./scripts/load.sh 8 60",
  "echo yes",
  "for f in a b; do echo $f; done",
  "echo 'while true; do yes; done'",
  "bd close x --yes",
  "brew install foo --yes",
  "cmd 2>&1 | tail -3",
  "cmd &> /dev/null",
  "a && b",
  "a || b",
  "rg yes docs",
  "git commit -m 'stress yes &'",
  "ls",
  "pkill_not_a_command=1 echo hi",
  "echo pkill",
  "git commit -m 'do not pkill with --no-verify'",
  "find . -name '*.swift'",
  "find .worktrees/guards -name x",
  "find /Users/me/git/minimalttab/docs -name x",
  "find /private/var/folders/ab/cd/T/x -type f",
  "rg foo",
  "rg -g '*.swift' foo Sources",
  "rg '/api/' docs",
  "rg -n foo /Users/me/git/minimalttab",
  "grep -rn foo minimalttab",
  "du -sh build",
  "echo hi > out.txt",
  "echo hi > $TMPDIR/x",
  "echo hi > /private/var/folders/ab/cd/T/x",
  "cat /tmp/x",
  "cp /tmp/a.txt .",
  "echo hi 2>&1 | tail -1",
  "git worktree list",
  "git worktree remove x",
  "scripts/worktree.sh guards build/x",
  "scripts/merge.sh 12 --dry-run",
  "gh pr merge 1 -R helgeu/homebrew-tap --squash --match-head-commit abc123",
  "gh pr merge 1 -R helgeu/homebrew-tap --squash --match-head-commit=abc123",
  "gh pr merge 1 --repo helgeu/homebrew-tap --squash --match-head-commit abc123",
  "gh pr merge 1 --repo=helgeu/homebrew-tap --squash --match-head-commit abc123",
  "gh pr merge 1 -Rhelgeu/homebrew-tap --match-head-commit abc123",
  "gh pr merge 1 --match-head-commit abc123 -R helgeu/homebrew-tap",
  "gh pr merge 1 -R helgeu/homebrew-tap -R helgeu/homebrew-tap --match-head-commit abc123",
  "gh pr -R helgeu/homebrew-tap merge 1 --match-head-commit abc123",
  "gh -R helgeu/homebrew-tap pr merge 1 --squash --match-head-commit abc",
  "gh --repo helgeu/homebrew-tap pr merge 1 --squash --match-head-commit abc",
  "gh --repo=helgeu/homebrew-tap pr merge 1 --match-head-commit abc",
  "gh pr merge feat/x -R helgeu/homebrew-tap --match-head-commit abc",
  "gh pr merge -R helgeu/homebrew-tap --squash --match-head-commit abc",
  "gh pr merge 1 -R helgeu/homebrew-tap --squash --subject 'x y' --body 'a b' --match-head-commit abc",
  "gh pr view 12",
  "scripts/pr.sh create --title x --body-file body.md",
  "gh pr edit 5 -lbug",
  "gh pr edit 5 -R helgeu/homebrew-tap -bfoo",
  "gh api repos/o/r/pulls/5 -X GET",
  "gh api repos/o/r/pulls/5 --method=get -f state=open",
  "gh api repos/o/r/pulls/5 -XGET",
  "gh api repos/o/r/pulls -q '.[].number'",
  "gh api repos/o/r/issues/5 --jq .body",
  "gh api repos/o/r/issues -f title=x",
  "gh api graphql -f query='query { viewer { login } }'",
  "gh api repos/helgeu/homebrew-tap/pulls/1 -XPATCH -fbody=y",
  "gh api repos/helgeu/homebrew-tap/pulls --method=POST -ftitle=x",
  "bash scripts/release.sh --dry-run 2>&1 | scripts/redact.sh",
  "bash scripts/tests/pr.test.sh",
  "bash scripts/release.sh --version 1.2.3",
  "codesign -dvv build/x.app 2>&1 | /Users/me/git/minimalttab/.worktrees/a/scripts/redact.sh",
  "codesign -dvv build/x.app 2>&1 | /Users/me/git/minimalttab/.worktrees/a/scripts/scan-log.sh -",
  "codesign -dvv build/x.app 2>&1 | scripts/redact.sh",
  "codesign -d --entitlements - build/x.app 2>&1 | scripts/redact.sh | grep -c Authority",
  "codesign -dvv build/x.app 2>&1 | ./scripts/redact.sh",
  "codesign -dvv build/x.app 2>&1 | /Users/me/git/minimalttab/scripts/redact.sh",
  "sudo codesign --display build/x.app 2>&1 | scripts/redact.sh",
  "security find-identity -v -p codesigning | scripts/redact.sh",
  "security find-identity -v | scripts/scan-log.sh -",
  "scripts/release.sh --dry-run 2>&1 | scripts/redact.sh",
  "gh run view 123 --log | scripts/scan-log.sh -",
  "gh run view 123 --log-failed | scripts/redact.sh | tail -n 20",
  "gh api repos/o/r/actions/runs/123/logs | scripts/scan-log.sh -",
  "gh run view 123",
  "gh run view 123 --json conclusion",
  "gh run list --limit 5",
  "gh api repos/o/r/actions/runs/123",
  "codesign -vvv --deep --strict build/x.app",
  "codesign -s ident --timestamp x.dmg",
  "codesign --force --options runtime --sign ident fw",
  "security find-certificate -a",
  "security list-keychains",
  "scripts/release.sh --version 1.2.3",
  "scripts/release.sh --help",
  "echo codesign -dvv",
  "git log --grep='security find-identity'",
  "scripts/pr.sh edit 5 --body-file body.md",
  "gh pr edit 5 --title 'build: x'",
  "gh pr edit 5 --add-label bug",
  "gh pr edit 5 -t 'build: x'",
  "gh pr create -R helgeu/homebrew-tap --title x --body y",
  "gh pr edit 5 -R helgeu/homebrew-tap --body y",
  "gh api repos/helgeu/homebrew-tap/pulls -f title=x -f body=y",
  "gh api repos/o/r/pulls",
  "gh api repos/o/r/pulls/5 --jq .body",
  "gh pr list --json number",
  "gh api repos/o/r/pulls/12",
  "gh api repos/o/r/pulls/1 --jq .mergeable",
  "gh api repos/o/r/pulls/1 --jq .merged_at",
  "gh api repos/o/r/commits/abc --jq .commit.message",
  "gh api repos/o/r/branches/merge-fix",
  "gh api repos/o/r/pulls/1/merge_commit",
  "git push -u origin feat/x",
  "git push origin fix/main-menu",
  "git push origin HEAD:feat/main-thing",
  "git push --dry-run origin feat/x",
  "git push origin feat/maintenance",
  "git commit -m 'fix: x'",
  "git commit -am 'fix: x'",
  "git status && git log -n 5",
  "git -C repo log -n 3",
  "git fetch origin",
  "echo --yes 2>&1",
  "bd create x -d 'a & b yes'",
  'git commit -m "feat: yes & no `code`"',
  "sh -c 'echo yes'",
  'bash -c "echo hi && ls"',
  "timeout 5 sleep 1",
  "nice -n 5 make",
  "while [ -f x ]; do sleep 1; done",
  "cat <<EOF\nyes\n& pkill foo\nwhile true\nEOF",
  "cat <<-EOF\n\tyes\n\tEOF\nls",
  "git log -n 1 <<< yes",
  "echo $((1<<2))",
  "echo $((3 & 1))",
]

for (const [command, message] of blocked) {
  test(`blocks: ${command}`, () => assert.equal(checkShell(command, roots), message))
}

for (const command of allowed) {
  test(`allows: ${command}`, () => assert.equal(checkShell(command, roots), null))
}

test("write tools refuse /tmp paths", () => {
  assert.equal(check("write", { filePath: "/tmp/x.txt", content: "a" }, roots), MSG.tmp)
  assert.equal(check("edit", { filePath: "/private/tmp/x.txt" }, roots), MSG.tmp)
})

test("write tools allow other paths and /tmp in content", () => {
  assert.equal(check("write", { filePath: "docs/x.md", content: "/tmp/x" }, roots), null)
  assert.equal(check("edit", { filePath: "/private/var/folders/ab/cd/T/x" }, roots), null)
  assert.equal(check("read", { filePath: "/tmp/x" }, roots), null)
})

test("shell tool routes through the shell check", () => {
  assert.equal(check("shell", { command: "pkill x" }, roots), MSG.kill)
  assert.equal(check("shell", { command: "ls" }, roots), null)
})

test("session start text", () => {
  assert.equal(sessionStartText({ behind: 0, ready: [] }), "")
  assert.equal(
    sessionStartText({ behind: 3, ready: ["a", "b"] }),
    "Main checkout is 3 commits behind origin/main. Run git pull --ff-only.\nbd ready:\na\nb",
  )
  assert.equal(sessionStartText({ behind: 0, ready: ["1", "2", "3", "4", "5", "6"] }).split("\n").length, 5)
})

test("load and background messages name scripts/load.sh", () => {
  assert.match(MSG.load, /scripts\/load\.sh/)
  assert.match(MSG.background, /scripts\/load\.sh/)
  assert.doesNotMatch(MSG.background, /\bnot\b/i)
})

const main = "/Users/me/git/minimalttab"
const guard = { home: "/Users/me", main, tmp: "/private/var/folders/ab/cd/T", cwd: main }
const wtGuard = { ...guard, cwd: main + "/.worktrees/feat-x" }

const mainBlocked = [
  "echo hi > docs/x.md",
  "echo hi >> /Users/me/git/minimalttab/scripts/x.sh",
  "echo hi | tee README.md",
  "cp /tmp/a.txt scripts/a.sh",
  "cp .worktrees/x/a docs/a",
  "mv a.txt docs/a.txt",
  "rm -f scripts/x.sh",
  "sed -i '' s/a/b/ README.md",
  "sed -i.bak s/a/b/ README.md",
  "sh -c 'echo hi > docs/x.md'",
  "cd docs && echo hi > x.md",
  "cat <<EOF > docs/x.md\nhi\nEOF",
  "cd $TMPDIR/x && cd /Users/me/git/minimalttab && echo a > f",
  "cd $HOME && echo a > /Users/me/git/minimalttab/f",
  "cd $HOME/git/minimalttab && echo x > scripts/a.sh",
  "cd ${HOME}/git/minimalttab && echo x > scripts/a.sh",
  "cd ~/git/minimalttab && rm AGENTS.md",
  "cd $(git rev-parse --show-toplevel) && echo x > AGENTS.md",
  "cd - && echo x > AGENTS.md",
  "cd && cd git/minimalttab && echo x > AGENTS.md",
  "cd `pwd` && echo a > f",
  "cd $OTHER && echo a > f",
]

const mainAllowed = [
  "echo hi > .worktrees/feat-x/docs/x.md",
  "echo hi > /Users/me/git/minimalttab/.worktrees/feat-x/x",
  "echo hi > $TMPDIR/x",
  "echo hi > ${TMPDIR}/x",
  "echo hi > /private/var/folders/ab/cd/T/x",
  "echo hi > /var/folders/ab/cd/T/x",
  "cp docs/a.md /private/var/folders/ab/cd/T/",
  "cp docs/a.md .worktrees/feat-x/docs/",
  "rm -rf .worktrees/feat-x/build",
  "sed -i '' s/a/b/ .worktrees/feat-x/README.md",
  "sed s/a/b/ README.md",
  "cat README.md > /dev/null",
  "echo hi > /Users/me/other/x",
  "cd .worktrees/feat-x && echo hi > x.md",
  "scripts/merge.sh 12 --head abc",
  "scripts/close.sh mtt-zp3.1",
  "git -C /Users/me/git/minimalttab pull --ff-only",
  "ls docs",
  'cd "$TMPDIR/x" && git init && echo a > f',
  "cd ${TMPDIR}/x && git init -q && echo a > f && git add f",
  "mkdir -p $TMPDIR/x && cd $TMPDIR/x && echo a > f",
  "cd $TMPDIR && echo a > f",
  "cd ~ && echo a > f",
  'cd "$HOME/x" && echo a > f',
  "cd && echo a > f",
  "cd $(mktemp -d) && echo a > $TMPDIR/f",
  "cd /private/var/folders/ab/cd/T/x && echo a > f",
  "cd /var/folders/ab/cd/T/x && echo a > f",
  'cat > "$TMPDIR/f.sh" <<EOF\necho a\nEOF\nbash "$TMPDIR/f.sh"',
  'cat > "${TMPDIR}/f.sh" <<\'EOF\'\necho a\nEOF',
  "cd /Users/me/git/minimalttab && git status 2>&1 | head",
  "cd /Users/me/git/minimalttab && git log > $TMPDIR/l",
  "cd /Users/me/git/minimalttab && sed -n 1p README.md > $TMPDIR/o",
  'sh -c \'cd "$TMPDIR/x" && echo a > f\'',
]

for (const command of mainBlocked) {
  test(`main checkout blocks: ${command}`, () =>
    assert.ok([MSG.mainEdit(main), MSG.unknownCwd].includes(checkShell(command, roots, guard))))
}

for (const command of mainAllowed) {
  test(`main checkout allows: ${command}`, () => assert.equal(checkShell(command, roots, guard), null))
}

test("an unresolvable cd refuses relative writes", () => {
  assert.equal(checkShell("cd $(mktemp -d) && git init && echo a > f", roots, guard), MSG.unknownCwd)
  assert.equal(checkShell("cd $(mktemp -d) && git init", roots, guard), null)
})

test("main checkout rules are off without a guard", () => {
  assert.equal(checkShell("echo hi > docs/x.md", roots), null)
  assert.equal(check("write", { filePath: "docs/x.md" }, roots), null)
})

test("a worktree session may write relative paths", () => {
  assert.equal(checkShell("echo hi > docs/x.md", roots, wtGuard), null)
  assert.equal(check("edit", { filePath: "docs/x.md" }, roots, wtGuard), null)
  assert.equal(check("edit", { filePath: main + "/docs/x.md" }, roots, wtGuard), MSG.mainEdit(main))
})

test("write tools refuse the main checkout and name the worktree", () => {
  assert.equal(check("write", { filePath: main + "/docs/x.md", content: "a" }, roots, guard), MSG.mainEdit(main))
  assert.equal(check("edit", { filePath: "scripts/x.sh" }, roots, guard), MSG.mainEdit(main))
  assert.match(MSG.mainEdit(main), /\.worktrees\/<name>/)
  assert.match(MSG.mainEdit(main), /scripts\/worktree\.sh/)
})

test("write tools allow worktrees, $TMPDIR and reads", () => {
  assert.equal(check("write", { filePath: main + "/.worktrees/feat-x/a.md" }, roots, guard), null)
  assert.equal(check("edit", { filePath: "/private/var/folders/ab/cd/T/x" }, roots, guard), null)
  assert.equal(check("read", { filePath: main + "/docs/x.md" }, roots, guard), null)
})

test("a /var/folders TMPDIR is allowed like /private/var/folders", () => {
  const varGuard = { ...guard, tmp: "/var/folders/ab/cd/T" }
  for (const c of ['cd "$TMPDIR/x" && echo a > f', "echo a > /private/var/folders/ab/cd/T/x", "cd /private/var/folders/ab/cd/T/x && echo a > f"])
    assert.equal(checkShell(c, roots, varGuard), null)
})

test("the redactor path is matched against the repo root as text, not as a pattern", () => {
  const dotRoots = ["/Users/me/git/min.malttab", "/private/var/folders/ab/cd/T"]
  const cmd = (dir) => `codesign -dvv x.app 2>&1 | ${dir}/scripts/redact.sh`
  assert.equal(checkShell(cmd("/Users/me/git/min.malttab"), dotRoots), null)
  assert.equal(checkShell(cmd("/Users/me/git/minXmalttab"), dotRoots), MSG.identity)
})

test("the redactor may be in the main checkout or a worktree of it for a guarded session", () => {
  const worktree = { home: "/Users/me", main, tmp: "/private/var/folders/ab/cd/T", cwd: main + "/.worktrees/feat-x" }
  const cmd = (dir) => `codesign -dvv x.app 2>&1 | ${dir}/scripts/redact.sh`
  assert.equal(checkShell(cmd(main), [worktree.cwd], worktree), null)
  assert.equal(checkShell(cmd(worktree.cwd), [worktree.cwd], worktree), null)
  assert.equal(checkShell(cmd("/Users/me/git/other"), [worktree.cwd], worktree), MSG.identity)
})
