# Tidepool Installer and Updates Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use checkbox syntax.

**Goal:** Install by dragging to Applications; check for updates and install them, automatically if the user chooses.

**Architecture:** A `.dmg` for first install, the zip for updates, and Sparkle 2 reading an `appcast.xml` attached to the latest GitHub release.

**Tech Stack:** Swift 6.2, SwiftPM, Sparkle 2 (the only third-party package), `hdiutil`, GitHub Releases.

**Spec:** this file. **Runs after** tasks 1–6 of `2026-12-14-tidepool-0.2-fixes.md`; its task 1 below replaces that plan's release step.

## Approaches

| Approach | Trade-off |
|---|---|
| **Sparkle 2** (picked) | Proven, verifies signatures, handles replace and relaunch. Adds one package |
| Own updater | No package, but we would write the security-critical parts ourselves |
| Check only, open the download page | Small and safe, but no auto update |

## Global Constraints

- No test files. Verify by building and running real installs and updates.
- An update is installed only if its EdDSA signature matches the public key in `Info.plist`.
- The private key stays in the owner's Keychain. It is never committed, printed or uploaded.
- Automatic installing is off until the user turns it on.
- No system profile is sent. The only request is for the appcast and the download.
- Releasing needs the owner's go-ahead.

## Known limits without an Apple Developer account

- The first launch after download is still blocked until **Open Anyway**.
- macOS may ask for folder and Full Disk Access again after each update, because an ad hoc signature changes with every build.
- With a Developer ID and notarization, both go away. That is a paid account.

## Review Focus

- No network, or a missing appcast: the app works and a manual check says what failed.
- A tampered or unsigned download is refused.
- An update does not interrupt a running clean or uninstall.
- The app run from the disk image or Downloads cannot update itself: it says to move it to Applications.
- Version 0.1.0 has no updater; its users install 0.2.0 by hand.

---

### Task 1: Drag-and-drop disk image

**Files:** Create `scripts/release.sh`; modify `README.md`.

**Produces:** `scripts/release.sh <version>` writes `dist/Tidepool-<version>.dmg` and `.zip` from a universal build.

- [ ] Stage `Tidepool.app` beside a link to `/Applications`; `hdiutil create -format UDZO`.
- [ ] Fail if the binary contains the builder's user name or home path.
- [ ] Verify: mount, drag to Applications, open. Update README to say drag the app over. Commit `feat: disk image installer`.

### Task 2: Updater

**Files:** Modify `Package.swift`, `Info.plist`, `scripts/bundle.sh`, `Tidepool/App.swift`; create `Tidepool/Updates.swift`.

**Produces:** `@MainActor final class Updates: ObservableObject` wrapping `SPUStandardUpdaterController`, with `check()`, `automaticChecks`, `automaticInstall`; `CleanModel.cleaning` and an `AppsModel.uninstalling` flag postpone relaunch.

- [ ] Add Sparkle; the script copies `Sparkle.framework` into `Contents/Frameworks`, sets the run path and signs inside out.
- [ ] `Info.plist`: add `CFBundleVersion` (a number that rises every release; Sparkle compares it), `SUFeedURL` (`https://github.com/kangfarih/tidepool/releases/latest/download/appcast.xml`) and `SUPublicEDKey`.
- [ ] Owner runs Sparkle's `generate_keys` once and keeps a backup. Losing the key means existing users can no longer update.
- [ ] Menu item **Check for Updates…**; a small settings window with "Check automatically" and "Install automatically".
- [ ] Commit `feat: update checks with Sparkle`.

### Task 3: Publish updates

**Files:** Modify `scripts/release.sh`, `docs/development.md`, `docs/usage.md`.

- [ ] The script runs `generate_appcast` on `dist/`, which signs the zip with the Keychain key.
- [ ] Document the release steps: bump both versions, build, attach `.dmg`, `.zip` and `appcast.xml`.
- [ ] Verify with a local feed: install build N, serve build N+1, update and relaunch; then alter the zip and confirm it is refused.
- [ ] Ask the owner, then publish `v0.2.0`. Commit `docs: release steps`.
