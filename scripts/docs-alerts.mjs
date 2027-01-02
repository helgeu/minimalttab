// Keep only Vale alerts that sit on added lines of a git diff, and print them plainly.
// Usage: node scripts/docs-alerts.mjs <diff-file> <vale-json-file>
// The diff comes from `git diff -U0`. Exit 1 when an alert is left, else 0.
import { readFileSync, realpathSync } from "node:fs";
import { fileURLToPath } from "node:url";

const HINTS = {
  "Microsoft.Passive": "Use the active voice. Name who does the action.",
  "Microsoft.SentenceLength": "Split the sentence. One idea per sentence.",
  "Microsoft.Semicolon": "Replace the semicolon with a full stop.",
  "Microsoft.We": "Name the actor (the app, the script, the owner) instead of 'we'.",
  "Microsoft.FirstPerson": "Name the actor instead of using the first person.",
  "Microsoft.Wordiness": "Use the shorter word that the message names.",
  "Microsoft.Adverbs": "Delete the adverb. Use a precise verb instead.",
  "Microsoft.Avoid": "Use another word.",
  "Microsoft.Hyphens": "Delete the hyphen.",
  "Microsoft.Jargon": "Use the plain word that the message names.",
  "Microsoft.Foreign": "Write the English words that the message names.",
  "Microsoft.Plurals": "Write the plural form. Delete '(s)'.",
  "Microsoft.Spacing": "Use one space after a full stop.",
  "Microsoft.Slashes": "Write 'or' or 'and'.",
  "Microsoft.ExclamationPoints": "End the sentence with a full stop.",
  "Microsoft.Uppercase": "Write in normal case. Use bold for emphasis.",
};
const MESSAGES = {
  "Microsoft.SentenceLength": "The sentence has more than 25 words.",
};

// Returns Map<path, Set<line number>> of the lines a diff adds or changes.
export function addedLines(diff) {
  const result = new Map();
  let file = null;
  for (const line of diff.split("\n")) {
    if (line.startsWith("+++ ")) {
      const path = line.slice(4).replace(/^"|"$/g, "");
      file = path === "/dev/null" ? null : path.replace(/^b\//, "");
      if (file && !result.has(file)) result.set(file, new Set());
      continue;
    }
    const hunk = /^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@/.exec(line);
    if (hunk && file) {
      const start = Number(hunk[1]);
      const count = hunk[2] === undefined ? 1 : Number(hunk[2]);
      for (let i = 0; i < count; i++) result.get(file).add(start + i);
    }
  }
  return result;
}

// valeJson: Vale --output=JSON. Returns [{file, line, check, message, match}].
// added === null keeps every line (the --all mode).
export function filterAlerts(valeJson, added) {
  const out = [];
  const seen = new Set();
  for (const [file, alerts] of Object.entries(valeJson)) {
    const lines = added === null ? null : added.get(file);
    if (added !== null && !lines) continue;
    for (const a of alerts) {
      if (lines && !lines.has(a.Line)) continue;
      const key = `${file}:${a.Line}:${a.Check}`;
      if (seen.has(key)) continue;
      seen.add(key);
      out.push({ file, line: a.Line, check: a.Check, message: MESSAGES[a.Check] ?? a.Message, match: a.Match });
    }
  }
  return out.sort((x, y) => x.file.localeCompare(y.file) || x.line - y.line);
}

export function format(alert, sourceLine) {
  const hint = HINTS[alert.check] ?? "Rewrite the sentence in plain words.";
  const text = sourceLine.trim().slice(0, 140);
  return `${alert.file}:${alert.line}: [${alert.check}] ${alert.message}\n    text: ${text}\n    fix:  ${hint}`;
}

// Counts alerts per file and per rule, sorted by count (largest first, then by name).
export function summarize(alerts) {
  const count = (key) => {
    const m = new Map();
    for (const a of alerts) m.set(a[key], (m.get(a[key]) ?? 0) + 1);
    return [...m].sort((x, y) => y[1] - x[1] || x[0].localeCompare(y[0]));
  };
  return { total: alerts.length, byFile: count("file"), byRule: count("check") };
}

function main(mode, valePath) {
  const all = mode === "--all";
  const added = all ? null : addedLines(readFileSync(mode, "utf8"));
  const alerts = filterAlerts(JSON.parse(readFileSync(valePath, "utf8") || "{}"), added);
  const cache = new Map();
  const source = (f, n) => {
    if (!cache.has(f)) cache.set(f, readFileSync(f, "utf8").split("\n"));
    return cache.get(f)[n - 1] ?? "";
  };
  for (const a of alerts) console.log(format(a, source(a.file, a.line)));
  if (all) {
    const sum = summarize(alerts);
    console.log("\nAlerts per file:");
    for (const [k, n] of sum.byFile) console.log(`  ${String(n).padStart(5)}  ${k}`);
    console.log("Alerts per rule:");
    for (const [k, n] of sum.byRule) console.log(`  ${String(n).padStart(5)}  ${k}`);
    console.log(`Total: ${sum.total} alert(s)`);
    return sum.total > 0 ? 1 : 0;
  }
  if (alerts.length > 0) {
    console.log(`docs-check: ${alerts.length} alert(s) on added or changed lines. Fix the text; see docs/TESTING.md "Docs check".`);
    return 1;
  }
  return 0;
}

if (realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) {
  process.exit(main(process.argv[2], process.argv[3]));
}
