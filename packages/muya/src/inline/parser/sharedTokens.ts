import type { Token } from '../model/types';
import type { IInlineFeatures, IInlineParseOptions } from './types';
import { resolveInlineFeatures } from './features';
import { parseInline } from './lexer';

interface IEntry {
    source: string;
    profile: IInlineParseOptions['profile'];
    labels: IInlineParseOptions['labels'];
    features: string;
    tokens: Token[];
}

const FEATURE_NAMES = Object.keys(resolveInlineFeatures()) as (keyof IInlineFeatures)[];

// One keystroke parses the old and the new text under three combinations of profile and labels.
const CAPACITY = 6;
const entries: IEntry[] = [];

/**
 * `parseInline` for checks that only read. The tokens are shared between callers and must not
 * be changed, so code that rewrites text through its tokens needs its own `parseInline` call.
 */
export function readInline(source: string, { profile, labels, options }: IInlineParseOptions = {}): readonly Token[] {
    const resolved = resolveInlineFeatures(options);
    const features = FEATURE_NAMES.map(name => resolved[name]).join();
    const index = entries.findIndex(entry => entry.source === source && entry.profile === profile
        && entry.labels === labels && entry.features === features);
    const entry = index < 0
        ? { source, profile, labels, features, tokens: parseInline(source, { profile, labels, options }) }
        : entries.splice(index, 1)[0];
    entries.unshift(entry);
    entries.length = Math.min(entries.length, CAPACITY);
    return entry.tokens;
}
