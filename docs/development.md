# Development

## Layout

| Path | Contents |
|---|---|
| `Sources/TidepoolCore` | Scanning, removal rules and system readings. All deleting happens in `Remover.swift`. |
| `Sources/Tidepool` | SwiftUI app. `Theme.swift` and `Components.swift` hold the look. |
| `scripts/bundle.sh` | Builds and signs `build/Tidepool.app`. |

```bash
swift build -c release
```

## Read-only checks

These print results without removing anything. Run the built binary with:

| Option | Shows |
|---|---|
| `--preview` | What Clean would find |
| `--check-path <id> <path>` | Whether Clean may remove a path |
| `--check-trash <path>` | Whether Explore may move a path |
| `--tree <folder>` | Largest items in a folder |
| `--projects <folder>` | Build folders that would be offered |
| `--apps` | Apps and their leftovers |
| `--status` | One system reading |

Debug builds also have `--replace-check`, which really removes files. It only runs when `HOME` is a throwaway folder whose name starts with `.tidepool-check`.

The icon is drawn by `scripts/icon.swift`.

## Adding a cleanup item

Add a row to `Catalog.swift`. Add only folders that the owning tool rebuilds or downloads again, and name the app or process that must not be running.

## Releasing

Once only, create the signing key. It is stored in your Keychain:

```bash
.build/artifacts/sparkle/Sparkle/bin/generate_keys
```

Put the public key it prints into `Info.plist` as `SUPublicEDKey`. Keep a backup of the private key (`generate_keys -x <file>`, stored somewhere safe and never in the repository). Without it, installed copies can no longer be updated.

For each release:

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Info.plist`, then commit.
2. Run `scripts/release.sh <version>`.
3. Create the GitHub release `v<version>` and attach the `.dmg`, `.zip` and `appcast.xml` from `dist/`.

## Safety tests

```bash
swift test
```

They cover what may and may not be removed, inside throwaway folders named `~/.tidepool-check-*`. No test moves anything to your real Trash.
