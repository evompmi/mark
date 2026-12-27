import fs from 'fs'; import os from 'os'; import path from 'path'; import iconv from 'iconv-lite'
import { loadMarkdownFile, writeMarkdownFile } from 'main_renderer/filesystem/markdown'
import { adjustTrailingNewlines } from '@/util/markdown'
const de='Grüße aus München. Äpfel, Öl und Übermaß sind schön.\n'.repeat(20), jp='日本語のテキストです。これはシフトJISのテストです。\n'.repeat(20)
const zh='这是一个简体中文的测试文件，用来检查编码。\n'.repeat(20), tw='這是一個繁體中文的測試檔案，用來檢查編碼。\n'.repeat(20), kr='이것은 한국어 인코딩 테스트 문서입니다.\n'.repeat(20), ru='Это проверка кодировки русского текста.\n'.repeat(20)
const t: Record<string, Buffer> = {
  empty: Buffer.from(''), newline: Buffer.from('\n'), 'leading newline only': Buffer.from('\nabc'), 'no newline': Buffer.from('abc'), 'one newline': Buffer.from('abc\n'), 'three newlines': Buffer.from('abc\n\n\n'),
  crlf: Buffer.from('a\r\nb\r\n'), 'crlf only': Buffer.from('\r\n'), 'crlf no final': Buffer.from('a\r\nb'), mixed: Buffer.from('a\r\nb\nc\r\n'), 'lone cr': Buffer.from('a\rb\rc'), 'cr cr lf': Buffer.from('a\r\r\nb'),
  'crlf many': Buffer.from('a\r\n\r\n\r\n'), decomposed: Buffer.from('cafe\u0301 é\n'), emoji: Buffer.from('👩‍👩‍👧 𝒳\n'), 'utf8 bom': Buffer.from('\ufeffhi\n'), 'double bom': Buffer.from('\ufeff\ufeffhi\n'), 'greek utf8': Buffer.from('µ = 0.5, κ, α\n'),
  'utf16le bom': iconv.encode('Café 😀\r\nx\r\n','utf16le',{addBOM:true}), 'utf16be bom': iconv.encode('Café 😀\n','utf16be',{addBOM:true}),
  cp1252: iconv.encode(de,'cp1252'), 'sparse latin1': iconv.encode('plain english text line here\n'.repeat(30)+'café\n','latin1'), shiftjis: iconv.encode(jp,'shiftjis'), eucjp: iconv.encode(jp,'eucjp'), gbk: iconv.encode(zh,'gbk'), gb18030: iconv.encode(zh,'gb18030'), big5: iconv.encode(tw,'big5'), euckr: iconv.encode(kr,'euckr'), cp1251: iconv.encode(ru,'cp1251'), koi8r: iconv.encode(ru,'koi8r'), 'cp1252 crlf': iconv.encode(de.replace(/\n/g,'\r\n'),'cp1252') }
async function main(){
const dir=fs.mkdtempSync(path.join(os.tmpdir(),'g-')), out:any[]=[]
for (const [name,b] of Object.entries(t)) for (const eol of ['lf','crlf'] as const) for (const norm of [false,true]) for (const trim of [0,1,2,3]) {
  if ((eol==='crlf'||norm||trim!==2) && b.length>200) continue
  const f=path.join(dir,'a.md'); fs.writeFileSync(f,b)
  const d=await loadMarkdownFile(f,eol,true,trim,norm); const edited=d.markdown+'x\n\n'
  const save=async(m:string)=>{await writeMarkdownFile(f,adjustTrailingNewlines(m,d.trimTrailingNewline),d as any); return fs.readFileSync(f).toString('base64')}
  out.push({name,eol,normalize:norm,trim,input:b.toString('base64'),text:d.markdown,encoding:d.encoding.encoding,bom:!!d.encoding.isBom,mixed:d.isMixedLineEndings,savedUnchanged:await save(d.markdown),savedEdited:await save(edited)})
}
fs.writeFileSync(process.argv[2],JSON.stringify(out,null,1)); console.log(out.length, [...new Set(out.map(o=>o.name+'→'+o.encoding))].join(' | '))
}
main()
