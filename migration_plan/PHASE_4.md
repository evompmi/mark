# Phase 4: everything else

Too large to try in one go, so it is split into parts.

| Part | Contents | Status |
| --- | --- | --- |
| 4a | Settings, themes, focus and typewriter modes, zoom | Done, 27 December 2026 |
| 4b | Source code mode, command palette, custom shortcuts | Done, 27 December 2026 |
| 4c | HTML and PDF export, printing, Pandoc, copying and uploading images | Built 27 December 2026, waiting for you to try it |
| 4d | Languages, command line, always on top, screenshots, image and diagram viewer, remaining items | Next |

## 4a

- **Settings** (⌘,): five pages with a search field. They use MarkText's names and defaults, and apply to open documents at once.
- **Themes:** all 33 of MarkText's, from its own style sheets. Light and dark can each have their own theme. The tabs, sidebars and status bar take their colours from the theme.
- **Custom CSS** for the document.
- **View menu:** Focus Mode (⇧⌘J), Typewriter Mode (⌥⌘T), Zoom.
- **Hidden files** can be shown in the sidebar, and patterns can leave files out.
- **At launch:** the same choices as MarkText. Unsaved text comes back whichever you choose.

### Differences from MarkText

- The outline is on the right at first (MarkText: left). This is a setting.
- Hidden files don't show at first. This is a setting.
- Zoom changes the document, not the sidebar.
- Custom CSS can't load anything from the internet, and doesn't reach the sidebar or tabs.
- Left out because macOS or the native window takes care of it: title bar style, smooth scrolling, polling for file changes, heading style (which MarkText doesn't use either).
- Settings for later parts (images, Pandoc, language, shortcuts, source code) appear when those parts work.

### A problem found while testing

A key typed at the moment a setting changed could count as already saved. The page now compares the text before and after the change in one step.

## 4b

- **Source Code Mode** (⌥⌘S) for the whole window, as in MarkText and with the same editor (CodeMirror 5) and colours. Find, replace, outline, reading mode, undo and sleeping tabs all work in it. Line numbers are a setting.
- **Command Palette** (⇧⌘P): every menu command that works at the moment, plus theme, zoom, text direction, encoding, line endings and empty lines at the end.
- **Shortcuts:** a page in the settings. Click a shortcut and type the new one. Delete removes it, Escape cancels. A shortcut that is taken can be moved to the new command.
- **New menu commands:** Reload Images (⌘R), Show in Sidebar.

### Differences from MarkText

- The source shows the file exactly as it is on disk. Editing one line there changes only that line. After an edit in the visual editor, the source shows the text as that editor writes it.
- Looking at the source without changing it keeps the visual editor's undo steps. After a change, the whole visit is one undo step.
- Only the visible lines are drawn. MarkText's setting draws all of them, which in this app took over 20 seconds for a file of 750 KB. Now it takes about one. (Not measured in MarkText itself.)
- Shortcuts need ⌘ or ⌃, or a function key. They are stored in MarkText's format, but in the app's settings rather than in `keybindings.json`.
- The menu commands for formatting and paragraphs are off in Source Code Mode, as in MarkText.

### Tests

App tests now keep their settings in memory. Before, they read the user's own, so choosing a theme could make them fail.

## 4c

- **File > Export > HTML… and PDF…** (⌃⌥E), and **File > Print…**. A sheet asks for MarkText's options: page, margins, theme, font, numbered headings, header and footer, table of contents. They are remembered.
- **PDFs** have bookmarks from the headings, working links, and the header and footer on every page.
- **Your own export themes** are CSS files in `~/Library/Application Support/MarkText Native/themes/export`. The folder button in the sheet opens it.
- **File > Import…** opens Word, HTML, EPUB and other files as new Markdown documents. Dropping such a file on the window does the same. Needs Pandoc.
- **File > Convert with Pandoc** exports to nine formats. As in MarkText, it only shows once it is switched on (Settings > Files & Saving).
- **Settings > Images:** keep the path, copy to a folder, or upload with PicGo or your own script.

### Differences from MarkText

- Long lines in code blocks wrap in PDFs and on paper, so nothing is cut off.
- An export can't replace any open document, not only the one being exported.
- An HTML page without a title of its own gets the document's name.
- Printing lays the pages out for the Mac's default paper size. Another size chosen in the print dialog scales the pages down if needed.

### Not tested with the real programs

Pandoc and PicGo aren't installed on this Mac. The tests use small scripts in their place, which check what is passed to them and what is done with the answer.

### What WebKit lacks

WebKit has no bookmarks, repeats no header or footer reliably, and ignores the rule that keeps a heading with its text. `PDFRenderer.swift` adds these: it marks the headings and links before printing, and draws the pages again with what it found.
