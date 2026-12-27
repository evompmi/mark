# Evidence

Run on an Apple silicon Mac with macOS 27.3, Swift 6.4.4 and Node 24, in a temporary copy of the repo. Timings are single runs, so treat them as indicative.

## 1. Muya browser tests on WebKit

This is the state **before** the phase 0 fixes. See [PHASE_0.md](PHASE_0.md) for the state after.

The repo configures a WebKit project in `packages/muya/e2e` but CI runs Chromium only.

| Engine | Passed | Failed | Skipped |
| --- | ---: | ---: | ---: |
| Chromium | 801 | 0 | 3 |
| WebKit | 709 | 21 | 58 |
| WebKit, the 3 suites the repo excludes | 16 | 0 | 0 |

All 21 failures repeated in a serial run with two retries.

### Confirmed test-setup problems (9)

| Tests | Cause | How I checked |
| --- | --- | --- |
| `indent-shortcuts` (4) | Tests press Ctrl, but Muya expects Cmd when the user agent says Mac. Playwright's Chrome profile claims Windows. | They fail in Chromium with a Mac user agent, and pass in WebKit with a Windows one |
| `codeblock-trailing-newline` (3) | The test measures screenshot pixels, and the Safari profile uses a 2x scale | They pass at 1x, and the block heights were right in the real `WKWebView` |
| `heading-fold` clipboard (2) | Playwright's WebKit has no `clipboard-write` permission | Error message |

This also means Chromium CI is testing Muya's Windows shortcuts, not its Mac ones.

### The other 12, now explained

The first version of this report listed guesses here. Several were wrong; these are the measured causes.

| Tests | Cause | Result |
| --- | --- | --- |
| `arrow-column-3412` (1) | **Real bug.** Up Arrow jumped to the end of the previous paragraph. Muya looked for the caret 1 px above the line's bottom edge, where WebKit means "end of text". That zone reached 9.5 px at line height 2.5. | Fixed in `selection/dom.ts` |
| `reading-mode` (1) | **Real bug, serious.** Backspace in read-only mode made WebKit go back a page and unload the editor. Also happens in a real `WKWebView` when there is page history. | Fixed in `editor/readOnly.ts`. The Swift host must also refuse navigation; tested, and it works |
| `paragraph-front-scroll-6050` (3) | **Real bug, minor.** WebKit repeats the last mouse move after scrolling, so the block button reappeared | Fixed in `ui/paragraphFrontButton` |
| `footnote` backlink (2) | **Real bug, cosmetic.** The reference stopped 9 px above the visible area | Fixed: it now scrolls to the centre |
| `codeblock-scroll-3191`, `selected-text` (2) | Test problem: Home and End scroll on a Mac instead of moving the caret | Tests use Cmd+Arrow |
| `nbsp-nowrap` (2) | Test problem: WebKit rounds some text measurements to whole pixels | Tests allow 1 px |
| `html-nesting` (1) | WebKit can't place a caret deeper than about 500 nested elements, so text typed there lands at the limit. The existing text is kept. | Accepted; skipped on WebKit |

### Skipped (58)

Mostly tests of the native clipboard, plus synthetic IME and Chromium-only inspection tools. **Clipboard behaviour on WebKit is therefore unproven.**

## 2. Native prototype

`spike/main.swift` hosts unmodified Muya in a real `WKWebView`.

| Check | Result |
| --- | --- |
| Start to editor ready | 317 ms |
| Typing through `NSEvent` (heading, bold, list) | Works; the same key sequence gave the same Markdown in Playwright's Chromium and WebKit |
| Undo | Works |
| Japanese composition through `NSTextInputClient` | Works; committed text was correct |
| KaTeX, Mermaid, table, alert, task, code colouring | All rendered |
| JavaScript calling Swift and awaiting a reply | Works |
| Load 1,000 / 5,000 paragraphs, including layout | 117 ms / 614 ms |
| Read Markdown back (339 KB) | 2 ms |
| Editor loaded with `file://` | **Doesn't start** |
| Image through custom scheme / `file://` | Loads / **blocked** |
| `createPDF` | 1 page |
| `printOperation` to a file | 22 A4 pages, selectable text, no bookmarks |
| Memory with a 400-block document | Web process footprint 128 MB; host app 72 MB resident |
| Editor web bundle, uncompressed | 15 MB, including all diagram libraries |

For scale, the 0.24.0 Mac download is 170 MB (arm64 DMG). I did **not** measure Electron's memory or startup, so this report makes no speed or memory comparison.

Not tested: real clipboard (to avoid overwriting yours), drag and drop, dictation, Writing Tools, VoiceOver, spell-check menus.

Two things looked like WebKit bugs but aren't. An extra `**` appears after typing `**bold**` quickly then starting a new block, and tables are realigned on save. Chromium does both too.

## 3. Toolchain

- A minimal SwiftUI app fails to compile with the Command Line Tools: `plugin for module 'SwiftUIMacros' not found`. AppKit and WebKit code compiles.
- The macOS 27.3 SDK marks `ReadableDocument` and `WritableDocument` as macOS 27+. `WebPage` is documented as macOS 26+.

## 4. Repeat it

1. In a copy of the repo: `pnpm install --ignore-scripts --filter 'muya-e2e...'`.
2. `pnpm --filter muya-e2e exec playwright install webkit`, then `pnpm --filter muya-e2e e2e:webkit`.
3. For the prototype, copy `spike/index.html` and `spike/editor-host.ts.txt` (as `main.ts`) into a folder in `packages/muya/e2e`. Build it with Vite using `base: './'` and `build.target: 'safari18'`.
4. `swiftc -swift-version 5 -O spike/main.swift -o spike-app`
5. `./spike-app <bundle-folder> scheme <some.png> <output-folder>`

`spike/print-and-memory.swift.txt` is the PDF and memory check. It needs to be named `main.swift` to compile.

## 5. Sources

- [MarkEdit](https://github.com/MarkEdit-app/MarkEdit) (MIT)
- [TextKit 2: The Promised Land](https://mjtsai.com/blog/?p=48928): collected developer experience, including the MarkEdit author on choosing a web view
- [swift-markdown-engine](https://github.com/nodes-app/swift-markdown-engine) (Apache-2.0 per its README)
- [Edmund](https://github.com/I7T5/Edmund) (Apache-2.0) and [Flo State Native](https://github.com/Altimor/flo-state) (GPL-3.0)
- [WebPage](https://developer.apple.com/documentation/webkit/webpage) and [WebKit for SwiftUI](https://developer.apple.com/documentation/webkit/webkit-for-swiftui)
- [TextEditor and attachments, Apple forums](https://developer.apple.com/forums/thread/787898), read through a search summary
- [WWDC26 TextKit session](https://developer.apple.com/videos/play/wwdc2026/370/), read through a search summary
- [Sparkle](https://github.com/sparkle-project/Sparkle)
