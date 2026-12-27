# Translations

`node generate.mjs` writes `App/Localizable.xcstrings`. Don't edit that file by hand.

| File | Contents |
| --- | --- |
| `marktext.json` | Which of MarkText's texts (`packages/desktop/static/locales`) translates which text of this app |
| `fr.json` | Texts of this app in French. They win over MarkText's. |
| `en.json` | Only what English needs besides the text itself, such as the plural |

Another language works the same way: add a file with MarkText's name for it, such as `de.json`. Placeholders (`%@`, `%lld`, `%d`) must stay in the same order; a test checks this.
