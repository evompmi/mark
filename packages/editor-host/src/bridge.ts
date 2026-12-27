export interface Heading {
  id: string
  text: string
  level: number
}

export interface SearchState {
  /** Zero-based index of the selected match, or -1. */
  index: number
  count: number
  error?: 'invalid' | 'matchesNothing'
}

/** Requests that Swift answers. Keep in step with `EditorBridge.swift`. */
export interface HostRequests {
  ready: { args: null; reply: null }
  changed: { args: null; reply: null }
  outlineChanged: { args: { headings: Heading[] }; reply: null }
  activeHeadingChanged: { args: { id: string }; reply: null }
  /** The document changed while a search was active. */
  searchChanged: { args: SearchState; reply: null }
  scriptError: { args: { message: string }; reply: null }
  readClipboardText: { args: null; reply: string }
  writeClipboardText: { args: { text: string }; reply: boolean }
  readClipboardImagePath: { args: null; reply: string }
  storeImage: { args: { src: string }; reply: string }
  chooseImage: { args: null; reply: string }
  completeImagePath: { args: { path: string }; reply: { file: string; isDirectory: boolean }[] }
  fetchLinkHTML: { args: { url: string }; reply: string }
  /** The image or diagram viewer covers the document, or no longer does. */
  viewerChanged: { args: { isOpen: boolean }; reply: null }
  viewerFailed: { args: { message: string }; reply: null }
  /** Image data is always Base64. */
  copyImage: { args: { data: string }; reply: null }
  copyImageFrom: { args: { url: string }; reply: null }
  saveImage: { args: { name: string; data: string }; reply: null }
  fetchImage: { args: { url: string }; reply: string }
  openLink: { args: { href: string }; reply: null }
}

interface HostWindow {
  webkit: { messageHandlers: { host: { postMessage: (message: unknown) => Promise<unknown> } } }
}

export function request<Name extends keyof HostRequests>(
  name: Name,
  args: HostRequests[Name]['args']
): Promise<HostRequests[Name]['reply']> {
  return (window as unknown as HostWindow).webkit.messageHandlers.host.postMessage({
    name,
    args
  }) as Promise<HostRequests[Name]['reply']>
}
