import AppKit
import MarkTextCore
import Testing
import WebKit

@testable import MarkTextNative

/// One suite after another, because settings and sleeping documents concern every window.
@Suite(.serialized) enum AppTests {}

/// Runs the real app in a real window, behind other windows and without taking the keyboard.
@MainActor class AppTestCase {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("marktext-app-\(UUID().uuidString)")
  let controller = AppDelegate.shared.makeWindow()
  var workspace: Workspace { controller.workspace }
  var model: DocumentModel { controller.workspace.current! }
  var web: WKWebView { model.bridge!.webView }

  init() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    controller.window?.orderBack(nil)
  }

  isolated deinit {
    controller.window?.close()
    try? FileManager.default.removeItem(at: folder)
  }

  func file(_ name: String, _ data: Data) throws -> URL {
    let url = folder.appendingPathComponent(name)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url)
    return url
  }

  func file(_ name: String, _ text: String) throws -> URL { try file(name, Data(text.utf8)) }

  func open(_ text: String, name: String = "a.md") async throws -> URL {
    let url = try file(name, text)
    try await controller.open(url)
    return url
  }

  func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }
  func js(_ script: String) async throws -> Any? { try await web.callAsyncJavaScript(script, contentWorld: .page) }

  func waitUntil(_ what: Comment, seconds: Double = 5, _ condition: () async throws -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(seconds)
    while try await !condition() {
      guard ContinuousClock.now < end else { Issue.record(what); return }
      try await Task.sleep(for: .milliseconds(20))
    }
  }

  func press(_ characters: String, _ modifiers: NSEvent.ModifierFlags = [], code: UInt16 = 0) {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      controller.window?.sendEvent(
        NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: controller.window!.windowNumber, context: nil, characters: characters,
          charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
    }
  }

  func markdown() async throws -> String { try await model.bridge!.snapshot(id: model.id).markdown }
}
