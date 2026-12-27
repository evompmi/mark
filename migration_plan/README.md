# MarkText: from Electron to a native macOS SwiftUI app

Analysis of commit `b3541871` (`develop`, 0.25.0-dev), 27 December 2026.
**Update, 27 December 2026:** Option A was chosen and phase 0 has started. Progress is in [PHASE_0.md](PHASE_0.md). This is a personal version for one user, which simplifies the plan:

- Target macOS 27 only.
- Every MarkText feature that applies to macOS is in scope. [FEATURE_MAP.md](FEATURE_MAP.md) is the parity checklist.
- No Windows or Linux version, upstream proposal, Developer ID, notarization or Sparkle.
- Phase 5 becomes: sign locally, install on this Mac ([PHASE_5.md](PHASE_5.md)). There are no old settings to import.
- Phase 6 is dropped. The Electron code stays only as a reference until the new app replaces it.

The text below is the original analysis.

- This file: findings, options, recommendation, plan
- [FEATURE_MAP.md](FEATURE_MAP.md): each existing subsystem and its native replacement
- [EVIDENCE.md](EVIDENCE.md): measurements, how to repeat them, sources
- [spike/](spike/): the prototype code behind the measurements

## 1. Summary

**Recommendation: Option A.** Build a native SwiftUI/AppKit app and keep MarkText's own editor engine, Muya, as the document canvas inside a `WKWebView`. Put the canvas behind a Swift protocol so a fully native TextKit editor can replace it later.

Why:

1. **The editor is the product, and it doesn't depend on Electron.** Muya is about 43,000 lines of TypeScript (excluding tests and the emoji table) with another 51,000 lines of tests. It has no Electron imports and already takes its platform services through callbacks.
2. **It already runs natively.** I built a small Swift app hosting unmodified Muya. It was ready in 317 ms. Real key events, Japanese IME input, undo, KaTeX, Mermaid, tables and alerts all worked.
3. **WebKit compatibility is close.** Muya's browser suite passes 709 tests on WebKit, with 21 failures and 58 skips. Nine of the 21 are test-setup problems. The other 12 have since been explained: 7 were real bugs in 4 places, now fixed.
4. **A fully native editor is a rewrite, and in practice still needs WebKit** to render Mermaid, Vega and raw HTML blocks.

**The catch:** in Option A everything around the document is native, but the document itself is drawn by the system WebKit. If "native" must mean no web view at all, choose Option B and accept a much larger project with reduced features at first.

**Before starting:** install Xcode. This Mac only has the Command Line Tools, and SwiftUI code fails to compile with them (`SwiftUIMacros` plugin not found).

## 2. What is in the repo

| Part | Lines | Fate in a native app |
| --- | ---: | --- |
| `packages/muya/src` (no tests, no emoji table) | 42,800 | **Keep** in A and C, rewrite or replace in B |
| Muya unit tests | 51,300 | Keep in A and C |
| `desktop/src/renderer` (Vue, TS) | 28,200 | Rewrite in SwiftUI, except in C |
| `desktop/src/renderer` CSS (32 theme files and others) | 11,500 | Keep for the canvas; derive native colours from it |
| `desktop/src/main` (Electron main process) | 15,100 | Rewrite in Swift; macOS provides much of it |
| `desktop/src/{common,shared,preload,types}` | 3,800 | Port the data formats, drop the rest |

Other sizes that matter: about 215 typed IPC channels, 90 preferences, 99 commands in the Mac shortcut table, 811 UI strings in 14 languages, 33 themes, 158 desktop unit specs and 157 desktop end-to-end specs.

### Where the difficulty is

- **Easy to replace:** windows, menus, dialogs, recent files, keychain, trash, fonts, spell checking. macOS supplies these.
- **Moderate:** sidebar tree, tabs, command palette, preferences, search, themes, export dialog.
- **Hard, with data-loss risk:** session and crash recovery (`main/applicationState`, about 3,400 lines), encoding detection and lossless save, external-change conflicts, read-only write barriers. Port these from their tests, not from memory.
- **Hardest:** the WYSIWYG editor. That is why the choice of option is really a choice about the editor.

### The seam already exists

`IMuyaOptions` (`packages/muya/src/types.ts`) defines host callbacks for `clipboardText`, `clipboardWriteText`, `clipboardWriteImage`, `clipboardFilePath`, `imageAction`, `fetchLinkHtml`, `getPathForFile` and `documentId`. The engine accepts host-owned shortcuts (`keyboardShortcuts: false`, `getShortcut`) and emits `json-change`, `selection-change`, `format-click` and others. `editor.vue` is effectively the specification for the Swift adapter.

## 3. Options

### Option A: native shell, Muya canvas (recommended)

SwiftUI and AppKit own windows, sidebar, tabs, outline, search, preferences, menus, files, recovery and export. One `WKWebView` per window shows the document.

- **For:** keeps every Markdown feature and exact round-trip behaviour; keeps themes and custom CSS; engine fixes from upstream still merge (227 Muya commits in the last 6 months); no bundled Chromium.
- **Against:** the document is web content; there is an asynchronous Swift/JavaScript boundary to design carefully; Muya's floating toolbars look like Muya, not like macOS, until replaced.
- **Precedent:** MarkEdit, an established Mac Markdown editor, uses native controls around CodeMirror in a system web view, and its author explains that they chose this over TextKit deliberately.

### Option B: fully native editor on TextKit 2

| Route | What it means | Verdict |
| --- | --- | --- |
| B1. Port Muya to Swift | Re-create the block tree, inline parser, selection, clipboard, history and 17 floating tools on TextKit | Highest cost and risk |
| B2. Adopt a native engine | Build on `swift-markdown-engine` or fork Edmund (both Apache-2.0, TextKit 2) | Best way to do B |
| B3. SwiftUI `TextEditor` | Uses `AttributedString` | Rejected: Apple staff say attachments don't appear to be supported, and I found no table or custom block support |

- **For:** native text behaviour, no JavaScript in the typing path, no async boundary.
- **Against:**
  - B2 editors style Markdown *source* text. Muya edits a *block document*. The result is a different editor, not MarkText with a new shell.
  - Feature gaps to fill or drop include Vega, PlantUML, flowchart and sequence diagrams, fancy lists, table drag tools, and 33 CSS themes plus custom CSS.
  - Mermaid and Vega are JavaScript libraries, so they and raw HTML blocks still need a web view in practice.
  - TextKit 2 has a troubled record with tables, scroll-height estimates and printing. Some reports date from 2024–25; test on macOS 27 before relying on them either way.
  - Edmund calls itself beta. Flo State Native, the closest example of this kind of rewrite, is GPL-3.0, so its code can't be copied into this MIT project without relicensing.

### Option C: swap Electron, keep the Vue interface

Run the existing Vue renderer in a `WKWebView` and re-implement the preload API in Swift.

- **For:** the quickest way to remove Electron. Only 2 channels are synchronous, so the bridge is feasible.
- **Against:** the interface is still a web page, so it **doesn't meet your SwiftUI goal**. The bridge work is mostly thrown away later.
- **Verdict:** only worth it if removing Electron quickly matters more than native UI.

### Option D: start from another native app

Fork MarkEdit (MIT) or Edmund (Apache-2.0) and add MarkText features. This is a sound way to get a native Markdown app, but it is a different product. Reading their code for patterns is still worthwhile.

### Comparison

| | A. Shell + Muya | B2. Native engine | B1. Port Muya | C. Vue in WebKit |
| --- | --- | --- | --- | --- |
| Meets "SwiftUI, native" | Yes, except the canvas | Yes | Yes | No |
| Markdown feature parity | Full | Partial at first | Full in theory | Full |
| Document fidelity risk | Low | High | High | Low |
| New Swift (my estimate) | 15–25k lines | A's shell plus 10–20k | A's shell plus 40k+ | 5–8k lines |
| Time to a usable app | Medium | Long | Longest | Short |
| Upstream engine fixes | Merge | Lost | Lost | Merge |
| Can be reversed | Yes | Hard | Hard | Yes |

A is also the best route *to* B: the shell is needed either way, and A ships while the native editor is evaluated.

## 4. Design for Option A

```text
SwiftUI scenes ── sidebar, tabs, outline, palette, preferences, export
      │
WindowModel / DocumentStore (@Observable, main actor)
      │                         │
FileService, RecoveryStore,     EditorEngine (protocol)
SearchService, Exporter           ├── MuyaEngine     WKWebView + typed bridge
(actors)                          ├── SourceEngine   CodeMirror first, native later
                                  └── TextKitEngine  possible later (Option B)
```

### Repository layout

```text
packages/
  macos/         new: Xcode app plus a local Swift package (MarkTextCore) with tests
  editor-host/   new: small TypeScript bundle that wires Muya to the Swift bridge
  muya/          existing, with small WebKit and image-URL changes
  desktop/       existing Electron app; remove only at the end
```

Keep `packages/desktop` until parity. It is the reference for behaviour, and the only Windows and Linux app.

### Decisions already made for you by the evidence

1. **Load the editor through a custom URL scheme.** The bundle never started from `file://` and worked from `WKURLSchemeHandler`.
2. **Local images need a small Muya change.** `file://` images are blocked from the custom scheme, and Muya hard-codes `file://` in `localPathToFileUrl`. Make that resolver a host option.
3. **Use `WKWebView`, not SwiftUI's new `WebView`.** The new API needs macOS 26, and I found no print operation in its interface. `WKWebView` offers printing, and as an `NSView` it gives control of focus, key handling and the context menu.
4. **Export PDF with `printOperation`, not `createPDF`.** The first gave 22 A4 pages; the second gave one page.

### Rules that prevent bugs

- **Muya owns the live document.** Swift receives snapshots with a revision number. Call `flush()` and wait for the result before saving, closing, switching tabs or quitting.
- **Tag every message** with document ID and revision, so a late change can't land in another tab.
- **Undo belongs to Muya.** Menu Undo/Redo must call the engine, not `NSUndoManager`.
- **Menus are native; the engine only shows hints.** Set `keyboardShortcuts: false`.
- **Refuse all navigation after the editor loads.** Otherwise Backspace in read-only mode can unload the document.
- **Treat Markdown as untrusted.** The image scheme should serve image types only. Keep it separate from the app-asset scheme, and keep the sanitizer and a strict CSP.
- **Handle a web process crash.** Reload the canvas from the last snapshot.

### Documents and windows

SwiftUI's `DocumentGroup` assumes one document per window. MarkText has many tabs, several folder roots, preview tabs and recoverable unsaved files in each window. Use a custom `WindowGroup` and `DocumentStore`, with `NSFileCoordinator` for file access. The new `ReadableDocument`/`WritableDocument` protocols also require macOS 27.

### Distribution

Ship outside the Mac App Store, signed with Developer ID and notarized, with Sparkle for updates. Pandoc, PicGo and custom upload scripts start arbitrary programs, which conflicts with the App Store sandbox. The current build sets `notarize: false`, so signing is new work.

## 5. Plan

Each phase ends in a check that can fail. Don't start the next one until it passes.

| Phase | Work | Done when |
| --- | --- | --- |
| **0. Prove it** | Install Xcode. Triage the 12 WebKit failures. Test real clipboard, drag and drop, spell check, dictation, Writing Tools, VoiceOver and IME by hand. Run the engine tests on WebKit in CI. | No unexplained failures; you're happy typing in it |
| **1. Safe single-document editor** | Xcode project, bridge, image scheme, open/save, encodings, line endings, atomic writes, menus | Existing encoding and save test cases pass in Swift; saved files match Electron's byte for byte |
| **2. Workspace** | Tabs, sidebar, multiple roots, file watching, outline, find/replace, folder search, quick open | You can use it daily on real folders |
| **3. Never lose work** | Autosave, session restore, crash recovery, external-change conflicts, read-only mode | Force-quit and conflict tests lose nothing |
| **4. Parity** | 90 preferences, themes, custom CSS, source mode, focus and typewriter modes, command palette, custom shortcuts, 14 languages, export, print, image upload, CLI | Every row in FEATURE_MAP is done or deliberately dropped |
| **5. Ship** | Import settings, signing, notarization, updates, accessibility and performance pass | A clean Mac installs, updates and imports settings |
| **6. Decide** | Retire Electron or keep it for Windows/Linux. Optionally trial a TextKit engine behind `EditorEngine`. | Your decision |

**Time, if I do the work:** writing 15–25k lines is roughly 20–40 minutes of raw output for me. Builds, tests and fixes add more, so expect several working sessions. The pace will mostly be set by your hands-on testing in phases 0, 2 and 3, and by Apple Developer enrolment.

## 6. Main risks

| Risk | Why it matters | Response |
| --- | --- | --- |
| Data loss in save or recovery | The Electron code encodes many past bugs | Port the tests first; use identical fixtures |
| Encoding differences | `ced` and `iconv-lite` have no exact macOS equivalent | Link the `ced` C++ library, or compare against a corpus; always check the round trip before writing |
| Clipboard in WebKit | Most of the 58 skipped tests involve the clipboard, so this is **untested** | Test early in phase 0; route through `NSPasteboard` callbacks if needed |
| Late edits across the bridge | Saves could miss the last keystroke | Revision numbers and awaited `flush()` |
| PDF regressions | Chromium adds bookmarks and tags; my WebKit PDF had no bookmarks | Rebuild bookmarks with PDFKit from the heading list; check headers and footers |
| Focus and shortcuts | Web views can swallow or duplicate keys | Native menus own commands; automated key tests |
| Very large files | 5,000 paragraphs loaded in about 0.6 s; much larger files not tested | Set a size limit for opening in source mode |
| Upstream drift | About 300 desktop commits in 6 months | Keep Muya changes small and offer them upstream |

## 7. Decisions I need from you

1. **Is a WebKit document canvas acceptable?** Yes means A; no means B2. This is the one that changes everything.
2. **Do Windows and Linux still matter?** I assumed Electron stays until parity, then you decide.
3. **Which macOS version is the minimum?** I suggest macOS 15. Choosing 26 or later simplifies the design work but drops users.
4. **Is this a personal fork or a proposal to MarkText upstream?** It affects the name, the bundle ID and how Muya changes are made.

**Suggested next step:** install Xcode, then do phase 0 only. It is small, and it can still overturn this recommendation cheaply.
