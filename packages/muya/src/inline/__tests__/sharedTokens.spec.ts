// @vitest-environment happy-dom

import type Format from '../../block/base/format';
import { afterEach, describe, expect, it } from 'vitest';
import { Muya } from '../../muya';
import { parseInline } from '../parser/lexer';
import { readInline } from '../parser/sharedTokens';

const instances: Muya[] = [];

afterEach(() => {
    for (const muya of instances.splice(0)) {
        muya.destroy();
        muya.domNode.remove();
    }
});

function boot(markdown: string) {
    const host = document.createElement('div');
    document.body.appendChild(host);
    const muya = new Muya(host, { markdown });
    instances.push(muya);
    muya.init();
    return { muya, block: muya.editor.scrollPage!.firstContentInDescendant() as Format };
}

describe('shared inline tokens', () => {
    it('returns one result for equal requests and another for different features, profiles or labels', () => {
        const labels = new Map();
        const tokens = readInline('x^2^', { labels, options: { superSubScript: true } });
        expect(readInline('x^2^', { labels, options: { superSubScript: true } })).toBe(tokens);
        expect(readInline('x^2^', { labels, options: { superSubScript: false } })).not.toBe(tokens);
        expect(readInline('x^2^', { labels: new Map(), options: { superSubScript: true } })).not.toBe(tokens);
        expect(readInline('x^2^', { labels, profile: 'inline', options: { superSubScript: true } })).not.toBe(tokens);
    });

    it('notices an option that is changed in place', () => {
        const { muya, block } = boot('a ==b== c\n');
        muya.options.highlightSyntax = false;
        expect(block.readFormats(5, 5)).toHaveLength(0);
        muya.options.highlightSyntax = true;
        expect(block.readFormats(5, 5)).toHaveLength(1);
    });

    const source = 'a **bold _both_** [link](u) `code` end';
    it.each(['strong', 'em', 'inline_code', 'link', 'clear'])('are not changed by the %s command', (type) => {
        const { muya, block } = boot(`${source}\n`);
        const { options } = muya;
        block.setCursor(4, 30, true);
        const tokens = readInline(source, { options });
        block.readFormats(4, 30);
        block.format(type);
        muya.flush();
        expect(readInline(source, { options })).toBe(tokens);
        expect(tokens).toEqual(parseInline(source, { options }));
    });

    it('are not changed by Backspace at the end of a format', () => {
        const { muya, block } = boot(`${source}\n`);
        const { options } = muya;
        const { labels } = muya.editor.inlineEngine;
        const offset = source.indexOf(' [');
        block.setCursor(offset, offset, true);
        const tokens = readInline(source, { labels, options });
        block.backspaceHandler(new KeyboardEvent('keydown', { key: 'Backspace' }));
        expect(block.text).toBe(source.replace('_** [', '_* ['));
        expect(readInline(source, { labels, options })).toBe(tokens);
        expect(tokens).toEqual(parseInline(source, { labels, options }));
    });
});
