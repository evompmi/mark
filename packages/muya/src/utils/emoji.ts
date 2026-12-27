import { CLASS_NAMES } from '../config';
import getEmojis from '../config/emojis';

export function validEmoji(text: string) {
    return getEmojis().find((emoji) => {
        return emoji.aliases.includes(text);
    });
}

export function checkEditEmoji(node: HTMLElement) {
    if (node && node.classList.contains(CLASS_NAMES.MU_EMOJI_MARKED_TEXT))
        return node;

    return false;
}
