// @vitest-environment happy-dom

import { describe, expect, it } from 'vitest';
import { CLASS_NAMES } from '../../config';
import { getNodeAndOffset, getOffsetOfParagraph, getTextContent } from '../dom';

const HIDDEN = [CLASS_NAMES.MU_MATH_RENDER, CLASS_NAMES.MU_RUBY_RENDER];
const IMAGE = `<span class="${CLASS_NAMES.MU_INLINE_IMAGE}" data-raw="![a](b)"><span class="${CLASS_NAMES.MU_IMAGE_CONTAINER}"></span></span>`;

/** The definition that the lookup optimizes: all source text drawn before the node. */
function sourceLengthBefore(node: Node, paragraph: Node): number {
    let length = 0;
    for (let current = node; current !== paragraph; current = current.parentNode!) {
        for (let sibling = current.previousSibling; sibling; sibling = sibling.previousSibling)
            length += getTextContent(sibling, HIDDEN).length;
    }
    return length;
}

function randomSource(seed: number) {
    let state = seed;
    return (limit: number) => {
        state = (Math.imul(state, 1103515245) + 12345) & 0x7FFFFFFF;
        return (state >> 8) % limit;
    };
}

function randomHtml(random: (limit: number) => number, special: boolean, depth = 0): string {
    return Array.from({ length: 1 + random(4) }, () => {
        switch (random(special ? 8 : 5)) {
            case 0: return 'text';
            case 1: return '\n';
            case 2: return '<!--note-->';
            case 3: return '😀 a';
            case 4: return depth < 3 ? `<span>${randomHtml(random, special, depth + 1)}</span>` : 'z';
            case 5: return `<span class="${CLASS_NAMES.MU_MATH_RENDER}">formula</span>`;
            case 6: return `<span class="${CLASS_NAMES.MU_RUBY_RENDER}">ruby</span>`;
            default: return IMAGE;
        }
    }).join('');
}

function descendants(node: Node): Node[] {
    return [...node.childNodes].flatMap(child => [child, ...descendants(child)]);
}

describe('offset lookup in a rendered block', () => {
    it.each([['plain', false], ['projected', true]])('finds the source offset of every node in random %s blocks', (_, special) => {
        const random = randomSource(7);
        for (let i = 0; i < 300; i++) {
            const paragraph = document.createElement('span');
            paragraph.innerHTML = randomHtml(random, special);
            for (const node of descendants(paragraph))
                expect(getOffsetOfParagraph(node, paragraph), paragraph.innerHTML).toBe(sourceLengthBefore(node, paragraph));
        }
    });

    it('maps every offset of a plain block to a node and back', () => {
        const random = randomSource(11);
        for (let i = 0; i < 200; i++) {
            const paragraph = document.createElement('span');
            paragraph.innerHTML = randomHtml(random, false);
            const { length } = getTextContent(paragraph, HIDDEN);
            for (let offset = 0; offset <= length; offset++) {
                const place = getNodeAndOffset(paragraph, offset);
                if (place.node.nodeType === Node.TEXT_NODE)
                    expect(getOffsetOfParagraph(place.node, paragraph) + place.offset, paragraph.innerHTML).toBe(offset);
            }
        }
    });
});
