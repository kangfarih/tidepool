# Tidepool Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use checkbox syntax.

**Goal:** Give all four screens the tidepool look without changing behaviour.

**Architecture:** One theme file and one components file; the four views are restyled over their existing models.

**Tech Stack:** Swift 6.2 (language mode 5), SwiftUI, SwiftPM. No packages.

**Spec:** docs/superpowers/specs/2026-12-14-tidepool-redesign-design.md (colours, sizes and copy are exact there)

## Global Constraints

- `Sources/TidepoolCore` is not edited.
- No test files (user rule). Each task is verified by `swift build -c release` with no warnings, then looked at in the app.
- Dark appearance only; minimum window 800 × 520; loader and rings stay still under Reduce Motion.
- No real clean, Trash or uninstall during checks.

## Review Focus

- Nothing is selected: the Clean main button is disabled and the hero reads 0.
- Trash row selected or "Delete permanently" on: the button does not say "Move to Trash".
- Results must survive tab switches, including whether Review is open.
- Long folder and app names truncate and do not push sizes off screen at 800 pt wide.
- Row buttons stay clickable and have accessibility labels.

---

### Task 1: Theme, components, window

**Files:** Create `Sources/Tidepool/Theme.swift`, `Components.swift`; modify `App.swift`, `CrabLoader.swift`.

**Produces:** `enum Theme { deep, pool, poolHigh, foam, mist, coral, coralInk, sun }`; `View.card(_ fill: Color = Theme.pool)`; `CapsuleButtonStyle(prominent: Bool)` as `.buttonStyle(.tide)` / `.tideQuiet`; `TabBar(selection: Binding<Screen>)`; `RippleHero()`; `RingGauge(fraction: Double?)`.

- [ ] Add theme and components; replace the split view with the tab bar over the screen; hidden title bar, forced dark.
- [ ] Build, then commit `feat: tidepool theme and tab bar`.

### Task 2: Clean

**Files:** Modify `CleanView.swift`.

**Produces:** `CleanModel.reviewing: Bool`, `CleanModel.open: Set<String>` (group raw values, starts with Developer); both kept in the model so they survive tab switches.

- [ ] Start, busy, summary and review states; group cards; bottom bar with the button labels from the spec table; sheets restyled with the same content.
- [ ] Build, look, commit `feat: redesigned Clean`.

### Task 3: Explore, Apps, Status

**Files:** Modify `ExploreView.swift`, `AppsView.swift`, `StatusView.swift`.

- [ ] Explore: header card, rows with share bar, footer, empty state with **Scan home folder**.
- [ ] Apps: list card and detail pane; **Uninstall…** primary.
- [ ] Status: ring cards, network card, process card; "—" until the second sample.
- [ ] Build, look, commit `feat: redesigned Explore, Apps and Status`.
