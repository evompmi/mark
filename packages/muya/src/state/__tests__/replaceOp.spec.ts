// @vitest-environment happy-dom

import { describe, expect, it } from 'vitest';
import { bootMuya, useMuyaHarness } from '../../__tests__/muyaHarness';
import { commonEnds, equalStates } from '../equalStates';

useMuyaHarness();

const BLOCKS = Array.from({ length: 40 }, (_, i) => `Paragraph ${i} with *some* text.`);

function edited(start: number, removed: number, ...inserted: string[]): string {
    const blocks = [...BLOCKS];
    blocks.splice(start, removed, ...inserted);
    return blocks.join('\n\n');
}

describe('whole-document replacement operation', () => {
    it('holds only the inserted block after an insertion at the top', () => {
        const muya = bootMuya(BLOCKS.join('\n\n'));
        const op = muya.editor.jsonState.buildReplaceOp(edited(0, 0, 'New'));
        expect(op).toEqual([0, { i: { name: 'paragraph', text: 'New' } }]);
    });

    it.each([0, 20, 39])('undoes and redoes an insertion, a deletion and a replacement at block %i', (at) => {
        const before = BLOCKS.join('\n\n');
        const targets = [
            edited(at, 0, 'New', '# Heading'),
            edited(at, 1),
            edited(at, 1, '- other\n- kind'),
            edited(at, 1, 'one', 'two', 'three'),
            edited(at - 1, 2, 'fewer'),
        ];
        for (const target of targets) {
            const muya = bootMuya(before);
            const original = muya.getState();
            expect(muya.replaceContent(target)).toBe(true);
            const replaced = muya.getState();
            expect(replaced).toEqual(muya.editor.jsonState.markdownToState(target));
            muya.undo();
            expect(muya.getState()).toEqual(original);
            muya.redo();
            expect(muya.getState()).toEqual(replaced);
        }
    });

    it('handles a run of equal blocks and an emptied document', () => {
        const muya = bootMuya('same\n\nsame\n\nsame');
        for (const target of ['same', 'same\n\nsame\n\nsame\n\nsame', '']) {
            const before = muya.getState();
            muya.replaceContent(target);
            expect(muya.getState()).toEqual(muya.editor.jsonState.markdownToState(target));
            const after = muya.getState();
            muya.undo();
            expect(muya.getState()).toEqual(before);
            muya.redo();
            expect(muya.getState()).toEqual(after);
        }
    });
});

describe('state comparison', () => {
    it('ignores key order, but not values or lengths', () => {
        expect(equalStates({ a: 1, b: [1, { c: 2 }] }, { b: [1, { c: 2 }], a: 1 })).toBe(true);
        expect(equalStates({ a: 1 }, { a: 1, b: null })).toBe(false);
        expect(equalStates([1], [1, 2])).toBe(false);
        expect(equalStates([], {})).toBe(false);
    });

    it('never counts a block in both runs', () => {
        expect(commonEnds(['x', 'x'], ['x', 'x', 'x'])).toEqual({ head: 2, tail: 0 });
        expect(commonEnds(['a', 'b', 'c'], ['a', 'c'])).toEqual({ head: 1, tail: 1 });
    });
});
