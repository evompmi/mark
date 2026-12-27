// @vitest-environment happy-dom

import { describe, expect, it } from 'vitest';
import { bootMuya, useMuyaHarness } from '../../../../__tests__/muyaHarness';
import { restOfParagraph } from '../paragraphStart';

useMuyaHarness();

describe('block extensions right after a paragraph line', () => {
    it.each([
        ['math-block', '$$\nx\n$$'],
        ['footnote', '[^1]: Note'],
        ['block-quote', '>>>\nquoted\n>>>'],
    ])('finds a %s without a blank line, also in a later paragraph', (name, block) => {
        const muya = bootMuya('');
        muya.setOptions({ footnote: true, multilineBlockquote: true });
        muya.setContent(`one\ntwo\n${block}\n\nthree\n   \nfour\n${block}`);
        const names = muya.getState().map(state => state.name);
        expect(names).toEqual(['paragraph', name, 'paragraph', 'paragraph', name]);
    });

    it('stops at a line that is empty or holds only spaces', () => {
        expect(restOfParagraph('a\nb\n\nc')).toBe('a\nb\n');
        expect(restOfParagraph('a\n  \nc')).toBe('a\n');
        expect(restOfParagraph('a\nb')).toBe('a\nb');
        // A line of tabs continues the paragraph.
        expect(restOfParagraph('a\n\t\nb')).toBe('a\n\t\nb');
    });
});
