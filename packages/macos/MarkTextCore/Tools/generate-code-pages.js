// Writes the code page tables used by CodePage.swift from iconv-lite, the codec MarkText uses.
// Usage: node generate-code-pages.js <path to node_modules/iconv-lite> <path to encodings.cc> <output folder>
//
// File format, raw-deflated: repeated 13-byte records, big endian.
//   u8  byte count | 0x80 when the sequence is only valid for decoding
//   u32 the bytes, right aligned
//   u32 first scalar
//   u32 second scalar, or 0
const fs = require('fs')
const path = require('path')
const zlib = require('zlib')

const [iconvPath, detectorSource, output] = process.argv.slice(2)
const iconv = require(path.resolve(iconvPath))

const menuNames = 'ascii latin3 iso885915 cp1252 arabic cp1256 latin4 cp1257 iso88592 windows1250 cp866 iso88595 koi8r koi8u cp1251 iso885913 greek cp1253 hebrew cp1255 latin5 cp1254 gb2312 gb18030 gbk big5 big5hkscs shiftjis eucjp euckr latin6 macintosh latin1 iso88591'.split(' ')
const detectorNames = [...fs.readFileSync(detectorSource, 'utf8').matchAll(/\{\s*"([^"]+)",\s*"/g)]
  .map((match) => match[1].toLowerCase().replace(/[-_]/g, ''))
const names = [...new Set([...menuNames, ...detectorNames])]
  .filter((name) => iconv.encodingExists(name) && !/^(utf|ucs|unicode|binary|base64|hex|cesu)/.test(name))

const decode = (bytes, name) => {
  const text = iconv.decode(Buffer.from(bytes), name, { stripBOM: false })
  return text && !text.includes('\uFFFD') ? [...text].map((c) => c.codePointAt(0)) : null
}

for (const name of names) {
  const records = []
  const seen = new Set()
  const add = (bytes, scalars, decodeOnly) => {
    const key = Buffer.from(bytes).toString('hex')
    if (seen.has(key)) return
    seen.add(key)
    const record = Buffer.alloc(13)
    record.writeUInt8(bytes.length | (decodeOnly ? 0x80 : 0), 0)
    record.writeUInt32BE(parseInt(key, 16), 1)
    record.writeUInt32BE(scalars[0], 5)
    record.writeUInt32BE(scalars[1] || 0, 9)
    records.push(record)
  }
  const isCanonical = (bytes, scalars) =>
    iconv.encode(String.fromCodePoint(...scalars), name).equals(Buffer.from(bytes))

  const leads = []
  for (let a = 0; a < 256; a++) {
    const scalars = decode([a], name)
    if (scalars) add([a], scalars, !isCanonical([a], scalars))
    else leads.push(a)
  }
  // An unassigned byte in a single-byte code page stands for the control character with the
  // same number, as in web browsers. iconv-lite would turn it into U+FFFD and lose it.
  const isSingleByte = !leads.some((a) => Array.from({ length: 256 }, (_, b) => b).some((b) => decode([a, b], name)?.length === 1))
  if (isSingleByte) {
    const used = new Set(records.map((record) => record.readUInt32BE(5)))
    for (const a of leads) if (!used.has(a)) add([a], [a], false)
  } else {
    for (const a of leads) {
      for (let b = 0; b < 256; b++) {
        const scalars = decode([a, b], name)
        if (scalars && scalars.length <= 2) add([a, b], scalars, !isCanonical([a, b], scalars))
      }
    }
    // Longer sequences: three bytes in EUC-JP, four in GB18030.
    for (let scalar = 0x80; scalar < 0x10000; scalar++) {
      if (scalar >= 0xd800 && scalar < 0xe000) continue
      const bytes = [...iconv.encode(String.fromCodePoint(scalar), name)]
      if (bytes.length > 2 && decode(bytes, name)?.[0] === scalar) add(bytes, [scalar], false)
    }
  }
  fs.writeFileSync(path.join(output, `${name}.bin`), zlib.deflateRawSync(Buffer.concat(records), { level: 9 }))
  console.log(name, isSingleByte ? 'single' : 'multi', records.length)
}
