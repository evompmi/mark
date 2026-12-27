/** Whether two states hold the same values, whatever the order of their keys. Iterative for deep nesting. */
export function equalStates(a: unknown, b: unknown): boolean {
    const stack: [unknown, unknown][] = [[a, b]];
    while (stack.length) {
        const [left, right] = stack.pop()!;
        if (left === right)
            continue;
        if (typeof left !== 'object' || typeof right !== 'object' || !left || !right
            || Array.isArray(left) !== Array.isArray(right)) {
            return false;
        }
        const leftValues = left as Record<string, unknown>;
        const rightValues = right as Record<string, unknown>;
        for (const key of new Set([...Object.keys(left), ...Object.keys(right)]))
            stack.push([leftValues[key], rightValues[key]]);
    }
    return true;
}

/** How many states at the start and at the end are the same; the two runs never overlap. */
export function commonEnds(before: readonly unknown[], after: readonly unknown[]): { head: number; tail: number } {
    const shortest = Math.min(before.length, after.length);
    let head = 0;
    while (head < shortest && equalStates(before[head], after[head]))
        head++;
    let tail = 0;
    while (tail < shortest - head && equalStates(before[before.length - 1 - tail], after[after.length - 1 - tail]))
        tail++;
    return { head, tail };
}
