// @vitest-environment happy-dom

import katexCss from 'katex/dist/katex.css?inline';
import { describe, expect, it } from 'vitest';
import exportCss from '../../assets/styles/exportStyle.css?inline';
import { embedExportFonts } from '../embedExportFonts';

describe('embedExportFonts', () => {
    it('rewrites every @font-face src to an embedded woff2 data URI', () => {
        const out = embedExportFonts(katexCss);

        const faces = out.match(/@font-face\s*\{[^}]*\}/g) ?? [];
        expect(faces.length).toBe(20);
        for (const face of faces) {
            expect(face).toMatch(/src:\s*url\(data:font\/woff2;base64,[^)]+\)\s*format\("woff2"\);/);
        }
    });

    it('drops the now-broken relative font references and woff/ttf fallbacks', () => {
        const out = embedExportFonts(katexCss);

        expect(out).not.toMatch(/url\(\s*fonts\//);
        expect(out).not.toContain('format("woff")');
        expect(out).not.toContain('format("truetype")');
    });

    // As the production build writes them.
    it.each([
        ['a numeric weight', '@font-face{font-family:KaTeX_Main;src:url(/a.woff2)format("woff2");font-weight:700;font-style:normal}'],
        ['a font that is embedded already', '@font-face{font-family:KaTeX_Main;src:url(data:font/woff2;base64,AAAA)format("woff2");font-weight:700;font-style:normal}'],
        ['a source at the end', '@font-face{font-family:KaTeX_Main;font-weight:700;font-style:normal;src:url(/a.woff2)format("woff2")}'],
    ])('embeds the font of a minified rule with %s', (_, css) => {
        const bold = embedExportFonts(katexCss).match(/@font-face\s*\{[^}]*KaTeX_Main[^}]*\}/)![0].match(/url\([^)]*\)/)![0];
        const out = embedExportFonts(css);

        expect(out).toContain(`src: ${bold} format("woff2");`);
        expect(out.match(/url\(/g)).toHaveLength(1);
        expect(out).not.toMatch(/a\.woff2|AAAA\)/);
        expect(out).toContain('font-weight:700');
        expect(out.endsWith('}')).toBe(true);
    });

    it('leaves non @font-face css untouched', () => {
        const out = embedExportFonts('.katex { font-size: 1.21em; }');
        expect(out).toBe('.katex { font-size: 1.21em; }');
    });

    it('embeds the notation faces declared by the built-in export stylesheet', () => {
        const out = embedExportFonts(exportCss);
        const faces = out.match(/@font-face\s*\{[^}]*\}/g) ?? [];
        expect(faces).toHaveLength(2);
        for (const face of faces) {
            expect(face).toMatch(/src:\s*url\(data:font\/woff2;base64,[^)]+\)\s*format\("woff2"\);/);
        }
    });
});
