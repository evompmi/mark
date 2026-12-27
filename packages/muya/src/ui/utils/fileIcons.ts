import type FileIcons from '@marktext/file-icons';
import '@marktext/file-icons/build/index.css';

let fileIcons: typeof FileIcons | null = null;

/** The table is large, and only the language picker needs it. */
async function load(): Promise<void> {
    fileIcons ??= (await import('@marktext/file-icons')).default;
}

function isLoaded() {
    return fileIcons !== null;
}

// Both return null until `load` is done.
function getClassByName(name: string) {
    return fileIcons?.matchName(name)?.getClass(0, false) ?? null;
}

function getClassByLanguage(lang: string) {
    return fileIcons?.matchLanguage(lang)?.getClass(0, false) ?? null;
}

export default { getClassByName, getClassByLanguage, isLoaded, load };
