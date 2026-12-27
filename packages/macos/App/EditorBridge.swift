import MarkTextCore
import WebKit

struct EditorSnapshot {
  /// The document as the engine writes it, which can differ in detail from the file it came from.
  var markdown: String
  var words: Int
}

/// What another editor needs to continue with the same document.
struct EditorState {
  /// Caret, scroll position and folded headings.
  var view: String
  /// The same, with the blocks and the undo history.
  var full: String
}

struct Heading: Identifiable, Equatable {
  var id: String
  var text: String
  var level: Int
}

struct SearchState: Equatable {
  /// Zero-based index of the selected match.
  var index: Int?
  var count = 0
  var error: String?
}

struct SearchOptions: Equatable {
  var isCaseSensitive = false
  var isWholeWord = false
  var isRegularExpression = false

  fileprivate var payload: [String: Any] {
    ["isCaseSensitive": isCaseSensitive, "isWholeWord": isWholeWord, "isRegexp": isRegularExpression]
  }
}

enum EditorError: LocalizedError {
  case notResponding
  case unexpectedDocument

  var errorDescription: String? {
    switch self {
    case .notResponding: String(localized: "The editor isn’t responding.")
    case .unexpectedDocument: String(localized: "The editor returned a different document.")
    }
  }
}

@MainActor protocol EditorBridgeDelegate: AnyObject {
  var documentURL: URL? { get }
  func editorDidChange()
  func editorDidCrash()
  func editorOpen(link: String)
  func editorDidChange(headings: [Heading])
  func editorDidChange(activeHeading: String?)
  func editorDidChange(search: SearchState)
  /// Returns what the document should refer to.
  func editorStore(image: String) async throws -> String
  func editorViewer(isOpen: Bool)
  func editorInform(_ notice: Notice)
}

/// Runs Muya in a web view. This is the only type that talks to JavaScript.
/// The page's half is `packages/editor-host/src/main.ts`.
final class EditorBridge: NSObject {
  let webView: EditorWebView
  weak var delegate: (any EditorBridgeDelegate)?
  private(set) var lastScriptError: String?

  /// Starting a web process takes a moment, so the next document's editor is started ahead of time.
  private static var spare: EditorBridge?
  private static var isFirst = true

  static func make() -> EditorBridge {
    let bridge = spare ?? EditorBridge()
    if isFirst {
      isFirst = false
      // At launch, a second page would delay the first document.
      Task {
        try? await Task.sleep(for: .seconds(1))
        if spare == nil { spare = EditorBridge() }
      }
    } else {
      spare = EditorBridge()
    }
    return bridge
  }

  /// Keeps the editor that waits for the next document up to date with the settings.
  static func settingsDidChange() { spare?.appearance = EditorOptions.appearance(ViewModes()) }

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
    webView.underPageBackgroundColor = ThemeModel.shared.current.background
    webView.load(URLRequest(url: EditorAssetScheme.page))
  }

  /// - Parameter state: Either part of an `EditorState`.
  func load(_ markdown: String, id: UUID, directory: URL?, options: [String: Any], isSource: Bool, state: String?) async throws -> EditorSnapshot {
    await waitUntilReady()
    let payload: [String: Any] = [
      "id": id.uuidString, "markdown": markdown, "directory": directory?.path ?? "", "options": options,
      "source": isSource, "state": state ?? "",
    ]
    return try snapshot(from: await call("return window.host.load(payload)", ["payload": payload]), id: id)
  }

  /// Includes everything typed before the call.
  func snapshot(id: UUID) async throws -> EditorSnapshot {
    await waitForTypedKeys()
    return try snapshot(from: await call("return window.host.snapshot()"), id: id)
  }

  func state(id: UUID) async throws -> (EditorSnapshot, EditorState) {
    await waitForTypedKeys()
    let reply = try await call("return window.host.state()")
    guard let values = reply as? [String: Any], let view = values["view"] as? String, let full = text(values["state"])
    else { throw EditorError.notResponding }
    return (try snapshot(from: reply, id: id), EditorState(view: view, full: full))
  }

  func viewState() async -> String? { try? await call("return window.host.viewState()") as? String }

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

  /// Shows a newer version of the same file. Returns `nil`, and changes nothing, if the document
  /// no longer reads `expected`.
  func reload(_ markdown: String, id: UUID, expecting expected: String?) async throws -> EditorSnapshot? {
    await waitForTypedKeys()
    let reply = try await call(
      "return window.host.reload(markdown, expected)", ["markdown": markdown, "expected": expected ?? NSNull()])
    return reply is [String: Any] ? try snapshot(from: reply, id: id) : nil
  }

  func select(from start: TextPosition, to end: TextPosition) {
    func position(_ value: TextPosition) -> [String: Int] { ["line": value.line, "ch": value.column] }
    send("window.host.select(value.anchor, value.focus)", ["anchor": position(start), "focus": position(end)])
  }

  func reveal(heading: String) { send("window.host.revealHeading(value)", heading) }
  func selectedText() async -> String { (try? await call("return window.host.selectedText()") as? String) ?? "" }

  /// An empty text removes the highlights.
  func search(_ text: String, _ options: SearchOptions, selectingMatch: Bool) async -> SearchState {
    await search("search(text, options, select)", ["text": text, "options": options.payload, "select": selectingMatch])
  }

  func find(next: Bool) async -> SearchState { await search("find(direction)", ["direction": next ? "next" : "previous"]) }

  func replace(with text: String, _ options: SearchOptions, all: Bool) async -> SearchState {
    await search("replace(text, options, all)", ["text": text, "options": options.payload, "all": all])
  }

  func endSearch() { send("window.host.endSearch()") }

  private func search(_ function: String, _ arguments: [String: Any]) async -> SearchState {
    SearchState(try? await call("return window.host.\(function)", arguments))
  }

  /// Kept, because a page that restarts needs it again.
  var appearance: [String: Any] = EditorOptions.appearance(ViewModes()) {
    didSet {
      webView.underPageBackgroundColor = ThemeModel.shared.current.background
      webView.pageZoom = EditorOptions.zoom
      if isReady { send("window.host.setAppearance(value)", appearance) }
    }
  }

  func setDirectory(_ directory: URL) { send("window.host.setDirectory(value)", directory.path) }
  func setReadOnly(_ isReadOnly: Bool) { send("window.host.setReadOnly(value)", isReadOnly) }
  /// Returns the document as written just before and just after the change.
  func setOptions(_ options: [String: Any], id: UUID) async throws -> (before: String, after: EditorSnapshot) {
    try change(from: await call("return window.host.setOptions(value)", ["value": options]), id: id)
  }

  private func change(from reply: Any?, id: UUID) throws -> (before: String, after: EditorSnapshot) {
    let reply = reply as? [String: Any]
    guard let before = text(reply?["before"]) else { throw EditorError.notResponding }
    return (before, try snapshot(from: reply?["after"], id: id))
  }

  /// Switches between the visual editor and the Markdown source, and returns the document as written
  /// just before and just after.
  /// - Parameter savedText: What the source shows if the document still reads `savedMarkdown`.
  func setSource(_ isSource: Bool, savedText: String, savedMarkdown: String, id: UUID) async throws -> (before: String, after: EditorSnapshot) {
    let reply = try await call(
      "return window.host.setSource(show, saved, savedMarkdown)",
      ["show": isSource, "saved": savedText, "savedMarkdown": savedMarkdown])
    return try change(from: reply, id: id)
  }

  /// - Parameter options: See `ExportOptions.payload`.
  func exportHTML(_ options: [String: Any]) async throws -> String {
    await waitForTypedKeys()
    guard let html = try await call("return window.host.exportHtml(options)", ["options": options]) as? String else {
      throw EditorError.notResponding
    }
    return html
  }

  /// Inserts a picture at the caret.
  func pasteImage(_ file: URL) { send("window.host.pasteImage(value)", file.path) }

  func reloadImages() { send("window.host.reloadImages()") }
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

  /// WebKit's strings stay in its own format, which makes every later comparison and save slow.
  private func text(_ value: Any?) -> String? {
    guard var text = value as? String else { return nil }
    text.makeContiguousUTF8()
    return text
  }

  private func snapshot(from reply: Any?, id: UUID) throws -> EditorSnapshot {
    guard let reply = reply as? [String: Any], let markdown = text(reply["markdown"]) else { throw EditorError.notResponding }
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
      send("window.host.setAppearance(value)", appearance)
      webView.keysSent = 0
      readyWaiters.forEach { $0.resume() }
      readyWaiters = []
    case "changed":
      delegate?.editorDidChange()
    case "outlineChanged":
      let headings = arguments["headings"] as? [[String: Any]] ?? []
      delegate?.editorDidChange(
        headings: headings.map {
          Heading(id: $0["id"] as? String ?? "", text: $0["text"] as? String ?? "", level: $0["level"] as? Int ?? 1)
        })
    case "activeHeadingChanged":
      delegate?.editorDidChange(activeHeading: text("id").isEmpty ? nil : text("id"))
    case "searchChanged":
      delegate?.editorDidChange(search: SearchState(arguments))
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
      do { return (try await delegate?.editorStore(image: text("src")), nil) } catch { return (nil, error.localizedDescription) }
    case "chooseImage":
      return (await ImageStore.choose(in: webView.window), nil)
    case "completeImagePath":
      let matches = ImageStore.completions(for: text("path"), relativeTo: delegate?.documentURL?.deletingLastPathComponent())
      return (matches.map { ["file": $0.name, "isDirectory": $0.isDirectory] as [String: Any] }, nil)
    case "fetchLinkHTML":
      return (await LinkFetcher.html(at: text("url")), nil)
    case "viewerChanged":
      delegate?.editorViewer(isOpen: arguments["isOpen"] as? Bool ?? false)
    case "viewerFailed":
      delegate?.editorInform(Notice(text: String(localized: "The picture couldn’t be copied or saved. \(text("message"))")))
    case "copyImage", "copyImageFrom", "saveImage", "fetchImage":
      do { return (try await handleImage(name, arguments), nil) } catch { return (nil, error.localizedDescription) }
    case "openLink":
      delegate?.editorOpen(link: text("href"))
    default:
      return (nil, "Unknown request \(name)")
    }
    return (nil, nil)
  }
}

extension EditorBridge {
  private func handleImage(_ request: String, _ arguments: [String: Any]) async throws -> Any? {
    func text(_ key: String) -> String { arguments[key] as? String ?? "" }
    let data = Data(base64Encoded: text("data")) ?? Data()
    switch request {
    case "copyImage": try ViewerImages.copy(data)
    case "copyImageFrom": try ViewerImages.copy(try await ViewerImages.data(at: text("url")))
    case "fetchImage": return try await ViewerImages.data(at: text("url")).base64EncodedString()
    default:
      guard let file = try await ViewerImages.save(data, named: text("name"), over: webView.window) else { return nil }
      delegate?.editorInform(Notice(text: String(localized: "Exported “\(file.lastPathComponent)”."), action: .reveal(file)))
    }
    return nil
  }
}

extension SearchState {
  fileprivate init(_ reply: Any?) {
    let reply = reply as? [String: Any] ?? [:]
    index = (reply["index"] as? Int).flatMap { $0 < 0 ? nil : $0 }
    count = reply["count"] as? Int ?? 0
    error = switch reply["error"] as? String {
    case "invalid": String(localized: "This isn’t a valid regular expression.")
    case "matchesNothing": String(localized: "This regular expression matches empty text.")
    default: nil
    }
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
