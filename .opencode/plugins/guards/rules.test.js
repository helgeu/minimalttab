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
  "gh pr view 12",
  "gh pr create --title x",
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
  "cat <<'EOF' | gh pr create --body-file -\nfix & yes\nrun $(yes)\nEOF",
  "cat <<-EOF\n\tyes\n\tEOF\nls",
  'gh pr create --title x --body "$(cat <<\'EOF\'\nbody & yes\nEOF\n)"',
  "git log -n 1 <<< yes",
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
