# Release secrets

The release job (`.github/workflows/release.yml`) runs in the GitHub Environment
`release`. The Environment allows only `main`.

Why: the `Require main` step is a line in the workflow file. A branch with an
edited `release.yml` can remove it. An Environment that allows only `main` is
enforced by GitHub, outside the file. A job from any other branch cannot start,
so it cannot read the secrets in the Environment.

Where the secrets are (checked 2027-01-01, bead `mtt-fmm`):

- All six secrets are in the Environment `release`. The repository holds no
  secret.
- The Environment allows only the branch `main` and has no required reviewer.
- `release.yml` is the only workflow that reads secrets.
- `sparkle-watch.yml` (weekly Sparkle version check, `scripts/sparkle-watch.sh`) reads no secret. Its job has
  `contents: read` and `issues: write`, and nothing else.

| Secret | What it is | Where |
|---|---|---|
| `MACOS_CERT_P12_BASE64` | certificate file | Environment `release` |
| `MACOS_CERT_P12_PASSWORD` | password of the certificate file | Environment `release` |
| `APPLE_TEAM_ID` | team identifier | Environment `release` |
| `APPLE_ID` | Apple ID | Environment `release` |
| `NOTARY_APP_PASSWORD` | notarization password | Environment `release` |
| `SPARKLE_ED_PRIVATE_KEY` | update signing key | Environment `release` |

`scripts/setup-signing.sh` and `scripts/setup-update-key.sh` run
`gh secret set <name> --env release`. They check first that the Environment
exists, and stop before any change when it does not.

## Owner setup (once)

The owner does these steps. Agents do not change repository settings or secrets.
Do step 1 before the workflow change merges. A job that names an Environment
that does not exist makes GitHub create it with no branch limit.

1. Create the Environment and allow only `main` (skip what exists):
   ```bash
   gh api -X PUT repos/helgeu/minimalttab/environments/release --input - <<'JSON'
   {"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}
   JSON
   gh api -X POST repos/helgeu/minimalttab/environments/release/deployment-branch-policies -f name=main -f type=branch
   ```
2. Put the three certificate secrets into the Environment. GitHub never shows a
   secret value, so set them again. Use the method below. Do not use
   `setup-signing.sh` for this step.
   1. In Keychain Access, select the one `Developer ID Application` identity.
      Export only that item as a `.p12` file. Set a password. The release job
      rejects a `.p12` file with an empty password.
   2. Set the secrets:
      ```bash
      base64 -i cert.p12 | gh secret set MACOS_CERT_P12_BASE64 --env release
      gh secret set MACOS_CERT_P12_PASSWORD --env release
      gh secret set APPLE_TEAM_ID --env release
      ```
      `gh` asks for the password and the team identifier. It hides what you type.
   3. Delete `cert.p12`.

   **Warning:** `setup-signing.sh --skip-cert` and `setup-signing.sh --cer`
   export EVERY identity of the login keychain, not only one (the script warns
   in `confirm_export`). The "Reuse it?" prompt defaults to yes. Do not use these
   options for this step.
3. Check:
   ```bash
   gh api repos/helgeu/minimalttab/environments/release/deployment-branch-policies --jq '.branch_policies[].name'   # main
   gh secret list --env release        # six names
   gh secret list                      # no names
   ```
4. Done (2027-01-01, `mtt-7tb`): the non-publishing release run is green (run
   53143731481 on `main`).
5. Done (2027-01-01, `mtt-fmm`): the old repository copies of all six secrets
   are deleted. Until step 5, a job from any branch could read the old copies.

A release run from a branch other than `main` now stops with "Branch is not
allowed to deploy to release". The `Require main` step stays as a second check.

## Move the Apple ID and notarization password

Done (2027-01-01, `mtt-fmm`): `APPLE_ID` and `NOTARY_APP_PASSWORD` are in the
Environment `release`, and the repository copies are deleted. To set a new
app-specific password, create it first (https://account.apple.com, Sign-In and
Security). GitHub never shows the old one. Then:

```bash
gh secret set APPLE_ID --env release
gh secret set NOTARY_APP_PASSWORD --env release
```

## Rotate the update key

Rule: the public key inside the app and the key that signs the update file must
match. Sparkle's own rule (https://sparkle-project.org/documentation/, "Rotating
signing keys"): "if you both code-sign your application with Apple's Developer ID
program and include a public EdDSA key for signing your update archive, Sparkle
allows rotating keys by issuing a new update that changes either your Apple code
signing certificate or your EdDSA keys (but not both)". For an app with
`SUVerifyUpdateBeforeExtraction` (this app sets it), "changing your EdDSA keys can
only be done if the update archive is a notarized & stapled Developer ID signed
disk image (dmg)". So: keep the same Developer ID, ship the update as a notarized
and stapled dmg, and rotate before many installs exist.

The PR with the new public key must merge BEFORE the release run that signs with
the new private key. The old key stays in the keychain until the end.

The owner does these steps at the Mac. Agents run the script only with `--dry-run`.
Use a new account name, for example `minimalttab-release-2027` (letters, digits,
`.`, `_`, `-`; at most 64 characters). The script refuses `ed25519` in any letter
case: that is the existing key.

1. Make the new key and set it as the secret in the Environment `release`:
   ```bash
   scripts/setup-update-key.sh --rotate minimalttab-release-2027
   ```
   The keychain asks you to allow `generate_keys`. Allow it. The script prints
   the new public key. Run no release between this step and the merge of the
   public-key PR in step 3: the Environment secret is the release key
   as soon as this step runs, so a release would be signed with the new key while
   the app still holds the old public key.
2. Export a backup. Run the script again with `--backup` and a new file name:
   ```bash
   scripts/setup-update-key.sh --rotate minimalttab-release-2027 --backup ~/new-update-key.txt
   ```
   Save the file in your password manager. Then delete it with `rm -P ~/new-update-key.txt`.
3. Put the printed public key into `project.yml` (`MTT_SU_PUBLIC_ED_KEY`, line about 101)
   and merge that PR BEFORE the release run.
4. Run a non-publishing release run. It must be green.
5. Only after the green run, and only when the backup of the new key is safe:
   1. Nothing to delete in GitHub: the repository holds no secret. The
      Environment keeps the new key.
   2. Delete the old key in the keychain: in Keychain Access, find the item whose
      Account is exactly `ed25519`. Export it first with
      `scripts/setup-update-key.sh --backup <new file>` if you still want a copy of
      the old key.

## Tap merge checklist

The Homebrew cask PR lives in `helgeu/homebrew-tap`. `scripts/merge.sh` does not
serve that repo. The guard allows `gh pr merge` only for that repo and only with
`--match-head-commit`. Check each item, then merge:

1. The diff changes only `Casks/minimalttab.rb`.
2. `version` and `sha256` equal the release asset (the `.sha256` file of the release).
3. `auto_updates true` stays in the cask.
4. The audit check is green.
5. Merge, pinned to the head you checked:
   ```bash
   gh pr merge <n> -R helgeu/homebrew-tap --squash --match-head-commit <sha>
   ```
6. Verify the cask on the default branch (`master`): `version` and `sha256` are the new values.

## Check the release log for the signing identity

The Xcode environment dump once put the signing identity into the public log in a
shell-escaped form that the workflow masks did not match. Three checks now cover this:

1. `project.yml` script phases have `showEnvVars: false`
   (`scripts/tests/script-phases.test.sh`).
2. The `Scan the build log for the signing identity` step of `release.yml` runs
   `scripts/scan-log.sh --skip-masked` on the teed build output before the artifact
   upload. The raw build log on the runner holds the identity in every form that
   GitHub masks in the public log (`Signing Identity:` lines, `codesign --sign`). The
   step therefore replaces every value that `scripts/mask-identity.sh` registered with
   `::add-mask::` by `***` in a private copy (deleted on exit), as GitHub does, and
   counts only the forms that remain: a form the masks miss, such as a name part, a
   lower-case hash or the `Xcode environment dump marker`. A hit fails the run, so no
   artifact is uploaded. Read the labels of the counts to see which form the masks miss.
3. After each release run, scan the downloaded run log too. It is the log that
   everyone can read. Only counts are printed:
   ```bash
   gh run view <run-id> --log | scripts/scan-log.sh -
   ```
   Any count above 0 is an incident: follow `docs/ai/RETRO.md`. This scan has no
   `--skip-masked`: the public log already shows the masked values as `***`.
