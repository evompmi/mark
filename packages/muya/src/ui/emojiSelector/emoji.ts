import type { IEmoji } from '../../config/emojis';
import Fuse from 'fuse.js';
import getEmojis from '../../config/emojis';

let emojisForSearch: Record<string, IEmoji[]> | undefined;

function emojisByCategory(): Record<string, IEmoji[]> {
    if (!emojisForSearch) {
        emojisForSearch = {};
        for (const emoji of getEmojis())
            (emojisForSearch[emoji.category] ??= []).push(emoji);
    }

    return emojisForSearch;
}

class Emoji {
    // cache key is the search text, and the value is search results by category.
    private _cache: Map<string, Record<string, IEmoji[]>> = new Map();

    search(text: string): Record<string, IEmoji[]> {
        const { _cache: cache } = this;
        if (cache.has(text))
            return cache.get(text)!;

        const groups = emojisByCategory();
        const result: Record<string, IEmoji[]> = {};

        Object.keys(groups).forEach((category) => {
            const fuse = new Fuse(groups[category], {
                includeScore: true,
                keys: ['aliases', 'tags'],
            });
            const list = fuse.search(text).map(i => i.item);
            if (list.length)
                result[category] = list;
        });
        cache.set(text, result);

        return result;
    }

    destroy() {
        return this._cache.clear();
    }
}

export default Emoji;
