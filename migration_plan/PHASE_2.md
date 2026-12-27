# Phase 2: workspace

Status on 27 December 2026: built and passing its tests. Waiting for you to try it.

## What works

- **Tabs:** new, close, close others/saved/all, reorder by dragging, preview tabs (single click in the sidebar, italic title), MarkText's tab shortcuts
- **Sidebar:** several folders, open files, new file and folder, rename in place, cut/copy/paste, drag to move, Move to Trash, Show in Finder. It follows changes on disk.
- **Find and replace** in the document, and **search in folders** with the same `rg` program as MarkText
- **Outline** on the right, with the current heading marked
- **Quick Open** for recent files and files in the open folders
- **Changes by other apps:** shown at once if you have no unsaved changes; otherwise you choose. A deleted file can be saved again.
- Renaming or moving a file or folder keeps its documents open and pointing to the new place

## Checks

Muya's browser tests, run again after the phase 1 image change: 801 pass on Chromium (3 skipped) and 743 on WebKit (61 skipped), with no failures.

Core and app tests pass (`packages/macos/test.sh`). App tests use real windows and key presses.

| Measured in a debug build | Result |
| --- | --- |
| Opening a file (this repository's README) | 0.17 s |
| Switching tabs | 15 ms |
| Memory per open tab with that file | About 140 MB |
| Adding a folder with 5,000 items at its top level | 0.4 s, and again when something in it changes |
| Listing 15,000 files for Quick Open | 1.1 s |

## Problems the tests found, now fixed

- Keys typed right after a tab appeared were lost, because SwiftUI adds views with a delay. Tabs are now swapped directly in AppKit.
- SwiftUI's new `reorderable` never releases its items, so every closed document stayed in memory. Tabs use a plain drag gesture instead.
- Pressing Return right after typing in Replace could skip the replacement.

## Known limits

- **Memory:** each tab has its own web view, which keeps undo and scrolling separate but costs memory. Phase 3 will put unused tabs to sleep, using the same saved state as session restore.
- Tabs and folders aren't remembered after quitting. That is phase 3.
- Hidden files and folders don't appear in the sidebar. MarkText shows them; this becomes a preference in phase 4.
- Moving items by dragging, dragging tabs, the save and Trash prompts, and shortcuts such as ⌃Tab in the front window aren't covered by automatic tests.

## Next: phase 3

Sleeping tabs, autosave, session restore, crash recovery, a fuller choice when files conflict, read-only mode.
