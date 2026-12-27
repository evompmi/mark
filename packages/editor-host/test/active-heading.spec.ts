import { describe, expect, it } from 'vitest'
import { headingAbove } from '../src/activeHeading'

const page = (html: string) => {
  document.body.innerHTML = `<div class="mu-container">${html}</div>`
  return (selector: string) => headingAbove(document.querySelector(selector)!.firstChild)?.id ?? null
}

describe('headingAbove', () => {
  it('finds nothing above the first heading', () => {
    const above = page('<p id="p">text</p><h1 id="a">A</h1>')
    expect(above('#p')).toBeNull()
    expect(headingAbove(null)).toBeNull()
  })

  it('finds the nearest heading of any level, or the heading with the caret', () => {
    const above = page('<h1 id="a">A</h1><p id="p">1</p><h3 id="b">B</h3><p>2</p><p id="q">3</p><h2 id="c">C</h2>')
    expect(above('#p')).toBe('a')
    expect(above('#q')).toBe('b')
    expect(above('#c')).toBe('c')
  })

  it('starts from the outermost block, and leaves out headings that the outline leaves out', () => {
    const above = page(
      '<h1 id="a">A</h1><ul><li><h2 id="inList">B</h2><blockquote><p id="p">text</p></blockquote></li></ul>' +
      '<div><h1 id="inHtml">C</h1></div><p id="q">text</p>'
    )
    expect(above('#p')).toBe('a')
    expect(above('#inList')).toBe('a')
    expect(above('#q')).toBe('a')
  })

  it('takes the folded heading instead of the ones it hides', () => {
    const above = page(
      '<h1 id="a" class="mu-folded">A</h1><h2 class="mu-folded-content">B</h2>' +
      '<p class="mu-folded-content">1</p><p id="p">2</p>'
    )
    expect(above('#p')).toBe('a')
  })

  it('ignores places outside the document', () => {
    page('<h1>A</h1>')
    document.body.insertAdjacentHTML('beforeend', '<p id="outside">text</p>')
    expect(headingAbove(document.querySelector('#outside'))).toBeNull()
  })
})
