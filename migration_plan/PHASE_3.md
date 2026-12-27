# Phase 3: never lose work

Status on 27 December 2026: built and passing its tests. Waiting for you to try it.

## What works

- **Session restore:** windows, tabs, folders, panels, caret and scroll position come back at the next launch. So does the last window you closed.
- **Crash recovery:** unsaved text is stored about three seconds after you type it, even during steady typing, and comes back after a crash. This includes documents that were never saved.
- **Sleeping tabs:** the visible tab and the three used before it keep their editor. The others keep their text, undo history, caret and scroll position, and wake when you select them. Keys typed meanwhile are not lost.
- **Auto Save** (File menu, off at first as in MarkText): saves five seconds after the last change. It waits in Reading Mode, and never replaces another app's version.
- **Conflicts:** when another app changes a file you are editing, choose Use Version on Disk, Keep Mine or Save Mine As. Undo brings your text back after using the version on disk.
- **Reading Mode** (⌃⌘R), per tab.

## Checks

Core and app tests pass (`packages/macos/test.sh`). The release build was also killed twice with unsaved text open, and the text came back each time.

| Measured with this repository's README, debug build | Phase 2 | Phase 3 |
| --- | --- | --- |
| Editor memory with 12 tabs | 1.9 GB | About 0.56 GB |
| Selecting a tab that sleeps | (none slept) | 0.14 s |

## How it is stored

One file, `~/Library/Application Support/local.marktext.native/Session.json`, replaced as a whole each time. It contains unsaved text. If it can't be read, it is moved aside instead of being deleted.

## Choices that differ from MarkText

- Starting the app by opening a file also restores the last session. MarkText opens only that file.
- With Auto Save on, closing a document saves it without asking.
- Files that no longer exist are left out of the restored tabs, unless they had unsaved changes.
- The undo history survives sleeping, but not quitting.

## Not covered by automatic tests

Quitting with unsaved documents (the questions, and what comes back afterwards), several windows, full screen, and logging out.

## Next: phase 4

Full parity, following `FEATURE_MAP.md`: preferences, themes, source code mode, export and printing, and the rest.
