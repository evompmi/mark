// @vitest-environment happy-dom

import type { ITaskListState } from '../../../../state/types';
import { describe, expect, it } from 'vitest';
import { bootMuya, useMuyaHarness } from '../../../../__tests__/muyaHarness';

useMuyaHarness();

const TASKS = '- [ ] parent\n  - [ ] child\n    - [x] grandchild\n- [x] second\n\n> - [ ] quoted\n';

describe('task list checkbox listeners', () => {
    it('leaves no registration behind when the document is replaced', () => {
        const muya = bootMuya('text');
        const baseline = muya.eventCenter.events.length;
        for (let i = 0; i < 3; i++) {
            muya.setContent(TASKS);
            muya.setContent('text');
        }
        expect(muya.eventCenter.events).toHaveLength(baseline);
    });

    it('still toggles a nested task on click', () => {
        const muya = bootMuya(TASKS);
        const checkbox = muya.domNode.querySelectorAll<HTMLInputElement>('input[type="checkbox"]')[1];
        // happy-dom's mouse events have no `x`.
        checkbox.dispatchEvent(Object.assign(new MouseEvent('click', { bubbles: true, cancelable: true }), { x: 0 }));
        muya.flush();
        const child = (muya.getState()[0] as ITaskListState).children[0].children[1] as ITaskListState;
        expect(child.children[0].meta.checked).toBe(true);
    });
});
