// Muya puts this class on blocks inside a folded section.
const FOLDED = 'mu-folded-content'

/**
 * The top-level heading whose section contains `node`, which can be the heading itself.
 * Skips headings that a fold hides. Reads no layout, because this runs with every key.
 */
export const headingAbove = (node: Node | null): Element | null => {
  const inside = node instanceof Element ? node : node?.parentElement
  let block = inside?.closest('.mu-container > *') ?? null
  while (block && !(/^H[1-6]$/.test(block.tagName) && !block.classList.contains(FOLDED))) {
    block = block.previousElementSibling
  }
  return block
}
