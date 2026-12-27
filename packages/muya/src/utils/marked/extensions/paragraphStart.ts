/**
 * The part of `src` where a block extension can cut the current paragraph short.
 * Marked asks for every paragraph and passes the rest of the document, so
 * searching past the blank line that ends the paragraph makes parsing quadratic.
 */
export function restOfParagraph(src: string): string {
    const blankLine = /\n *\n/.exec(src);
    return blankLine ? src.slice(0, blankLine.index + 1) : src;
}
