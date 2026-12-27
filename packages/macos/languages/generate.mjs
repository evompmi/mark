#!/usr/bin/env node
// Writes App/Localizable.xcstrings from MarkText's translations (`marktext.json` says which of them
// belongs to which text of this app) and from this app's own ones (such as `fr.json`), which win.
// Texts without a translation appear in English.
import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const read = (path) => JSON.parse(readFileSync(path, 'utf8'))
const locales = join(here, 'locales')
const systemNames = { 'zh-CN': 'zh-Hans', 'zh-TW': 'zh-Hant' }

const keys = read(join(here, 'marktext.json'))
const placeholders = /%(?:@|lld|d)/g

const lookUp = (locale, path) => path.split('.').reduce((value, part) => value?.[part], locale)

/** Fits one of MarkText's texts to the place where this app uses it, or returns null. */
const adapt = (text, key) => {
  // Windows menu accelerators.
  let result = text.replace(/\(&\w\)/g, '').replace(/&(?=\w)/g, '').replace(/[:：]\s*$/, '')
  result = result.replace(/\s*(?:\.{3}|…)$/, '') + (key.endsWith('…') ? '…' : '')
  const wanted = key.match(placeholders) ?? []
  if (wanted.length === 1) result = result.replace(/\{\w+\}|MarkText/, wanted[0])
  else result = result.replace(/MarkText/g, 'Märk')
  return (result.match(placeholders) ?? []).join() === wanted.join() && !/\{\w+\}/.test(result) ? result : null
}

const strings = {}
const add = (key, language, unit) => {
  strings[key] ??= { extractionState: 'manual', localizations: {} }
  strings[key].localizations[language] = unit
}
const translated = (value) => ({ stringUnit: { state: 'translated', value } })

for (const file of readdirSync(locales).filter((name) => /^[\w-]+\.json$/.test(name) && !name.includes('.min.')).sort()) {
  const name = file.slice(0, -'.json'.length)
  const language = systemNames[name] ?? name
  if (language !== 'en') {
    const locale = read(join(locales, file))
    for (const [key, path] of Object.entries(keys)) {
      const text = path && lookUp(locale, path)
      const value = text && adapt(text, key)
      if (value) add(key, language, translated(value))
    }
    const words = lookUp(locale, 'menu.counter.words')
    if (words) add('%lld words', language, translated(`${words}: %lld`))
  }
  const own = join(here, `${name}.json`)
  if (!existsSync(own)) continue
  for (const [key, value] of Object.entries(read(own))) {
    // Singular and plural.
    add(key, language, typeof value === 'string'
      ? translated(value)
      : {
          variations: { plural: Object.fromEntries(Object.entries(value).map(([form, text]) => [form, translated(text)])) }
        })
  }
}

const sorted = Object.fromEntries(Object.entries(strings).sort(([a], [b]) => (a < b ? -1 : 1)))
writeFileSync(
  join(here, '../App/Localizable.xcstrings'),
  JSON.stringify({ sourceLanguage: 'en', strings: sorted, version: '1.0' }, null, 1) + '\n'
)
