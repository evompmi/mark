import WebKit

struct EditorSnapshot {
  /// The document as the engine writes it, which can differ in detail from the file it came from.
  var markdown: String
  var words: Int
}

enum EditorError: LocalizedError {
  case notResponding
  case unexpectedDocument

  var errorDescription: String? {
    switch self {
    case .notResponding: "The editor isn’t responding."
    case .unexpectedDocument: "The editor returned a different document."
    }
  }
}

@MainActor protocol EditorBridgeDelegate: AnyObject {
  var documentURL: URL? { get }
  func editorDidChange()
  func editorDidCrash()
  func editorOpen(link: String)
}

/// Runs Muya in a web view. This is the only type that talks to JavaScript.
/// The page's half is `packages/editor-host/src/main.ts`.
final class EditorBridge: NSObject {
  let webView: EditorWebView
  weak var delegate: (any EditorBridgeDelegate)?
  private(set) var lastScriptError: String?

  private var isReady = false
  private var readyWaiters: [CheckedContinuation<Void, Never>] = []

  override init() {
    let configuration = WKWebViewConfiguration()
    configuration.setURLSchemeHandler(EditorAssetScheme(), forURLScheme: EditorAssetScheme.name)
    configuration.setURLSchemeHandler(LocalImageScheme(), forURLScheme: LocalImageScheme.name)
    configuration.websiteDataStore = .nonPersistent()
    webView = EditorWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
    super.init()
    configuration.userContentController.addScriptMessageHandler(WeakMessageHandler(self), contentWorld: .page, name: "host")
    webView.navigationDelegate = self
    webView.isInspectable = true
    webView.underPageBackgroundColor = .textBackgroundColor
    webView.load(URLRequest(url: EditorAssetScheme.page))
  }

  func load(_ markdown: String, id: UUID, directory: URL?, options: [String: Any]) async throws -> EditorSnapshot {
    await waitUntilReady()
    let payload: [String: Any] = [
      "id": id.uuidString, "markdown": markdown, "directory": directory?.path ?? "", "options": options,
    ]
    return try snapshot(from: await call("return window.host.load(payload)", ["payload": payload]), id: id)
  }

  /// Includes everything typed before the call.
  func snapshot(id: UUID) async throws -> EditorSnapshot {
    await waitForTypedKeys()
    return try snapshot(from: await call("return window.host.snapshot()"), id: id)
  }

  /// WebKit hands key presses to the page one at a time, so fast typing can still be on its way.
  /// Gives up after half a second, because a key that WebKit swallows never arrives.
  private func waitForTypedKeys() async {
    let expected = webView.keysSent
    let end = ContinuousClock.now + .milliseconds(500)
    while ContinuousClock.now < end {
      guard let seen = try? await call("return window.host.keysSeen()") as? Int, seen < expected else { return }
      try? await Task.sleep(for: .milliseconds(5))
    }
    webView.keysSent -= expected - ((try? await call("return window.host.keysSeen()") as? Int) ?? expected)
  }

  func setDirectory(_ directory: URL) { send("window.host.setDirectory(value)", directory.path) }
  func setOptions(_ options: [String: Any]) { send("window.host.setOptions(value)", options) }
  func undo() { send("window.host.undo()") }
  func redo() { send("window.host.redo()") }
  func selectAll() { send("window.host.selectAll()") }
  func format(_ type: String) { send("window.host.format(value)", type) }
  func paragraph(_ type: String) { send("window.host.paragraph(value)", type) }
  func run(_ name: String) { send("window.host.run(value)", name) }

  private func send(_ script: String, _ value: Any = NSNull()) {
    Task {
      do { _ = try await call(script, ["value": value]) } catch { NSLog("Editor command failed: \(error)") }
    }
  }

  private func call(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
    guard isReady else { throw EditorError.notResponding }
    return try await webView.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .page)
  }

  private func snapshot(from reply: Any?, id: UUID) throws -> EditorSnapshot {
    guard let reply = reply as? [String: Any], let markdown = reply["markdown"] as? String else { throw EditorError.notResponding }
    guard reply["id"] as? String == id.uuidString else { throw EditorError.unexpectedDocument }
    return EditorSnapshot(markdown: markdown, words: reply["words"] as? Int ?? 0)
  }

  private func waitUntilReady() async {
    if !isReady { await withCheckedContinuation { readyWaiters.append($0) } }
  }
}

extension EditorBridge: WKNavigationDelegate {
  // Nothing may replace the page once it holds a document; that would discard the text.
  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
    !isReady && action.request.url == EditorAssetScheme.page ? .allow : .cancel
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    isReady = false
    webView.load(URLRequest(url: EditorAssetScheme.page))
    delegate?.editorDidCrash()
  }
}

extension EditorBridge: WKScriptMessageHandlerWithReply {
  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
    guard let body = message.body as? [String: Any], let name = body["name"] as? String else { return (nil, "Bad message") }
    let arguments = body["args"] as? [String: Any] ?? [:]
    func text(_ key: String) -> String { arguments[key] as? String ?? "" }

    switch name {
    case "ready":
      isReady = true
      webView.keysSent = 0
      readyWaiters.forEach { $0.resume() }
      readyWaiters = []
    case "changed":
      delegate?.editorDidChange()
    case "scriptError":
      lastScriptError = text("message")
      NSLog("Editor script error: \(text("message"))")
    case "readClipboardText":
      return (NSPasteboard.general.string(forType: .string) ?? "", nil)
    case "writeClipboardText":
      NSPasteboard.general.clearContents()
      return (NSPasteboard.general.setString(text("text"), forType: .string), nil)
    case "readClipboardImagePath":
      let files = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
      return (files?.first { LocalImageScheme.imageType(of: $0) != nil }?.path ?? "", nil)
    case "storeImage":
      do { return (try ImageStore.store(text("src")), nil) } catch { return (nil, error.localizedDescription) }
    case "chooseImage":
      return (await ImageStore.choose(in: webView.window), nil)
    case "completeImagePath":
      let matches = ImageStore.completions(for: text("path"), relativeTo: delegate?.documentURL?.deletingLastPathComponent())
      return (matches.map { ["file": $0.name, "isDirectory": $0.isDirectory] as [String: Any] }, nil)
    case "fetchLinkHTML":
      return (await LinkFetcher.html(at: text("url")), nil)
    case "openLink":
      delegate?.editorOpen(link: text("href"))
    default:
      return (nil, "Unknown request \(name)")
    }
    return (nil, nil)
  }
}

/// `WKUserContentController` keeps its handlers alive, which would leak the bridge and its web view.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandlerWithReply {
  weak var target: EditorBridge?

  init(_ target: EditorBridge) { self.target = target }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
    await target?.userContentController(controller, didReceive: message) ?? (nil, "The document is closed")
  }
}
