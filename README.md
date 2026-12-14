# Tidepool

A small macOS app that shows what is taking up space, and clears developer caches with care. Built with SwiftUI. Updates use [Sparkle](https://sparkle-project.org).

> Early version (0.1). Read [what it removes](docs/safety.md) before you clean anything.

## Screens

| Screen | What it does |
|---|---|
| **Clean** | Finds rebuildable caches, installers and the Trash. You review and confirm before anything is removed. |
| **Explore** | Shows what takes space, with a map, search and labels. Click an item for details, and move items in your home folder to the Trash. |
| **Apps** | Lists installed apps and uninstalls one together with its leftover files. |
| **Trash** | Shows the Trash, puts back what Tidepool moved there, and empties it. |
| **Status** | CPU, memory, disk, battery, network and the busiest processes. |

## Download

Get the `.dmg` from the [latest release](https://github.com/kangfarih/tidepool/releases/latest), open it and drag Tidepool onto Applications.

The app is not notarized by Apple, so macOS blocks it the first time. Try to open it, then go to System Settings → Privacy & Security and press **Open Anyway**. If you would rather not, build it from source.

## Requirements

- macOS 15 or later
- Xcode 26 or a Swift 6.2 toolchain, to build

It has been run on macOS 15.7 on Apple silicon only.

## Build and run

```bash
bash scripts/bundle.sh
```

```bash
open build/Tidepool.app
```

The app is signed ad hoc, so macOS asks for folder access again after each rebuild. To keep the access, sign with your own identity: `SIGN_ID="Apple Development: …" bash scripts/bundle.sh`.

## Docs

- [Using Tidepool](docs/usage.md)
- [What it removes, and what it never does](docs/safety.md)
- [Development](docs/development.md)

## Contributing

Tidepool is open source. Issues and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[GPL-3.0](LICENSE). Some cleanup locations and safety rules are adapted from [Mole](https://github.com/tw93/mole) by tw93 and contributors, also GPL-3.0. Tidepool is a separate project, not affiliated with or endorsed by Mole. Versions up to 0.2.x were released under the MIT license.
