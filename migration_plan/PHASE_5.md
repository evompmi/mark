# Phase 5: installing

Started 27 December 2026.

`packages/macos/install.sh` builds the app, checks its signature and puts it into `/Applications`. Run it again to update; settings and the session stay. It stops if the installed app is running.

- The app is signed locally ("ad hoc"), so it is only meant for the Mac that built it. macOS may ask again for the Screen Recording permission after an update, because each build has a different signature.
- Copies in `build/` have the same bundle ID. The script unregisters them, so that Finder and the `marktext` command open the installed app. Opening a build copy registers it again; the next install cleans up.
- The app offers itself for Markdown files but doesn't make itself the default. To do that: Finder > Get Info on a `.md` file > Open with > Change All.
- Nothing is imported from the Electron version, because there are no old settings on this Mac.

To remove the app, delete it from `/Applications`, along with the `marktext` link, if installed. Its data is in `~/Library/Application Support/local.marktext.native` (session) and `~/Library/Application Support/MarkText Native`. Look into the second folder first: it can hold pictures that your documents use.
