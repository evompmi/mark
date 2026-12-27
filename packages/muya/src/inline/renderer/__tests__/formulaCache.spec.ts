import { describe, expect, it } from 'vitest';
import { FormulaCache, MAX_FORMULA_CACHE_LENGTH } from '../formulaCache';

describe('formula cache', () => {
    it('drops the least recently used formulas over the limit', () => {
        const cache = new FormulaCache();
        const html = 'x'.repeat(Math.floor(MAX_FORMULA_CACHE_LENGTH / 3) - 1);
        for (const key of ['a', 'b', 'c'])
            cache.set(key, html);
        expect(cache.get('a')).toBe(html);
        cache.set('d', html);
        expect(cache.get('b')).toBeUndefined();
        for (const key of ['a', 'c', 'd'])
            expect(cache.get(key)).toBe(html);
    });

    it('counts a replaced formula once', () => {
        const cache = new FormulaCache();
        const html = 'x'.repeat(MAX_FORMULA_CACHE_LENGTH / 4);
        cache.set('a', html);
        for (let i = 0; i < 10; i++)
            cache.set('b', html);
        expect(cache.get('a')).toBe(html);
    });

    it('does not keep a formula larger than the limit', () => {
        const cache = new FormulaCache();
        cache.set('a', 'x'.repeat(MAX_FORMULA_CACHE_LENGTH + 1));
        expect(cache.get('a')).toBeUndefined();
        cache.set('b', 'y');
        expect(cache.get('b')).toBe('y');
    });
});
