# Phase 4: everything else

Too large to try in one go, so it is split into parts.

| Part | Contents | Status |
| --- | --- | --- |
| 4a | Settings, themes, focus and typewriter modes, zoom | Done, 27 December 2026 |
| 4b | Source code mode, command palette, custom shortcuts | Built 27 December 2026, waiting for you to try it |
| 4c | HTML and PDF export, printing, Pandoc, copying and uploading images | Next |
| 4d | Languages, command line, always on top, screenshots, image and diagram viewer, remaining items | |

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
