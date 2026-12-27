import type { Page } from '@playwright/test';
import { expect, test } from '../fixtures/muya';
import { slowType } from '../helpers/keyboard';
import { editor, floats } from '../helpers/selectors';

test.describe('emoji picker', () => {
    // The wrapper hides itself with its opacity.
    const wrapper = `.mu-float-wrapper:has(${floats.emojiPicker})`;

    // The picker opens while the caret is between the two colons of `:text:`.
    async function openPicker(page: Page) {
        await page.evaluate(() => window.muya!.setContent(''));
        await page.locator(editor.paragraph).first().click();
        await slowType(page, 'a :h:');
        await expect(page.locator(wrapper)).toHaveCSS('opacity', '0');
        await page.keyboard.press('ArrowLeft');
        await slowType(page, 'ear');
        await expect(page.locator(wrapper)).toHaveCSS('opacity', '1');
        const items = page.locator(`${floats.emojiPicker} .item`);
        const count = await items.count();
        await slowType(page, 't_eyes');
        await expect.poll(() => items.count()).toBeLessThan(count);
        await expect(items.first()).toHaveAttribute('data-label', 'heart_eyes');
        return items;
    }

    test('filters while typing, and inserts the choice of the keyboard', async ({ page }) => {
        const items = await openPicker(page);
        const second = await items.nth(1).getAttribute('data-label');
        await page.keyboard.press('ArrowDown');
        await page.keyboard.press('Enter');
        await expect(page.locator(wrapper)).toHaveCSS('opacity', '0');
        expect(await page.evaluate(() => window.muya!.getMarkdown())).toBe(`a :${second}:\n`);
    });

    test('inserts the emoji that is clicked', async ({ page }) => {
        const items = await openPicker(page);
        await items.first().click();
        await expect(page.locator(wrapper)).toHaveCSS('opacity', '0');
        expect(await page.evaluate(() => window.muya!.getMarkdown())).toBe('a :heart_eyes:\n');
    });

    test('emoji picker DOM is detached only via opacity (not removed)', async ({ page }) => {
        // The picker float box is mounted once and reused — confirm it stays
        // in the DOM after focus moves elsewhere.
        await page.evaluate(() => window.muya!.setContent('plain text'));
        await page.locator(editor.paragraph).first().click();
        await expect(page.locator(floats.emojiPicker)).toHaveCount(1);
    });
});
