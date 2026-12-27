# Phase 0: is Muya reliable in WebKit?

Status on 27 December 2026: the automated part is done. **The hand test is still needed before phase 1.**

## Test results

| Suite | Before | After |
| --- | --- | --- |
| Muya browser tests, WebKit | 709 pass, 21 fail, 58 skipped | 742 pass, 1 fail, 61 skipped |
| Muya browser tests, Chromium | 801 pass, 0 fail, 3 skipped | 801 pass, 0 fail, 3 skipped |

The WebKit total now includes the 16 tests the repo used to exclude. Three more tests are skipped: two need clipboard permissions WebKit doesn't offer, and one is the nesting limit.

## Bugs fixed in Muya

All five also help the current app or do it no harm; Chromium results are unchanged.

| Bug in WebKit | File in `packages/muya/src` |
| --- | --- |
| Up Arrow jumped to the end of the paragraph above | `selection/dom.ts` |
| Backspace in read-only mode went back a page and unloaded the document | `editor/readOnly.ts` |
| The colour palette stayed open after picking a colour, covering text | `ui/inlineFormatToolbar/index.ts` |
| The block button reappeared after scrolling | `ui/paragraphFrontButton/index.ts` |
| The footnote return link stopped just short of showing the reference | `block/extra/footnote/index.ts` |

The rest were test problems, listed in [EVIDENCE.md](EVIDENCE.md).

## Still open

- **Table column drag** (`table-drag-bar`) fails now and then on WebKit: 2 of 20 runs with these changes, 1 of 20 without. Cause unknown. CI retries will usually hide it. It is item 19 in the hand test.
- **Clipboard** is mostly untested: most of the 61 skipped tests need it.
- **Nesting:** WebKit can't place the caret deeper than about 500 nested elements.
- **CI:** the workflow now also runs WebKit on macOS. It has not run on GitHub yet.

## Hand test

Follow [handtest/CHECKLIST.md](handtest/CHECKLIST.md).

## Rule for the Swift app

Refuse every navigation once the editor has loaded. In a `WKWebView` test, this alone stopped Backspace from unloading the document.
