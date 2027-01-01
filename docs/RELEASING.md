# Release secrets

The release job (`.github/workflows/release.yml`) runs in the GitHub Environment
`release`. The six signing and update secrets live in that Environment. They do
not live in the repository secrets.

Why: the `Require main` step is a line in the workflow file. A branch with an
edited `release.yml` can remove it. An Environment that allows only `main` is
enforced by GitHub, outside the file. A job from any other branch cannot start,
so it cannot read the secrets.

| Secret | Set by |
|---|---|
| `MACOS_CERT_P12_BASE64`, `MACOS_CERT_P12_PASSWORD`, `APPLE_TEAM_ID`, `APPLE_ID`, `NOTARY_APP_PASSWORD` | `scripts/setup-signing.sh` |
| `SPARKLE_ED_PRIVATE_KEY` | `scripts/setup-update-key.sh` |

Both scripts run `gh secret set <name> --env release`. They check first that
the Environment exists, and stop before any change when it does not.

## Owner setup (once)

The owner does these steps. Agents do not change repository settings or secrets.
Do step 1 before the workflow change merges. A job that names an Environment
that does not exist makes GitHub create it with no branch limit.

1. Create the Environment and allow only `main`:
   ```bash
   gh api -X PUT repos/helgeu/minimalttab/environments/release --input - <<'JSON'
   {"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}
   JSON
   gh api -X POST repos/helgeu/minimalttab/environments/release/deployment-branch-policies -f name=main -f type=branch
   ```
2. Put the secrets into the Environment. GitHub never shows a secret value, so
   run the scripts again. They reuse the certificate and the update key:
   ```bash
   scripts/setup-signing.sh --skip-cert
   scripts/setup-update-key.sh
   ```
   `setup-signing.sh` asks for the app-specific password again.
3. Delete the old repository secrets. Until you do, a job from any branch can
   still read them:
   ```bash
   for n in MACOS_CERT_P12_BASE64 MACOS_CERT_P12_PASSWORD APPLE_TEAM_ID APPLE_ID NOTARY_APP_PASSWORD SPARKLE_ED_PRIVATE_KEY; do gh secret delete "$n"; done
   ```
4. Check:
   ```bash
   gh api repos/helgeu/minimalttab/environments/release/deployment-branch-policies --jq '.branch_policies[].name'   # main
   gh secret list --env release        # the six names
   gh secret list                      # none of the six names
   ```

A release run from a branch other than `main` now stops with "Branch is not
allowed to deploy to release". The `Require main` step stays as a second check.
