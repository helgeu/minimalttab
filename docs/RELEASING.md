# Release secrets

The release job (`.github/workflows/release.yml`) runs in the GitHub Environment
`release`. The Environment allows only `main`.

Why: the `Require main` step is a line in the workflow file. A branch with an
edited `release.yml` can remove it. An Environment that allows only `main` is
enforced by GitHub, outside the file. A job from any other branch cannot start,
so it cannot read the secrets in the Environment.

Where the secrets are now (owner decision 2027-01-01):

- Three secrets are in the Environment today: the certificate file, its
  password and the team identifier.
- The Apple ID and the notarization password are still repository secrets. The
  job reads them from there. Only a release run can prove this.
- The Sparkle key moves with the key rotation (a new key, a separate PR).

| Secret | What it is | Where now | Target |
|---|---|---|---|
| `MACOS_CERT_P12_BASE64` | certificate file | Environment `release` | Environment |
| `MACOS_CERT_P12_PASSWORD` | password of the certificate file | Environment `release` | Environment |
| `APPLE_TEAM_ID` | team identifier | Environment `release` | Environment |
| `APPLE_ID` | Apple ID | repository | Environment, after 0.3.0 |
| `NOTARY_APP_PASSWORD` | notarization password | repository | Environment, after 0.3.0 |
| `SPARKLE_ED_PRIVATE_KEY` | update signing key | repository | Environment, as a new key |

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
   gh secret list --env release        # three names
   ```
   Until the Apple ID, the notarization password and the Sparkle key move,
   `gh secret list` (repository) still shows those three names. This is right.
4. Run a non-publishing release run (bead `mtt-7tb`). It must be green.
5. Only after that green run, delete the old repository copies of the three
   Environment secrets:
   ```bash
   for n in MACOS_CERT_P12_BASE64 MACOS_CERT_P12_PASSWORD APPLE_TEAM_ID; do gh secret delete "$n"; done
   ```
   Do not delete `APPLE_ID`, `NOTARY_APP_PASSWORD` or `SPARKLE_ED_PRIVATE_KEY`.
   The job still needs them. Until step 5, a job from any branch can read the
   old copies.

A release run from a branch other than `main` now stops with "Branch is not
allowed to deploy to release". The `Require main` step stays as a second check.

## Move the Apple ID and notarization password later

Do this after version 0.3.0 is published. Create a new app-specific password
first (https://account.apple.com, Sign-In and Security). The old one is in the
notarytool keychain profile and GitHub never shows it. Then:

```bash
gh secret set APPLE_ID --env release
gh secret set NOTARY_APP_PASSWORD --env release
```

After a green non-publishing release run, delete the two repository copies
(`gh secret delete APPLE_ID`, `gh secret delete NOTARY_APP_PASSWORD`). Then
`gh secret list --env release` shows five names.

## Rotate the update key

Rule: the public key inside the app and the private key that signs the update
file must match. If they do not match, every installed app refuses every update.
So the PR with the new public key must merge BEFORE the release run that uses the
new private key. The old key stays in the keychain until the end.

The owner does these steps at the Mac. Agents run the script only with `--dry-run`.
Use a new account name, for example `ed25519-2027`. The script refuses `ed25519`
(the existing key).

1. Make the new key and set it as the secret in the Environment `release`:
   ```bash
   scripts/setup-update-key.sh --rotate ed25519-2027
   ```
   The keychain asks you to allow `generate_keys`. Allow it. The script prints
   the new public key.
2. Export a backup. Run the script again with `--backup` and a new file name:
   ```bash
   scripts/setup-update-key.sh --rotate ed25519-2027 --backup ~/new-update-key.txt
   ```
   Save the file in your password manager. Then delete it with `rm -P ~/new-update-key.txt`.
3. Put the printed public key into `project.yml` (`MTT_SU_PUBLIC_ED_KEY`, line about 101)
   and merge that PR BEFORE the release run.
4. Run a non-publishing release run. It must be green.
5. Only after the green run, and only when the backup of the new key is safe:
   1. Delete the old repository secret: `gh secret delete SPARKLE_ED_PRIVATE_KEY`
      (no `--env`). The Environment keeps the new one.
   2. Delete the old `ed25519` item in the keychain (Keychain Access, search `ed25519`).
      Export it first with `scripts/setup-update-key.sh --backup <new file>` if you
      still want a copy of the old key.
