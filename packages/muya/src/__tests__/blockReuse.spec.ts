// @vitest-environment happy-dom

import type { Muya } from '../muya';
import type { IMuyaOptions } from '../types';
import { describe, expect, it } from 'vitest';
import { CLASS_NAMES } from '../config';
import { SelectionType } from '../selection/types';
import { bootMuya, useMuyaHarness } from './muyaHarness';

useMuyaHarness();

const blockNodes = (muya: Muya) => [...muya.editor.scrollPage!.domNode!.children];

// Element ids are unique per block, so two trees of the same document differ in them.
function html(muya: Muya): string {
    return muya.editor.scrollPage!.domNode!.innerHTML.replace(/ (?:id|for|data-id|aria-\w+)="[^"]*"/g, '');
}

function expectFresh(muya: Muya) {
    const fresh = bootMuya('');
    fresh.setOptions({ ...muya.options } as Partial<IMuyaOptions>);
    fresh.setContent(muya.getState());
    muya.setSelection(null);
    fresh.setSelection(null);
    expect(html(muya)).toBe(html(fresh));
    const states = [...muya.editor.scrollPage!.children.iterator()].map(block => block.isParent() && block.getState());
    expect(states).toEqual(muya.getState());
}

function select(muya: Muya, block: number, offset: number) {
    const endpoint = { path: [block, 'text'], offset };
    expect(muya.setSelection({ kind: SelectionType.TEXT, anchor: endpoint, focus: endpoint })).toBe(true);
}

describe('blocks kept when the document is replaced', () => {
    it.each([
        ['a changed block', 'a\n\nB\n\nc', [0, 2]],
        ['an inserted block', 'a\n\nx\n\nb\n\nc', [0, 1, 2]],
        ['a removed block', 'a\n\nc', [0, 2]],
        ['an appended block', 'a\n\nb\n\nc\n\nd', [0, 1, 2]],
    ])('keeps every other node for %s, through undo and redo', (_, target, kept) => {
        const muya = bootMuya('a\n\nb\n\nc');
        muya.setSelection(null);
        const nodes = blockNodes(muya);
        for (const step of [() => muya.replaceContent(target), () => muya.undo(), () => muya.redo()]) {
            step();
            for (const index of kept)
                expect(blockNodes(muya)).toContain(nodes[index]);
            expectFresh(muya);
        }
    });

    it('redraws links when their definition changes', () => {
        const muya = bootMuya('See [a link][x].\n\nmiddle\n\n[x]: https://one.example');
        muya.replaceContent('See [a link][x].\n\nmiddle\n\n[x]: https://two.example');
        expect(html(muya)).toContain('https://two.example');
        expectFresh(muya);
        muya.replaceContent('See [a link][x].\n\nmiddle');
        expectFresh(muya);
        muya.undo();
        expectFresh(muya);
    });

    it('redraws links left stale by an edit that removed and restored a definition', () => {
        const muya = bootMuya('See [a link][x].\n\nmiddle\n\n[x]: https://one.example');
        const { scrollPage } = muya.editor;
        const definition = scrollPage!.lastContentInDescendant()!;
        definition.text = 'gone';
        definition.update();
        muya.flush();
        scrollPage!.firstContentInDescendant()!.update();
        definition.text = '[x]: https://one.example';
        definition.update();
        muya.flush();
        muya.replaceContent('See [a link][x].\n\nchanged\n\n[x]: https://one.example');
        expectFresh(muya);
    });

    it('matches a fresh document with footnotes', () => {
        const muya = bootMuya('');
        muya.setOptions({ footnote: true });
        muya.setContent('One[^1]\n\nmiddle\n\n[^1]: Note');
        muya.replaceContent('One[^1]\n\nchanged[^2]\n\n[^1]: Note\n\n[^2]: Other');
        expectFresh(muya);
        muya.undo();
        expectFresh(muya);
    });

    it('applies options set without a redraw', () => {
        const muya = bootMuya('H~2~O\n\nb');
        muya.setOptions({ superSubScript: !muya.options.superSubScript });
        muya.replaceContent('H~2~O\n\nc');
        expectFresh(muya);
    });

    it('drops the markers and active style of the old selection', async () => {
        const muya = bootMuya('**bold** one\n\ntwo\n\nthree');
        muya.focus();
        select(muya, 0, 4);
        await new Promise(resolve => requestAnimationFrame(() => resolve(null)));
        muya.replaceContent('**bold** one\n\nchanged\n\nthree', null);
        select(muya, 2, 1);
        await new Promise(resolve => requestAnimationFrame(() => resolve(null)));
        const active = blockNodes(muya).map(node => node.classList.contains(CLASS_NAMES.MU_ACTIVE));
        expect(active).toEqual([false, false, true]);
        muya.setSelection(null);
        await new Promise(resolve => requestAnimationFrame(() => resolve(null)));
        expectFresh(muya);
    });

    it('keeps the selection in an unchanged block, also after undo', () => {
        const muya = bootMuya('one\n\ntwo\n\nthree');
        select(muya, 2, 3);
        muya.replaceContent('one\n\nchanged\n\nthree');
        const selection = muya.editor.selection.getTextSelection();
        expect(selection?.anchor).toMatchObject({ path: [2, 'text'], offset: 3 });
        expect(muya.isBlockInDocument(selection!.anchor.block)).toBe(true);
        muya.undo();
        expect(muya.editor.selection.getTextSelection()?.anchor).toMatchObject({ path: [2, 'text'], offset: 3 });
    });

    it('refreshes search highlights and removes them when the search ends', () => {
        const muya = bootMuya('word one\n\nword two\n\nword three');
        muya.search('word', { selectHighlight: false });
        muya.replaceContent('word one\n\nword two word\n\nword three');
        const { searchModule } = muya.editor;
        expect(searchModule.matches).toHaveLength(4);
        for (const { block } of searchModule.matches)
            expect(muya.isBlockInDocument(block)).toBe(true);
        muya.search('');
        expect(muya.domNode.querySelector(`.${CLASS_NAMES.MU_HIGHLIGHT}, .${CLASS_NAMES.MU_SELECTION}`)).toBeNull();
        expectFresh(muya);
    });

    it('shows the section of a folded heading that is removed', () => {
        const muya = bootMuya('# One\n\ntext\n\n# Two\n\nlast');
        muya.setHeadingFoldState([{ path: [0], end: 1 }]);
        expect(muya.domNode.querySelector(`.${CLASS_NAMES.MU_FOLDED_CONTENT}`)).not.toBeNull();
        muya.replaceContent('text\n\n# Two\n\nlast');
        expect(muya.domNode.querySelector(`.${CLASS_NAMES.MU_FOLDED_CONTENT}`)).toBeNull();
        expectFresh(muya);
    });
});
