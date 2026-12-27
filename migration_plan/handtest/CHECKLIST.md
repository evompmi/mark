# Phase 0 hand test

Open `build/MuyaHandTest.app`. The editor is on the left and the resulting Markdown on the right. Nothing is saved, so you can type freely. It uses your real clipboard.

Note pass, fail or odd for each. The right pane matters most: if it's wrong, a saved file would be wrong.

| # | Do this | Expect |
| --- | --- | --- |
| 1 | Copy the bold/link line, paste it on a new line | Same Markdown twice |
| 2 | Copy it, paste into Notes or Mail | Readable text |
| 3 | Use Edit > Copy as Rich Text, paste into Notes | Bold and link kept |
| 4 | Copy formatted text and a list from Safari, paste here | Sensible Markdown |
| 5 | Same, with Edit > Paste as Plain Text | No formatting |
| 6 | Cut across two paragraphs, then undo and redo | Text returns exactly |
| 7 | Copy some table cells and paste them | Table stays intact |
| 8 | Drag a selected word to another paragraph | Moves once, not duplicated |
| 9 | Type accents: hold `e`, or Option+E then E | é, no stray characters |
| 10 | Type with any other input method you use (Japanese, Chinese…) | Correct text, no duplicates |
| 11 | Insert an emoji with Ctrl+Cmd+Space | One emoji |
| 12 | Right-click "speling" and accept the correction | Word replaced, right pane agrees |
| 13 | Dictate a sentence | Text appears once |
| 14 | Select a paragraph, right-click, try Writing Tools | Replaces only that text |
| 15 | Turn on VoiceOver (Cmd+F5) and arrow through the text | Text and headings are read |
| 16 | Press Up and Down between paragraphs | Caret keeps its column |
| 17 | Format > Toggle Read-Only, press Backspace, toggle back | Document still there |
| 18 | Type normally for five minutes | Does it feel right? |
| 19 | Hover just below the table, hold the bar that appears, drag it past the next column. Repeat 10 times | Columns swap every time |

Not included: dropping image files. Local images need the engine change planned for phase 1.

To rebuild: `./build.sh <folder with a built web bundle>`.
