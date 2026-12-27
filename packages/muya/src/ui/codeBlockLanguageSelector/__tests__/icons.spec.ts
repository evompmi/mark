// @vitest-environment happy-dom
import type { Muya } from '../../../muya';
import { expect, it, vi } from 'vitest';
import EventCenter from '../../../event';
import fileIcons from '../../utils/fileIcons';
import { CodeBlockLanguageSelector } from '../index';

it('adds the icons to the open list once they have loaded', async () => {
    const eventCenter = new EventCenter();
    const domNode = document.createElement('div');
    document.body.append(domNode);
    const muya = { domNode, eventCenter, i18n: { t: (text: string) => text }, ui: { shownFloat: new Set() }, options: {} };
    const selector = new CodeBlockLanguageSelector(muya as unknown as Muya);
    const icons = () => selector.floatBox!.querySelectorAll('.icon-wrapper').length;

    eventCenter.emit('content-change', { block: { blockName: 'language-input', text: 'javascript', domNode } });
    expect(selector.floatBox!.querySelector('[data-label="javascript"]')).not.toBeNull();
    expect(fileIcons.isLoaded()).toBe(false);
    expect(icons()).toBe(0);

    await vi.waitFor(() => expect(icons()).toBeGreaterThan(0));
    selector.destroy();
});
