import { test } from "node:test";
import assert from "node:assert/strict";
import { addedLines, filterAlerts, format } from "./docs-alerts.mjs";

const alert = (Line, Check = "Microsoft.Passive") => ({ Line, Check, Message: "m", Match: "x" });

test("added lines: one new line, a changed line, a range", () => {
  const diff = [
    "diff --git a/docs/a.md b/docs/a.md",
    "--- a/docs/a.md",
    "+++ b/docs/a.md",
    "@@ -3 +3 @@",
    "-old",
    "+new",
    "@@ -10,0 +11,2 @@",
    "+x",
    "+y",
  ].join("\n");
  assert.deepEqual([...addedLines(diff).get("docs/a.md")], [3, 11, 12]);
});

test("a pure deletion hunk adds no lines", () => {
  const diff = "+++ b/docs/a.md\n@@ -5,2 +4,0 @@\n-a\n-b\n";
  assert.equal(addedLines(diff).get("docs/a.md").size, 0);
});

test("a deleted file adds nothing", () => {
  const diff = "--- a/docs/gone.md\n+++ /dev/null\n@@ -1,2 +0,0 @@\n-a\n-b\n";
  assert.equal(addedLines(diff).size, 0);
});

test("a renamed file without edits has no hunks; with edits it uses the new name", () => {
  const plain = "diff --git a/docs/a.md b/docs/b.md\nsimilarity index 100%\nrename from docs/a.md\nrename to docs/b.md\n";
  assert.equal(addedLines(plain).size, 0);
  const edited = "--- a/docs/a.md\n+++ b/docs/b.md\n@@ -2 +2 @@\n-x\n+y\n";
  assert.deepEqual([...addedLines(edited).get("docs/b.md")], [2]);
});

test("no changed docs: empty diff, no alerts", () => {
  const added = addedLines("");
  assert.equal(added.size, 0);
  assert.deepEqual(filterAlerts({ "docs/a.md": [alert(1)] }, added), []);
});

test("filter keeps alerts on added lines and drops alerts on unchanged lines", () => {
  const added = addedLines("+++ b/docs/a.md\n@@ -3 +3 @@\n-o\n+n\n");
  const vale = { "docs/a.md": [alert(2), alert(3, "Microsoft.We"), alert(4)], "docs/other.md": [alert(3)] };
  const kept = filterAlerts(vale, added);
  assert.equal(kept.length, 1);
  assert.equal(kept[0].line, 3);
  assert.equal(kept[0].check, "Microsoft.We");
});

test("format names file, line, rule, text and a fix", () => {
  const text = format({ file: "docs/a.md", line: 3, check: "Microsoft.Semicolon", message: "Try to simplify this sentence." }, "  a; b  ");
  assert.match(text, /^docs\/a\.md:3: \[Microsoft\.Semicolon\]/);
  assert.match(text, /text: a; b/);
  assert.match(text, /fix:  Replace the semicolon/);
});

test("one alert per line and rule", () => {
  const added = addedLines("+++ b/docs/a.md\n@@ -3 +3 @@\n-o\n+n\n");
  const vale = { "docs/a.md": [alert(3), alert(3), alert(3, "Microsoft.We")] };
  assert.equal(filterAlerts(vale, added).length, 2);
});

test("the sentence length message names the real limit", () => {
  const added = addedLines("+++ b/docs/a.md\n@@ -3 +3 @@\n-o\n+n\n");
  const kept = filterAlerts({ "docs/a.md": [{ Line: 3, Check: "Microsoft.SentenceLength", Message: "< 30 words" }] }, added);
  assert.match(kept[0].message, /25 words/);
});

test("added === null keeps every line", () => {
  const kept = filterAlerts({ "docs/a.md": [alert(1), alert(9)] }, null);
  assert.equal(kept.length, 2);
});

test("summarize counts per file and per rule, largest first", async () => {
  const { summarize } = await import("./docs-alerts.mjs");
  const s = summarize([
    { file: "b.md", check: "X" }, { file: "a.md", check: "X" }, { file: "a.md", check: "Y" },
  ]);
  assert.equal(s.total, 3);
  assert.deepEqual(s.byFile, [["a.md", 2], ["b.md", 1]]);
  assert.deepEqual(s.byRule, [["X", 2], ["Y", 1]]);
});
