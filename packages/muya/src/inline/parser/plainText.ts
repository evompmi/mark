import type { ILexState } from './frame';
import { AUTO_LINK_BOUNDARY } from './autoLink';

// Every extended autolink (www., scheme and e-mail) contains one of these.
const AUTOLINK_SIGN = /@|www\.|:\/\//;

// Characters that start no token other than an extended autolink.
const PLAIN_TEXT = /^(?:[\p{L}\p{N},.;'"()?%]| (?=[\p{L}\p{N}]))+/u;
// The same without the ones an autolink can follow, see `AUTO_LINK_BOUNDARY`.
const PLAIN_WORD = /^[\p{L}\p{N},.;'")?%]+/u;

export function mayHoldAutolink({ allowAutolinks, src }: ILexState): boolean {
    return allowAutolinks && AUTOLINK_SIGN.test(src);
}

/** The text ahead, possibly empty, that no inline rule needs to look at. */
export function matchPlainText({ src, pos, window }: ILexState, autolinks: boolean): string {
    if (!autolinks)
        return PLAIN_TEXT.exec(src)?.[0] ?? '';

    const index = window.local(pos);
    if (index === 0 || AUTO_LINK_BOUNDARY.test(window.source[index - 1]))
        return '';

    return PLAIN_WORD.exec(src)?.[0] ?? '';
}
