# Phase 1: a safe single-document editor

Status on 27 December 2026: built and passing its tests. Waiting for you to try it.

## What works

New, Open, Open Recent, Save, Save As, several windows, unsaved-changes prompts, all Edit, Paragraph and Format commands with MarkText's shortcuts, local and pasted images, links, light and dark appearance, word count, and choosing the encoding and line endings.

## The gate

| Check | Result |
| --- | --- |
| Files saved by the Swift code match MarkText's own code | 331 of 331 cases identical |
| Encoding tables match MarkText's library | All 32 compared encodings; unknown bytes are kept instead of lost |
| Core tests | Pass |
| App tests with real windows and key presses | Pass |
| Muya unit tests after the image change | 4,999 pass |

## Problems the tests found, now fixed

- Apple's converters give different bytes from MarkText's for several East Asian encodings, so the app ships its own tables.
- Saving right after fast typing missed the last letters, because WebKit was still delivering them.
- Two quick saves could look like another app had changed the file.

## Differences from MarkText, on purpose

- Saving an untouched file never rewrites it.
- Finder tags and other file attributes survive a save.
- Saving stops if another app changed the file.
- A file whose encoding can't be recognized opens as Windows 1252, which keeps every byte.

## Not checked by a test

Dropping an image from Finder, the file panels, and the save prompts themselves. The Muya browser suites were run again after the image change in phase 2, and pass.

## Next: phase 2

Tabs, folder sidebar, outline, find and replace, folder search, quick open, watching files for changes.
