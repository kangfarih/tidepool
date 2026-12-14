# What Tidepool removes

## Clean

Only the folders listed in [`Catalog.swift`](../Sources/TidepoolCore/Catalog.swift). It removes what is inside them, not the folders themselves.

| Group | Items |
|---|---|
| Developer | JetBrains indexes, Gradle, Playwright browsers (off by default), Cargo registry, pnpm, Xcode DerivedData, Homebrew, uv, npm, Yarn, pip, Go build, CocoaPods, SwiftPM, Pub |
| Developer, adapted from Mole | Corepack, node-gyp, Electron, web build tools, Python tools, Poetry, pyenv, Ruby, Composer, Docker buildx, Kubernetes, Bazel, Terraform, Zig, Prisma, Android build cache, Expo |
| Apps | VS Code update leftovers, Chrome and Android Studio caches, Opera cache, Postman, Insomnia, TablePlus, GitHub Desktop, MongoDB Compass |
| Logs, off by default | JetBrains, Google Cloud and Azure command logs |
| Files | Installers (`dmg`, `pkg`, `xip`, `iso`) in Downloads and Desktop, and the Trash. Both off by default |
| Size only, never removed | Android SDK, Android emulators, iOS simulators, Maven repository |

- Caches go to the Trash unless you tick **Delete permanently**.
- Installers always go to the Trash.
- Emptying the Trash is permanent.
- For JetBrains, only index and temporary folders are removed. Local History is kept.

## Projects

Nothing is searched until you add a folder. A build folder is offered only when its project file sits beside it (for example `package.json` for `node_modules`) and Git tracks nothing inside it. Nothing is ticked for you. They always go to the Trash, and a project is skipped when a program has a file open, or is working, anywhere in its repository or workspace. A `build` folder needs Gradle or Flutter output inside it, a Python environment needs a requirements or lock file beside it, and a folder with a Git checkout inside is left alone.

## Trash

**Empty Trash** asks first, then permanently deletes the items that were listed. **Put Back** only returns an item Tidepool moved itself, to its old folder, and only if nothing is there now.

## Explore

Before asking, Tidepool looks for an app that has the item open and warns you. You can still move it. A file that none of your apps has open right now gets no warning, even if an app depends on it. Files held by system services or other users cannot be seen.

Trash only, and only inside your home folder. Keychains, Mail, Messages, Photos, iCloud Drive, Preferences, Containers, `.ssh`, `.gnupg`, `.aws` and the top levels of `Library` are refused.

## Apps

Trash only. Apple's apps are not listed. Leftovers are matched by the exact bundle ID, never by app name.

## Checks before removing

- Anything replaced since the scan is skipped.
- A cache is skipped if its tool is running or one of its files is open, or if open files cannot be checked.
- An app cannot be uninstalled while it or a helper inside it is running. A login helper is unloaded first.
- Linked cache folders and mounted drives are left alone.

## Log

Every removal and refusal is written to `~/Library/Logs/Tidepool/removals.log`.

## Known limits

- A file opened in the instant between the check and the removal is not noticed.
- Only your own processes can be checked for open files.
- There are no automated tests. Removal has had little real-world use.

Explore measures an item again before asking: it refuses one that was replaced or removed since the scan, and says when its size changed. It checks once more right before moving it.
