import { CLASS_NAMES } from '../config';

// A trailing newline counts as an empty visible row. Count without allocating
// a match array because large code blocks update on every keystroke.
const LF = 10;

export function computeLineCount(text: string): number {
    let count = 1;
    for (let i = 0; i < text.length; i++) {
        if (text.charCodeAt(i) === LF)
            count++;
    }
    return count;
}

export const LINE_NUMBERS_ROWS_CLASS = 'mu-line-numbers-rows';

export function lineNumbersWrapperHTML(): string {
    return `<span class="${LINE_NUMBERS_ROWS_CLASS}" contenteditable="false" aria-hidden="true"></span>`;
}

// Update only the span-count delta; unchanged line counts preserve existing nodes.
export function syncLineNumbersSpans(wrapper: HTMLElement, count: number): void {
    let current = wrapper.childElementCount;
    while (current < count) {
        wrapper.appendChild(wrapper.ownerDocument.createElement('span'));
        current++;
    }
    while (current > count) {
        wrapper.lastElementChild!.remove();
        current--;
    }
}

// Viewport tops of the logical lines in `codeEl`, in order. Lines at the end
// with nothing to measure are left out.
function measureLineTops(codeEl: HTMLElement): number[] {
    const text = codeEl.textContent ?? '';

    const lineStarts: number[] = [0];
    for (let i = 0; i < text.length; i++) {
        if (text.charCodeAt(i) === LF)
            lineStarts.push(i + 1);
    }

    const walker = document.createTreeWalker(codeEl, NodeFilter.SHOW_TEXT);
    const range = document.createRange();
    const tops: number[] = [];

    let nodeStart = 0;
    let node = walker.nextNode() as Text | null;

    while (node !== null && tops.length < lineStarts.length) {
        const nodeEnd = nodeStart + node.data.length;

        // A line beginning at nodeEnd belongs to the next text node.
        while (tops.length < lineStarts.length && lineStarts[tops.length] < nodeEnd) {
            const offsetInNode = lineStarts[tops.length] - nodeStart;
            range.setStart(node, offsetInNode);
            // A caret position on an empty line has no client rect (#5294), so
            // an empty line is measured by its own newline.
            if (node.data.charCodeAt(offsetInNode) === LF)
                range.setEnd(node, offsetInNode + 1);
            else
                range.collapse(true);
            tops.push(range.getBoundingClientRect().top);
        }

        nodeStart = nodeEnd;
        node = walker.nextNode() as Text | null;
    }

    // The line after a final "\n" has no text of its own; CodeBlockContent
    // renders a trailing break there to give it a line box.
    const trailingBreak = codeEl.querySelector(`.${CLASS_NAMES.MU_TRAILING_BREAK}`);
    if (trailingBreak !== null && tops.length === lineStarts.length - 1)
        tops.push(trailingBreak.getBoundingClientRect().top);

    return tops;
}

interface ILineMeasurements {
    spans: HTMLElement[];
    tops: number[];
    lineHeight: number;
}

function measureLines(wrapper: HTMLElement, codeEl: HTMLElement): ILineMeasurements {
    const spans = Array.from(wrapper.children) as HTMLElement[];
    const tops = spans.length ? measureLineTops(codeEl) : [];
    const lineHeight = tops.length < spans.length
        ? Number.parseFloat(getComputedStyle(wrapper).lineHeight) || 24
        : 0;
    return { spans, tops, lineHeight };
}

function placeLineNumbers({ spans, tops, lineHeight }: ILineMeasurements): void {
    let top = 0;
    spans.forEach((span, i) => {
        // Anchor to the first text line, not the wrapper top, to cancel line-box leading.
        // Unmeasurable empty lines stack by line-height; the first stays at the gutter top.
        if (i < tops.length)
            top = tops[i] - tops[0];
        else if (i > 0)
            top += lineHeight;
        span.style.top = `${top}px`;
    });
}

// Align numbers to visual line tops in wrap mode. Call after layout.
export function repositionLineNumberSpans(
    wrapper: HTMLElement,
    codeEl: HTMLElement,
): void {
    placeLineNumbers(measureLines(wrapper, codeEl));
}

const wrappers = new WeakMap<Element, HTMLElement>();
let resizeObserver: ResizeObserver | null = null;

/**
 * Keep line numbers next to their lines when content, wrapping or fonts change, until `codeEl`
 * leaves the document. One observer serves every block: it measures all of them before it moves
 * any number, so a document of code blocks lays out once instead of once per block.
 */
export function observeLineNumbers(wrapper: HTMLElement, codeEl: HTMLElement): void {
    if (typeof ResizeObserver === 'undefined')
        return;
    resizeObserver ??= new ResizeObserver((entries, observer) => {
        const measured: ILineMeasurements[] = [];
        for (const { target } of entries) {
            const wrapper = wrappers.get(target);
            if (wrapper?.isConnected && target.isConnected)
                measured.push(measureLines(wrapper, target as HTMLElement));
            else
                observer.unobserve(target);
        }
        measured.forEach(placeLineNumbers);
    });
    wrappers.set(codeEl, wrapper);
    resizeObserver.observe(codeEl);
}
