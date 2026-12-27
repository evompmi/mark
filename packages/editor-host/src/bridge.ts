/** Requests that Swift answers. Keep in step with `EditorBridge.swift`. */
export interface HostRequests {
  ready: { args: null; reply: null }
  changed: { args: null; reply: null }
  scriptError: { args: { message: string }; reply: null }
  readClipboardText: { args: null; reply: string }
  writeClipboardText: { args: { text: string }; reply: boolean }
  readClipboardImagePath: { args: null; reply: string }
  storeImage: { args: { src: string }; reply: string }
  chooseImage: { args: null; reply: string }
  completeImagePath: { args: { path: string }; reply: { file: string; isDirectory: boolean }[] }
  fetchLinkHTML: { args: { url: string }; reply: string }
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
