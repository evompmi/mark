<p align="center"><img src="packages/macos/icon/icon.png" alt="" width="128"></p>

<h1 align="center">Märk</h1>

Märk is a Markdown editor for macOS that shows the formatted document while you type. It is a native Mac app, written in Swift with SwiftUI and AppKit.

It is my personal version of [MarkText](https://github.com/marktext/marktext), whose Electron shell I replaced. The windows, menus, sidebar, settings, files, search and export are native. The document itself is still edited with Muya, MarkText's editor engine, in the system's web view.

## What it does

- CommonMark and GitHub Flavored Markdown, with tables, task lists, footnotes, front matter and alerts
- Math (KaTeX), diagrams (Mermaid, PlantUML, Vega-Lite, flowcharts) and highlighted code
- Source code, focus, typewriter and reading modes
- Tabs, folders in the sidebar, an outline, quick open and search in folders
- Sessions that come back after a restart, with text that wasn't saved
- Export to HTML and PDF, printing, and other formats through [Pandoc](https://pandoc.org) if it is installed
- 33 themes, custom shortcuts, a command palette and 14 languages (French and English are complete, the others about two thirds)
- A `mark` command for the terminal

## Installing

There are no downloads. Build it on the Mac that will run it, with macOS 27, Xcode 27 and Node.js 22.12 or later:

```sh
packages/macos/install.sh
```

This puts `Märk.app` into `/Applications`. Run it again to update; settings and the session stay. For the terminal command, choose **Install Command Line Tool…** in the app menu.

## What is in here

| Folder | Contents |
| --- | --- |
| [`packages/macos`](packages/macos) | The app. Its README explains how it is built. |
| `packages/editor-host` | The web page that runs Muya inside the app, with the parts of MarkText that it reuses (`src/marktext`) |
| `packages/muya` | The editor engine, with fixes for WebKit |

The Electron app, its website and the notes from the migration are no longer here, but they are in the Git history.

## License

[MIT](LICENSE), like MarkText. The editor engine and much of the design are the work of Luo Ran and the MarkText contributors.
