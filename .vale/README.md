# Vale docs style

`scripts/docs-check.sh` uses this folder. See `docs/TESTING.md`, "Docs check".

- Package: Microsoft Writing Style Guide for Vale, release `v0.17.0`.
- Source: `https://github.com/vale-cli/Microsoft/releases/download/v0.17.0/Microsoft.zip`.
- Zip sha256: `866e58978211532bcdab1ac940dc06c9e98c0ef707d79a7cb3b94b262435cce0`.
- Vendored: the rules that are on (see the table), `LICENSE` and `meta.json`. Nobody edits the rule files.
- `SHA256SUMS` holds the checksum of each vendored file. `scripts/tests/docs-check.test.sh` verifies it.
- `vale.ini` sets the levels and the sentence length limit. Rule files stay unchanged.

To update: download the new zip, record its checksum here,
copy the four rules, refresh `SHA256SUMS` and this file, and run the calibration again.

## Rules

`styles/Microsoft/` holds only the rules that are on. `vale.ini` sets them all to `warning`
and the sentence limit to 25 words. The owner rule (ASD-STE100) wins when a rule disagrees with it.

| Rule | Decision | Reason |
|---|---|---|
| Passive | on | Active voice names the actor. |
| SentenceLength | on, max 25 | STE: about 20 words for steps, 25 for descriptions. |
| Semicolon | on | One idea per sentence. |
| `We` | on | Name the actor. |
| FirstPerson | on | Same as `We`. |
| Wordiness | on | Short words. |
| Adverbs | on | Precise verbs. |
| Avoid | on | Microsoft word list for plain text. |
| Hyphens | on | Small fix, no conflict. |
| Jargon | on | Plain words. |
| Foreign | on | Write "for example", not "e.g.". |
| Plurals | on | Write the plural form. |
| Spacing | on | One space after a full stop. |
| Slashes | on | Write "or" or "and". |
| ExclamationPoints | on | Plain tone. |
| Uppercase | on | Use bold for emphasis. |
| Contractions | off | STE avoids contractions. |
| Quotes | off | American punctuation. The repo puts stops outside quotes. |
| SentenceCase, Headings, HeadingColons, HeadingPunctuation, HeadingAcronyms | off | Headings hold code terms. |
| Acronyms, AcronymArticles, AcronymPossessive, Vocab, Terms, TermsAsWritten, Discouraged, Militaristic | off | Microsoft product word lists. |
| AMPM, DateFormat, DateNumbers, DateOrder, Units, Ordinal, Percentages, NumberCommas, OxfordComma, SpelledNumbers, RangeTime, VersionRange, Negative | off | American or Microsoft style for numbers and dates. |
| Dashes, Ellipses, Suspended, Auto | off | Repo uses spaced dashes and "…" in menu titles. |
| GeneralURL, URLFormat, UIVerbs, AltText | off | Technical terms ("URL", "click") are correct here. |
| Accessibility, BiasFree, Gender, GenderBias, Color, QuestionMarks | off | Not about plain, short text. |
