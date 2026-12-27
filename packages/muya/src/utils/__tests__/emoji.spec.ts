import { describe, expect, it } from 'vitest';
import getEmojis from '../../config/emojis';
import EmojiSearch from '../../ui/emojiSelector/emoji';
import { validEmoji } from '../emoji';

describe('emoji data', () => {
    it('has the fields of `IEmoji` in every entry', () => {
        const emojis = getEmojis();
        expect(emojis).toHaveLength(1812);
        const isText = (value: unknown) => typeof value === 'string' && value !== '';
        const invalid = emojis.filter(({ emoji, description, category, aliases, tags, skin_tones: skinTones }) =>
            !isText(emoji) || !isText(description) || !isText(category)
            || aliases.length === 0 || !aliases.every(isText) || !tags.every(isText)
            || !['undefined', 'boolean'].includes(typeof skinTones));
        expect(invalid).toEqual([]);
    });

    it('is parsed only once', () => {
        expect(getEmojis()).toBe(getEmojis());
    });
});

describe('validEmoji', () => {
    it('finds an emoji by any of its aliases', () => {
        expect(validEmoji('smile')?.emoji).toBe('😄');
        expect(validEmoji('+1')?.emoji).toBe('👍');
        expect(validEmoji('thumbsup')).toBe(validEmoji('+1'));
    });

    it('needs a complete alias', () => {
        expect(validEmoji('smil')).toBeUndefined();
        expect(validEmoji('')).toBeUndefined();
    });
});

describe('emoji search', () => {
    it('groups the matches by category, in the order of the data', () => {
        const categories = [...new Set(getEmojis().map(({ category }) => category))];
        const result = new EmojiSearch().search('heart');
        const found = Object.keys(result);

        expect(found.length).toBeGreaterThan(1);
        expect(found).toEqual(categories.filter(category => found.includes(category)));
        for (const category of found)
            expect(result[category].every(emoji => emoji.category === category)).toBe(true);
    });

    it('searches aliases and tags, and gives nothing for nonsense', () => {
        const search = new EmojiSearch();
        expect(Object.values(search.search('smiley')).flat()[0].aliases).toContain('smiley');
        expect(Object.values(search.search('haha')).flat().some(({ tags }) => tags.includes('haha'))).toBe(true);
        expect(search.search('qqqqzzzzxxxx')).toEqual({});
    });
});
