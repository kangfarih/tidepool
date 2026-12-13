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
| `--apps` | Apps and their leftovers |
| `--status` | One system reading |

Debug builds also have `--replace-check`, which really removes files. It only runs when `HOME` is a throwaway folder whose name starts with `.tidepool-check`.

The icon is drawn by `scripts/icon.swift`.

## Adding a cleanup item

Add a row to `Catalog.swift`. Add only folders that the owning tool rebuilds or downloads again, and name the app or process that must not be running.
