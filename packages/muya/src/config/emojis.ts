import data from './emojis.json?raw';

export interface IEmoji {
    emoji: string;
    description: string;
    category: string;
    /** Names between the colons; the first is the one the picker inserts. */
    aliases: string[];
    tags: string[];
    skin_tones?: boolean;
}

let emojis: IEmoji[] | undefined;

// As a module of literals, or parsed at startup, this table costs every page many megabytes in WebKit.
export default function getEmojis(): IEmoji[] {
    emojis ??= JSON.parse(data) as IEmoji[];
    return emojis;
}
