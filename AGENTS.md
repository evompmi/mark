# Development rules

Märk is a personal, native macOS Markdown editor, made from MarkText. It targets only the macOS version that its user runs. Read [`packages/macos/README.md`](packages/macos/README.md) before changing the app, and [`packages/muya/AGENTS.md`](packages/muya/AGENTS.md) before changing the editor engine.

## Layout

| Folder | Contents |
| --- | --- |
| `packages/macos` | The Swift app (`Mark.xcodeproj`), its core package, tests, translations and icon |
| `packages/editor-host` | The Vite page that runs Muya in a `WKWebView`. `src/marktext` holds modules and themes taken from MarkText's Electron app. |
| `packages/muya` | `@muyajs/core`, the editor engine, with its own tools and style |

## Commands

```sh
packages/macos/build.sh        # editor page and app, into packages/macos/build
packages/macos/test.sh         # Swift tests; windows open in the background
packages/macos/install.sh      # build and put into /Applications

pnpm install --ignore-scripts
pnpm lint                      # editor page and translation script
pnpm test                      # editor page and Muya
pnpm --filter muya-e2e e2e:webkit
```

## Style

- TypeScript outside Muya: strict, 2 spaces, no semicolons, single quotes. Muya: 4 spaces and semicolons.
- Keep conditions free of operations that change state. Put the operation into the branch, and store the result of an external call in a variable before checking it.
- A comment says what the code can't: reasons, units, invariants, ownership. Don't restate the code. Prefer a better name to a comment.

## Git

`fork` (`evompmi/marktext`) is the repository of this app. `origin` is the original MarkText project: never push there.
