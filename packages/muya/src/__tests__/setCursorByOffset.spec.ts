// @vitest-environment happy-dom

import type { ISelectionEndpoint } from '../selection/types';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Muya } from '../muya';
import { injectSentinels, resolveSentinelCursor } from '../selection/offsetCursor';
import { contentPath } from '../selection/state';
import { SelectionType } from '../selection/types';

// PARITY (gap PG2): the source-code -> WYSIWYG handoff carries only a
// CodeMirror `{ line, ch }` index cursor. `setCursorByOffset` reproduces the
// legacy muyajs index->block-key cursor conversion (sentinel injection + tree
// walk) so the WYSIWYG caret lands on the block the source-mode cursor was in.

const bootedHosts: HTMLElement[] = [];
let originalVersion: string | undefined;
let hadVersion = false;

beforeEach(() => {
    hadVersion = 'MUYA_VERSION' in window;
    originalVersion = window.MUYA_VERSION;
    window.MUYA_VERSION = 'test';
});

afterEach(() => {
    while (bootedHosts.length) {
        const host = bootedHosts.pop()!;
        host.remove();
    }
    if (hadVersion)
        window.MUYA_VERSION = originalVersion as string;
    else
        delete (window as Partial<Window>).MUYA_VERSION;
});

function bootMuya(markdown: string): Muya {
    const host = document.createElement('div');
    document.body.appendChild(host);
    const muya = new Muya(host, { markdown } as ConstructorParameters<typeof Muya>[1]);
    muya.init();
    bootedHosts.push(muya.domNode);
    return muya;
}

describe('muya.setCursorByOffset() (PG2)', () => {
    it('PG2: maps a source-mode {line, ch} cursor onto the matching paragraph block', async () => {
        const muya = bootMuya('first para\n\nsecond para\n\nthird para here\n');
        // Line 4 = "third para here" (lines: 0 first, 1 blank, 2 second, 3 blank, 4 third).
        const restored = muya.setCursorByOffset({
            anchor: { line: 4, ch: 6 },
            focus: { line: 4, ch: 6 },
        });
        expect(restored).toBe(true);

        await vi.waitFor(() => {
            const sel = muya.editor.selection.getTextSelection();
            expect(sel).not.toBeNull();
            expect(sel!.anchor.block.text).toBe('third para here');
            expect(sel!.anchor.offset).toBe(6);
        });
        // The document content is left clean (no sentinel residue).
        expect(muya.getMarkdown()).not.toContain('mUyAcUrSoR');
        expect(muya.getMarkdown().trim()).toBe('first para\n\nsecond para\n\nthird para here');
    });

    it('PG2: maps a cursor inside a heading block', async () => {
        const muya = bootMuya('# Title\n\nbody text\n');
        const restored = muya.setCursorByOffset({
            anchor: { line: 0, ch: 4 }, // inside "# Title" (after "# Ti")
            focus: { line: 0, ch: 4 },
        });
        expect(restored).toBe(true);
        await vi.waitFor(() => {
            const sel = muya.editor.selection.getTextSelection();
            // This engine keeps the `# ` marker in the heading content block's
            // text, so the caret lands at offset 4 of "# Title".
            expect(sel!.anchor.block.text).toBe('# Title');
            expect(sel!.anchor.offset).toBe(4);
        });
    });

    it('PG2: resolves a non-collapsed selection within a block to the right offsets', () => {
        // Asserted at the resolver level: happy-dom does not preserve a
        // non-collapsed DOM range across the contenteditable re-render, so the
        // DOM-readback `getSelection()` would collapse it (works in Chromium).
        // The resolver is what computes the sentinel-free anchor/focus offsets.
        const muya = bootMuya('hello world\n');
        const sentinelMarkdown = injectSentinels(muya.getMarkdown(), {
            anchor: { line: 0, ch: 0 },
            focus: { line: 0, ch: 5 },
        });
        expect(sentinelMarkdown).not.toBeNull();
        const cursor = resolveSentinelCursor(muya.editor.jsonState.markdownToState(sentinelMarkdown!));
        expect(cursor).not.toBeNull();
        expect(cursor!.anchor!.offset).toBe(0);
        expect(cursor!.focus!.offset).toBe(5);
        // Both endpoints resolve to the same block (same path).
        expect(cursor!.anchor.path).toEqual(cursor!.focus.path);
    });

    it('PG2: returns false and leaves the document intact for a stale line', () => {
        const muya = bootMuya('only line\n');
        const restored = muya.setCursorByOffset({
            anchor: { line: 99, ch: 0 },
            focus: { line: 99, ch: 0 },
        });
        expect(restored).toBe(false);
        expect(muya.getMarkdown().trim()).toBe('only line');
    });

    it('PG2: returns false for a null cursor', () => {
        const muya = bootMuya('text\n');
        expect(muya.setCursorByOffset({ anchor: null, focus: null })).toBe(false);
    });

    it('PG2: preserves the undo history across the internal setContent rebuild', async () => {
        const muya = bootMuya('alpha\n');
        // Seed a non-empty undo stack so we can detect a clobber. The text-setter
        // op flushes to the history on the next frame (JSONState._emitStateChange).
        const first = muya.editor.scrollPage!.firstContentInDescendant()!;
        first.setCursor(5, 5, true);
        muya.editor.activeContentBlock = first;
        first.text = 'alpha beta';
        await vi.waitFor(() => {
            expect(muya.getHistory().stack.undo.length).toBeGreaterThan(0);
        });
        const before = muya.getHistory();

        const restored = muya.setCursorByOffset({
            anchor: { line: 0, ch: 3 },
            focus: { line: 0, ch: 3 },
        });
        expect(restored).toBe(true);

        // The undo stack survives the caret-restore (setContent would otherwise
        // have cleared it).
        const after = muya.getHistory();
        expect(after.stack.undo.length).toBe(before.stack.undo.length);
    });

    // Finds the cursor by rendering the document with the markers in it.
    function setCursorByRendering(muya: Muya, line: number, start: number, end: number): boolean {
        const markdown = muya.getMarkdown();
        const marked = injectSentinels(markdown, { anchor: { line, ch: start }, focus: { line, ch: end } })!;
        muya.setContent(marked);
        const hits = ['mUyAcUrSoRzZqAnChOr9x7kPvWb', 'mUyAcUrSoRzZqFoCuS4t2nDhGj'].map((marker) => {
            let hit: ISelectionEndpoint | null = null;
            muya.editor.scrollPage!.depthFirstTraverse((block) => {
                if (hit || !block.isContent())
                    return;
                const markers = /mUyAcUrSoRzZq(?:AnChOr9x7kPvWb|FoCuS4t2nDhGj)/g;
                const offset = block.text.indexOf(marker);
                if (offset >= 0)
                    hit = { path: contentPath(block), offset: block.text.slice(0, offset).replace(markers, '').length };
            });
            return hit;
        });
        muya.setContent(markdown);
        const anchor = hits[0] ?? hits[1];
        const focus = hits[1] ?? hits[0];
        return !!anchor && !!focus && muya.setSelection({ kind: SelectionType.TEXT, anchor, focus });
    }

    it('gives the same result as rendering the document with markers, at every position', () => {
        const markdown = [
            '# Title',
            'Some **bold** text\nand more',
            '- one\n  - [ ] two\n\n    three\n1. four',
            '> quoted\n> > deeper',
            '| a | b |\n| --- | --- |\n| c | d |',
            '```js\nlet a\n\nlet b\n```',
            '$$\nx^2\n$$',
            '<div>\nhtml\n</div>',
            'Setext\n===',
            '---',
            '[x]: https://example.com',
            'last',
        ].join('\n\n');
        const muya = bootMuya(markdown);
        const reference = bootMuya(markdown);
        const lines = muya.getMarkdown().split('\n');
        let resolved = 0;
        for (const [line, { length }] of lines.entries()) {
            for (let ch = 0; ch <= length; ch++) {
                const end = Math.min(ch + 2, length);
                const expected = setCursorByRendering(reference, line, ch, end);
                const actual = muya.setCursorByOffset({ anchor: { line, ch }, focus: { line, ch: end } });
                const place = `line ${line}, character ${ch}`;
                expect(actual, place).toBe(expected);
                expect(muya.getSelectionState(), place).toEqual(reference.getSelectionState());
                resolved += Number(actual);
            }
        }
        expect(resolved).toBeGreaterThan(100);
        expect(muya.getState()).toEqual(reference.getState());
    }, 30_000);

    it('keeps the blocks of the document', () => {
        const muya = bootMuya('one\n\ntwo');
        const blocks = [...muya.editor.scrollPage!.children.iterator()];
        expect(muya.setCursorByOffset({ anchor: { line: 2, ch: 1 }, focus: { line: 2, ch: 1 } })).toBe(true);
        expect([...muya.editor.scrollPage!.children.iterator()]).toEqual(blocks);
    });

    it('resolves against the written document when Markdown cannot express the state', () => {
        const muya = bootMuya('');
        muya.setContent([
            { name: 'paragraph', text: 'one' },
            { name: 'paragraph', text: '' },
            { name: 'paragraph', text: '' },
            { name: 'paragraph', text: 'two' },
        ]);
        const line = muya.getMarkdown().split('\n').indexOf('two');
        expect(muya.setCursorByOffset({ anchor: { line, ch: 2 }, focus: { line, ch: 2 } })).toBe(true);
        const { block, offset } = muya.editor.selection.getTextSelection()!.anchor;
        expect([block.text, offset]).toEqual(['two', 2]);
    });

    it('keeps an edit that is not committed yet', () => {
        const muya = bootMuya('one\n\ntwo');
        muya.editor.scrollPage!.firstContentInDescendant()!.text = 'edited';
        muya.setCursorByOffset({ anchor: { line: 2, ch: 1 }, focus: { line: 2, ch: 1 } });
        expect(muya.getMarkdown().trim()).toBe('edited\n\ntwo');
    });
});
