import MarkTextCore
import WebKit

final class EditorWebView: WKWebView {
  var openDocuments: ([URL]) -> Void = { _ in }
  /// Key presses sent to the current page. The page counts the ones that have arrived.
  var keysSent = 0

  /// While the document is still loading, key presses wait here.
  var holdsKeys = false {
    didSet {
      guard !holdsKeys else { return }
      let keys = heldKeys
      heldKeys = []
      keys.forEach(keyDown)
    }
  }
  private var heldKeys: [NSEvent] = []

  func focus() { window?.makeFirstResponder(self) }

  override func keyDown(with event: NSEvent) {
    if holdsKeys { return heldKeys.append(event) }
    keysSent += 1
    super.keyDown(with: event)
  }

  // The web page would otherwise see Command shortcuts before the menu does.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if window?.firstResponder === self || isEditorFocused, NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return true }
    return super.performKeyEquivalent(with: event)
  }

  private var isEditorFocused: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }

  override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    let files = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    let documents = files.filter { MarkdownFile.matches($0) || Pandoc.canImport($0) }
    if !documents.isEmpty {
      openDocuments(documents)
      return true
    }
    // A web page only learns the names of dropped files. WebKit handles this script before the
    // drop, because both travel through the same ordered channel to the web process.
    let list = files.map { ["name": $0.lastPathComponent, "path": $0.path] }
    if let json = try? String(data: JSONEncoder().encode(list), encoding: .utf8) {
      evaluateJavaScript("window.droppedFiles = \(json)", completionHandler: nil)
    }
    return super.performDragOperation(sender)
  }
}

/// Holds the editor of the selected tab.
final class EditorContainer: NSView {
  func show(_ editor: EditorWebView?) {
    subviews.forEach { $0.removeFromSuperview() }
    guard let editor else { return }
    editor.frame = bounds
    addSubview(editor)
  }

  override func layout() {
    super.layout()
    subviews.forEach { $0.frame = bounds }
  }
}
