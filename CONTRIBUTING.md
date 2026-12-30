# Contributing to MinimAltTab

## Build from source

You need macOS 14 or later, Xcode, `xcodegen`, `gitleaks`, and `shellcheck`.

```bash
scripts/install-hooks.sh
cp Local.xcconfig.example Local.xcconfig   # then set your DEVELOPMENT_TEAM
scripts/run.sh
```

Sign with an Apple Development certificate. The permission is tied to the code
signature. An unsigned build loses it after each rebuild.

## Checks

Run `scripts/check.sh` before every commit and push. It runs the same steps as CI.
See `scripts/README.md` for all scripts.

## Clean-room rule

All code, structure, and assets are original work. Sources: Apple documentation and
this repo. One declared exception: the Sparkle 2 update framework (third-party, MIT).
Write our own code from its API reference and copy no Sparkle sample code.

## Project docs

- [`docs/PLAN.md`](docs/PLAN.md): spec and decisions.
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md): modules and code style.
- [`docs/GOTCHAS.md`](docs/GOTCHAS.md): known traps.
- [`docs/TESTING.md`](docs/TESTING.md): tests and e2e.
- [`docs/OBSERVABILITY.md`](docs/OBSERVABILITY.md): logs and signposts.
- [`AGENTS.md`](AGENTS.md): rules for AI agents.

## License

MIT. See `LICENSE`.
