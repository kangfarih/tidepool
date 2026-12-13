# Tidepool redesign

## Intent

Tidepool works but looks like a system utility. Make it look and feel professional, with its own identity, so each screen shows one clear thing and one clear action.

**Goals:** own look on all four screens; summary before detail on Clean; plain words first, file paths one click away.

**Not goals:** new features, new cleanup targets, a menu bar item, a light theme, sound.

**Must not happen:** it looks like a copy of Mole; the new look hides what will be removed; any safety check changes. `TidepoolCore` is not edited.

## Approaches

| Approach | Trade-off |
|---|---|
| **Own tidepool look** (picked) | Most work, clear identity |
| Native Mac polish | Quick, still looks like a utility |
| Close copy of Mole | Looks like an imitation |

## Look (my calls)

Dark only; the window forces dark appearance so controls match. No third-party packages, images or fonts: everything is SwiftUI shapes and SF Symbols.

| Name | Value | Use |
|---|---|---|
| deep | `#0E2A33` | window background |
| pool | `#173943` | cards, tab bar |
| pool high | `#1F4753` | hover, open card rows |
| foam | `#E8F4F3` | main text, selected tab |
| mist | `#9FC4C4` | secondary text |
| coral | `#FF8A5C` | primary button, crab, size bars |
| coral ink | `#3A1406` | text on coral |
| sun | `#FFD27A` | warnings |

Type: system rounded. Sizes 34 (hero number), 22 (screen title), 13 (body), 11 (captions). Numbers use monospaced digits. Cards have 14 pt corners, primary buttons are capsules, spacing steps are 8, 12, 16, 24.

Motion: three rings around the hero ripple slowly on the Clean start and summary screens. They stay still under Reduce Motion. The crab stays as the loader.

## Window

The sidebar is removed. A capsule tab bar sits at the top centre: Clean, Explore, Apps, Status, each with an icon and a label. Title bar is hidden. Minimum size stays 800 × 520. Switching tabs keeps each screen's data, as now.

## Clean

Four states:

1. **Start:** ripple rings, "See what you can reclaim", button **Scan**.
2. **Busy:** the crab, "Scanning…" or "Cleaning…".
3. **Summary:** rings, "*size* to reclaim" (the currently selected total), one line saying how many items are skipped because an app is open or access is needed, button **Review**, and a quiet "Scan again".
4. **Review:** "Ready to clean", a back button, one card for each group (Developer, Apps, Files, Shown for size only) with icon, name, short description, selected size and a chevron. Developer starts open.

Inside an open card, each row keeps what it shows today: checkbox, title, note, size, paths as a caption, "Quit X first", needs-access notice. Installers keep per-file checkboxes. Size-only rows have no checkbox.

The bottom bar holds "Delete permanently", the selected size and the primary button. The button names what will happen:

| Selection | Button |
|---|---|
| Caches to Trash | Move *size* to Trash… |
| Delete permanently on | Delete *size*… |
| Includes the Trash row | Clean *size*… (confirmation keeps the red warning) |

It opens the same confirmation as today, listing every item and installer file. The result sheet keeps its content, including skipped items and failures.

## Explore

Header card: current folder as breadcrumb text, buttons Home, Whole disk, Choose…, Scan or Rescan. Rows: folder or file icon, name, size, a coral share bar. Footer: total. Right-click actions and the Trash confirmation are unchanged. Empty state: an icon, one sentence, a **Scan home folder** button.

## Apps

Left: search, sort, Refresh, then app rows. Right: large icon, name, version, total size, a card of leftover files with checkboxes, and **Uninstall…** as the primary button. The app path and ID sit under the name as captions. Empty state: "Pick an app".

## Status

Cards for CPU, Memory, Disk and Battery with ring gauges; a Network card with down and up rates; a process table in a card. Values show "—" until the first real sample, in place of today's "Zero KB".

## How it is built

- `Theme.swift`: colours, fonts, card and button styles.
- `Components.swift`: tab bar, ripple hero, ring gauge.
- The four view files are restyled; their models keep their behaviour. Clean gains only two pieces of view state: whether Review is showing and which cards are open.

## Done means

- Builds in release with no warnings.
- Each screen and state is looked at in the running app, at the smallest window size too.
- Tabs keep their data.
- The confirmation still lists everything to be removed.
- No test files (your standing rule), and no real clean is run during checks.
