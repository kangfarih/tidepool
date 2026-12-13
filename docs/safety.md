# What Tidepool removes

## Clean

Only the folders listed in [`Catalog.swift`](../Sources/TidepoolCore/Catalog.swift). It removes what is inside them, not the folders themselves.

| Group | Items |
|---|---|
| Developer | JetBrains indexes, Gradle, Playwright browsers (off by default), Cargo registry, pnpm, Xcode DerivedData, Homebrew, uv, npm, Yarn, pip, Go build, CocoaPods, SwiftPM, Pub |
| Apps | VS Code update leftovers, Chrome and Android Studio caches, Opera cache |
| Files | Installers (`dmg`, `pkg`, `xip`, `iso`) in Downloads and Desktop, and the Trash. Both off by default |
| Size only, never removed | Android SDK, Android emulators, iOS simulators, Maven repository |

- Caches go to the Trash unless you tick **Delete permanently**.
- Installers always go to the Trash.
- Emptying the Trash is permanent.
- For JetBrains, only index and temporary folders are removed. Local History is kept.

## Explore

Trash only, and only inside your home folder. Keychains, Mail, Messages, Photos, iCloud Drive, Preferences, Containers, `.ssh`, `.gnupg`, `.aws` and the top levels of `Library` are refused.

## Apps

Trash only. Apple's apps are not listed. Leftovers are matched by the exact bundle ID, never by app name.

## Log

Every removal and refusal is written to `~/Library/Logs/Tidepool/removals.log`.

## Known limits

- Detecting running tools is not complete. Quit your builds before cleaning.
- A drive mounted inside a scanned folder may be counted.
- A folder that is a link is refused, though the message may say it needs access.
- Uninstall checks only the app's main process, and may move a background helper's file while it is loaded.
- There are no automated tests. Removal has had little real-world use.
