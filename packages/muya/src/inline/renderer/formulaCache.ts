// About 400 long to 5000 short formulas; a string this size takes up to 4 MB.
export const MAX_FORMULA_CACHE_LENGTH = 2_000_000;

/** Rendered formulas as HTML text, dropping the least recently used ones over the size limit. */
export class FormulaCache {
    private _entries = new Map<string, string>();
    private _length = 0;

    get(key: string): string | undefined {
        const html = this._entries.get(key);
        if (html !== undefined) {
            this._entries.delete(key);
            this._entries.set(key, html);
        }
        return html;
    }

    set(key: string, html: string): void {
        this._delete(key);
        this._entries.set(key, html);
        this._length += key.length + html.length;
        for (const oldest of this._entries.keys()) {
            if (this._length <= MAX_FORMULA_CACHE_LENGTH)
                break;
            this._delete(oldest);
        }
    }

    clear(): void {
        this._entries.clear();
        this._length = 0;
    }

    private _delete(key: string): void {
        const html = this._entries.get(key);
        if (html === undefined)
            return;
        this._entries.delete(key);
        this._length -= key.length + html.length;
    }
}
