# Märk, the app

A Swift app with the Muya editor in a `WKWebView`. In file names and code it is called `Mark`. Needs macOS 27 and Xcode 27.

```sh
./build.sh          # builds the editor page and the app into build/
./install.sh        # builds the app and installs or updates it in /Applications
./test.sh           # core tests, then app tests (windows open in the background)
```

After the first `build.sh`, the Xcode project also builds and runs on its own. Run `build.sh` again after changing `packages/muya` or `packages/editor-host`.

| Folder | Contents |
| --- | --- |
| `MarkTextCore/` | Files and folders: encodings, line endings, safe saves, watching for changes, folder search. No interface code. |
| `App/` | Windows, menus and the bridge to the editor |
| `AppTests/` | Tests that drive the real editor in a real window |
| `icon/` | The icon as a drawing, and the script that makes `App/AppIcon.icns` from it |
| `languages/` | Translations, and the script that turns them into `App/Localizable.xcstrings` |
| `../editor-host/` | The web page that runs Muya; `src/bridge.ts` lists every message to Swift |

Rules to keep:

- `DocumentModel` saves the original text when nothing was edited, because Muya normalizes Markdown.
- Ask the editor for a snapshot before saving or closing. It waits for keys that are still on their way.
- `Fixtures/marktext-files.json` was produced by MarkText's own load and save code. Don't edit it by hand. The script that made it is in the Git history (`Tools/generate-file-fixtures.ts`).
- The code page tables come from iconv-lite through `Tools/generate-code-pages.js`. Apple's converters give different bytes for some East Asian encodings.
- Swap editors through `Workspace.onSelect`, not in a SwiftUI view, or the first keys typed in a new tab get lost.
- Don't use SwiftUI's `reorderable` for tabs. It never releases closed documents (macOS 27.3).
- WebKit doesn't draw while the window is completely covered, so a screenshot of a covered window shows an empty editor.
- `rg` comes from the `@vscode/ripgrep` package in `../editor-host` and is copied into the app when it is built.
- A document can exist without an editor (`DocumentModel.bridge` is `nil`). Use `waitUntilAwake()` before talking to the page.
- To try session restore without touching your own session, start the app with `--args -sessionFile <path>`.
- Settings are listed in `App/SettingsTable.swift`, under MarkText's names. Defaults come from `App/DefaultPreferences.json`.
- Commands and their shortcuts are listed in `App/MainMenu.swift`, also under MarkText's names. The command palette and the shortcut settings read them from there.
- New properties of `SavedWindow` and `SavedTab` must be optional, or older session files can't be read.
- `PDFRenderer` prints in a web view of its own, without scripts from the document. WebKit loses links that are nested, have no height or are inside partly transparent blocks.
- `../editor-host/src/marktext` holds modules and themes from MarkText's Electron app. The app also reads the themes.
- Run other programs through `CommandLineTool`. Apps don't get the `PATH` from the user's shell.
- Texts of the interface need `String(localized:)` or a parameter of type `String.LocalizationValue`. Don't put a condition between two of them inside an array: the compiler hangs while it collects the texts (Xcode 27).
- Tests run in English, which the shared scheme sets.
- Run the app tests with the display on. While it is off, AppKit animations never finish and take every background thread, so folder search and Quick Open tests fail. Running one suite at a time still works.
- The `mark` command passes its request on as a small file that the app opens (`App/CommandLineInterface.swift`).
- Don't change the bundle ID, `local.marktext.native`. The settings, the session and the pictures of documents are stored under it.
- The app is signed locally, and each build differently. After an update macOS may ask again for the Screen Recording permission.
- Builds have the same name and bundle ID as the installed app. `hide-builds.sh` and the folder name `derived.noindex` keep Finder and Spotlight from opening one of them instead. Run it after building by hand with `xcodebuild`.
