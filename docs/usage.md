# Using Tidepool

## Clean

1. Press **Scan**. Nothing is changed by scanning.
2. Read the total, then press **Review**.
3. Open a card to see each item, its folder and its size. Tick what you want.
4. Press the main button. It says what will happen: move to Trash, or delete.
5. Check the list in the confirmation, then confirm.

- "Quit X first" means the app or tool that owns a cache is running. Quit it and scan again.
- Installers are never ticked for you. Pick them one file at a time.
- Space moved to the Trash is freed when you empty the Trash.

### Projects

In the review, open **Projects** and add the folder that holds your code. Tick build folders, or use **Select older than 30 days**. Your tools build or download them again the next time you need them.

## First launch

A one-screen checklist offers Full Disk Access, a code folder and automatic update checks. All are optional. Open it again from **Settings → Setup Checklist**.

## Trash

Lists what is in your Trash. **Put Back** appears for items Tidepool moved there itself, and never overwrites anything. Right-click for **Reveal in Finder**. **Empty Trash** deletes the listed items for good. Reading the Trash needs Full Disk Access, and Trash on external drives is not shown.

## Explore

Known items carry a label: a cache or build folder that can be rebuilt, something to keep, or something to remove from inside its own app. **No label means Tidepool does not know, not that it is safe to remove.** Open a folder with its arrow or a double-click, and go back with the path bar. **Map** shows the open folder as blocks sized by space used. Tick several items and **Move to Trash** them together: the confirmation lists each one, with any that will not be moved. Ticks clear when you change what is shown. Click a row (or right-click → **Get Info**) for a side panel: what it is, how to free it, who probably made it, dates, whether an app has it open, and for folders what is inside. "Probably" means a guess from where it sits. Search by name, or pick a **Type**; both list up to 200 matches from the scanned folder, files of 1 MB or more. Explore reopens with your last scan and shows when it was taken; **Settings → Forget Saved Scan** deletes it.

**Folders** shows the tree, sorted by size, name or oldest first. A folder's date is the newest change anywhere inside it. **Largest files** lists the 100 biggest files under the scanned folder; files under 1 MB are not listed.

Scan your home folder, the whole disk or a folder you choose. Click a row for its details; the arrow beside a folder's name or a double-click opens it, and the arrow at the left expands it. Right-click for **Reveal in Finder** or **Move to Trash**. Files under 1 MB are grouped as "smaller files".

## Apps

Pick an app to see its leftover files, untick any you want to keep, then press **Uninstall**. Quit the app first. Everything goes to the Trash.

## Status

Updates every two seconds while the screen is open. "Disk free" includes space macOS can reclaim by itself, so it can be higher than other tools show.

## Access

Some folders need permission. macOS asks, or you can add Tidepool under System Settings → Privacy & Security → Full Disk Access.

## Updates

Choose **Tidepool → Check for Updates…**, or open the **Settings** tab (⌘,) to check now, check automatically or install automatically. The tab also holds the permanent delete option, the version and the removal log.

Tidepool must be in Applications to update. After an update macOS may ask for folder access again. Version 0.1.0 cannot update itself: install the newer one by hand.
