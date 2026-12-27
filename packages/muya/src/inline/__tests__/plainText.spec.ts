import type { IInlineFeatures } from '../parser/types';
import { describe, expect, it, vi } from 'vitest';
import { parseInline } from '../parser/lexer';

const skipping = vi.hoisted(() => ({ enabled: true }));

vi.mock('../parser/plainText', async (importOriginal) => {
    const original = await importOriginal<typeof import('../parser/plainText')>();
    return {
        ...original,
        matchPlainText: (...args: Parameters<typeof original.matchPlainText>) =>
            skipping.enabled ? original.matchPlainText(...args) : '',
    };
});

const FEATURES: (keyof IInlineFeatures)[] = [
    'cjkEmphasis',
    'superSubScript',
    'footnote',
    'texMathDollars',
    'texMathGfm',
    'texMathSingleBackslash',
    'texMathDoubleBackslash',
    'highlightSyntax',
    'inlineDiff',
];

const PIECES = [
    ...'aZ9é漢 \n\t.,;:\'"()?%!-+=*_~^$`[]{}<>\\/&#@|',
    ...['😀', '\uD83D', '\uDE00', '٣', '\u00A0', '  \n', '\\\n', '==', '**', '~~', '$$', '\\(', '\\)', '\\\\[', '\\\\]', '{+', '+}', '[-', '-]'],
    ...['www.', 'www.ex.com', 'http://', 'https://ex.com/a_b', 'ftp://ex.org', 'a.b@ex.com', '<me@ex.com>', '<https://ex.com>', 'Www.ex.com'],
    ...[':smile:', '12:00', '^2^', '~2~', '[^1]', '[a](b)', '![a](b "c")', '[ref]', '[a][ref]', '&amp;', '<b>x</b>', '<!-- c -->', '# ', ' ##', 'word', 'don\'t'],
];

function randomSource(seed: number) {
    let state = seed;
    return (limit: number) => {
        state = (Math.imul(state, 1103515245) + 12345) & 0x7FFFFFFF;
        return (state >> 8) % limit;
    };
}

function parseBothWays(source: string, options: Partial<IInlineFeatures>) {
    const labels = new Map([['ref', { href: 'https://ref.example', title: '' }]]);
    const parse = (enabled: boolean) => {
        skipping.enabled = enabled;
        return parseInline(source, { labels, options });
    };
    return [parse(true), parse(false)];
}

describe('plain text skipped by the inline lexer', () => {
    it.each([
        'mail a.b@ex.com now',
        '(a.b@ex.com) x',
        'x_a@ex.com',
        'xa@ex.com',
        'see www.ex.com.',
        'seewww.ex.com',
        'go to https://ex.com/a(b), then',
        '[www.ex.com](u) www.ex.com',
        '**www.ex.com** a:smile: :smile:',
        'H~2~O x^2^ a[^1] note[^1]',
        '# title ##',
        'end  \nnext',
        'end \nnext',
        '漢字www.ex.com 漢字 https://ex.com',
    ])('reads %j the same', (source) => {
        const options = Object.fromEntries(FEATURES.map(name => [name, true]));
        const [skipped, scanned] = parseBothWays(source, options);
        expect(skipped).toEqual(scanned);
    });

    it('reads random text the same under every combination of features', () => {
        const random = randomSource(20261227);
        for (let i = 0; i < 6000; i++) {
            const source = Array.from({ length: 1 + random(14) }, () => PIECES[random(PIECES.length)]).join('');
            const combination = i % 2 ** FEATURES.length;
            const options = Object.fromEntries(FEATURES.map((name, bit) => [name, (combination >> bit & 1) === 1]));
            const [skipped, scanned] = parseBothWays(source, options);
            expect(skipped, JSON.stringify({ source, options })).toEqual(scanned);
        }
    });
});
