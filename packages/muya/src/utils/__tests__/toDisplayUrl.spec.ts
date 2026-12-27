// @vitest-environment happy-dom

import { afterEach, describe, expect, it } from 'vitest';
import { toDisplayUrl } from '../fileUrl';

afterEach(() => {
    window.LOCAL_FILE_BASE = undefined;
});

describe('toDisplayUrl', () => {
    it('leaves file URLs alone unless the host replaces them', () => {
        expect(toDisplayUrl('file:///a/b.png')).toBe('file:///a/b.png');
    });

    it('moves only file URLs to the host scheme', () => {
        window.LOCAL_FILE_BASE = 'host-file://local';
        expect(toDisplayUrl('file:///a/b.png?mucache=1')).toBe('host-file://local/a/b.png?mucache=1');
        expect(toDisplayUrl('https://example.com/a.png')).toBe('https://example.com/a.png');
        expect(toDisplayUrl('data:image/png;base64,AA')).toBe('data:image/png;base64,AA');
    });
});
