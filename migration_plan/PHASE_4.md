# Phase 4: everything else

Too large to try in one go, so it is split into parts.

| Part | Contents | Status |
| --- | --- | --- |
| 4a | Settings, themes, focus and typewriter modes, zoom | Built 27 December 2026, waiting for you to try it |
| 4b | Source code mode, command palette, custom shortcuts | Next |
| 4c | HTML and PDF export, printing, Pandoc, copying and uploading images | |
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
