import * as core from '@muyajs/core';

const { Muya, en } = core;
const post = (name: string, args: unknown = null) => (window as any).webkit.messageHandlers.host.postMessage({ name, args });

for (const plugin of ['EmojiSelector', 'FootnoteTool', 'InlineFormatToolbar', 'ImageToolBar', 'ImageResizeBar', 'CodeBlockLanguageSelector', 'ParagraphFrontButton', 'ParagraphFrontMenu', 'TableChessboard', 'TableColumnToolbar', 'ParagraphQuickInsertMenu', 'TableDragBar', 'TableRowColumMenu', 'PreviewToolBar'])
    Muya.use((core as any)[plugin]);

window.addEventListener('error', event => post('error', String(event.message)));
window.addEventListener('unhandledrejection', event => post('error', String(event.reason)));

const muya = new Muya(document.querySelector<HTMLElement>('#editor')!, {
    footnote: true,
    spellcheckEnabled: true,
    clipboardText: () => post('clipboardText'),
    clipboardWriteText: (text: string) => post('clipboardWriteText', text),
});
muya.locale(en);
muya.init();
(window as any).muya = muya;
muya.on('json-change', () => post('markdown', muya.getMarkdown()));
post('ready');
