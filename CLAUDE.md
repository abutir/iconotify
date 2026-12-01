# Icon Notify (iconotify)

Swift/SwiftPM macOS app and CLI in one binary (macOS 13+, MIT, no third-party dependencies).

## Distribution

Users always install with one command that downloads a prebuilt GitHub release, never a build:

```sh
curl -fsSL https://raw.githubusercontent.com/abutir/iconotify/main/install.sh | bash
```

Keep it that way: the runtime must never need Xcode or the command line tools (only base macOS tools such as codesign, sips, iconutil). Docs and agent prompts (`AGENT_SETUP.md`, embedded in the binary) point at this one-liner.

## Commands

- `make build` / `make install` (CLI to `~/.local/bin`, app to `~/Applications/Icon Notify.app`)
- `make package`: universal release tarball and `.sha256` in `dist/`
- `./install.sh` from a clone builds from source; `--release` or `ICONOTIFY_PACKAGE=<path|url>` installs a package.

## Releasing

Bump `version` in `Sources/iconotify/MainApp.swift`, then `git tag vX.Y.Z && git push --tags`. `.github/workflows/release.yml` checks the tag, builds and publishes the release (versioned and stable-name `iconotify-macos.tar.gz`).

## Code style

- Methods and initializers have block bodies and an explicit `return`; no one-liner funcs. Properties may stay one-liners.
- `if`/`guard` bodies never on the condition's line; single-statement bodies without braces where the language allows. In bash no `if x; then y; fi` on one line and no `cond && action` logic.
- Private fields are `_camelCase`, used directly.
- Durations are milliseconds with an `Ms` suffix.
- Plain hyphens only, never em or en dashes.
- Paths under the user's home go through `Paths.home` (honours `$HOME`).

## Rules

- Never commit work material from the owner's employer (code, internal URLs, credentials, notes); this is a personal public repo.
- Commit identity is set in the repo-local git config; do not change it.
