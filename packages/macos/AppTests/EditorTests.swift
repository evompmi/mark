import AppKit
import MarkTextCore
import Testing
import WebKit

@testable import MarkTextNative

/// Runs the real editor in a real window.
@MainActor @Suite(.serialized) final class EditorTests {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("marktext-app-\(UUID().uuidString)")
  let controller = DocumentWindowController(files: DocumentFileStore())
  var model: DocumentModel { controller.model }
  var web: WKWebView { model.bridge.webView }

  init() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    controller.window?.orderBack(nil)
  }

  isolated deinit {
    controller.window?.delegate = nil
    controller.window?.close()
    try? FileManager.default.removeItem(at: folder)
  }

  private func file(_ name: String, _ data: Data) throws -> URL {
    let url = folder.appendingPathComponent(name)
    try data.write(to: url)
    return url
  }

  private func open(_ text: String, name: String = "a.md") async throws -> URL {
    let url = try file(name, Data(text.utf8))
    try await model.open(url)
    controller.focusEditor()
    return url
  }

  private func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }
  private func js(_ script: String) async throws -> Any? { try await web.callAsyncJavaScript(script, contentWorld: .page) }

  private func waitUntil(_ what: Comment, seconds: Double = 5, _ condition: () async throws -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(seconds)
    while try await !condition() {
      guard ContinuousClock.now < end else { Issue.record(what); return }
      try await Task.sleep(for: .milliseconds(20))
    }
  }

  private func press(_ characters: String, code: UInt16 = 0) {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      controller.window?.sendEvent(
        NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: controller.window!.windowNumber, context: nil, characters: characters,
          charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
    }
  }

  // MARK: Saving

  @Test func savingAnUntouchedDocumentKeepsEveryByte() async throws {
    // Muya would rewrite the bullets, table padding and emphasis markers.
    let original = "* one\n* two\n\n|a|b|\n|-|-|\n|1|2|\n\n__bold__   \n\n\n\ntext\n===\n"
    let url = try await open(original)
    #expect(!model.isEdited)
    try await model.save()
    #expect(try read(url) == original)
  }

  @Test func typedTextIsSavedEvenWhenSavingAtOnce() async throws {
    let url = try await open("hello\n")
    for character in "abcdefghijklmnopqrstuvwxyz" { press(String(character)) }
    try await model.save()
    #expect(try read(url) == "abcdefghijklmnopqrstuvwxyzhello\n")
    #expect(model.bridge.lastScriptError == nil)
  }

  @Test func undoingEveryChangeMakesTheDocumentCleanAgain() async throws {
    _ = try await open("hello\n")
    press("x")
    try await waitUntil("typing marks the document as edited") { model.isEdited }
    model.bridge.undo()
    try await waitUntil("undo makes it clean") { !model.isEdited }
  }

  @Test func keepsWindowsFormatWhenEditing() async throws {
    let text = "Grüße aus München. Äpfel, Öl und Übermaß sind schön.\r\n\r\nZweiter Absatz\r\n"
    let bytes = try #require(TextEncoding("cp1252").encode(text))
    let url = try file("a.md", bytes)
    try await model.open(url)
    controller.focusEditor()
    #expect(model.format == DocumentFormat(encoding: TextEncoding("cp1252"), lineEnding: .crlf, trailingNewline: .ensureSingle))
    press("X")
    try await model.save()
    #expect(try Data(contentsOf: url) == TextEncoding("cp1252").encode("X" + text))
  }

  @Test func refusesToOverwriteAnotherAppsChange() async throws {
    let url = try await open("mine\n")
    press("x")
    try Data("theirs\n".utf8).write(to: url)
    await #expect(throws: DocumentFileError.changedOnDisk) { try await model.save() }
    #expect(try read(url) == "theirs\n")
    #expect(model.isEdited)
    try await model.save(overwriting: true)
    #expect(try read(url) == "xmine\n")
    #expect(!model.isEdited)
  }

  @Test func overlappingSavesDoNotLookLikeAConflict() async throws {
    let url = try await open("text\n")
    press("x")
    async let first: Void = model.save()
    async let second: Void = model.save()
    _ = try await (first, second)
    #expect(try read(url) == "xtext\n")
  }

  @Test func saveAsMovesToTheNewFile() async throws {
    let first = try await open("text\n")
    press("x")
    let second = folder.appendingPathComponent("b.md")
    try await model.save(to: second)
    #expect(model.url == second)
    #expect(try read(second) == "xtext\n")
    #expect(try read(first) == "text\n")
  }

  @Test func newDocumentsStartCleanAndSave() async throws {
    try await model.startEmpty()
    controller.focusEditor()
    #expect(model.isBlank)
    press("h")
    press("i")
    let url = folder.appendingPathComponent("new.md")
    try await model.save(to: url)
    #expect(try read(url) == "hi\n")
  }

  // MARK: Robustness

  @Test func recoversTextWhenTheWebProcessDies() async throws {
    let url = try await open("hello\n")
    press("x")
    await model.refreshEditedState()
    let process = try #require(web.value(forKey: "_webProcessIdentifier") as? Int32)
    #expect(kill(process, SIGKILL) == 0)
    try await waitUntil("the editor comes back", seconds: 10) { model.notice != nil }
    #expect(model.isEdited)
    try await model.save()
    #expect(try read(url) == "xhello\n")
  }

  @Test func nothingCanNavigateAwayFromTheDocument() async throws {
    _ = try await open("hello\n")
    _ = try await js("location.href = 'https://example.invalid/'")
    _ = try? await js("history.back()")
    try await Task.sleep(for: .milliseconds(300))
    #expect(web.url == EditorAssetScheme.page)
    #expect(try await model.bridge.snapshot(id: model.id).markdown == "hello\n")
  }

  // MARK: Images

  private func png() throws -> Data {
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 7, pixelsHigh: 5, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    return try #require(bitmap?.representation(using: .png, properties: [:]))
  }

  @Test(arguments: ["pic.png", "a%20b.png", "sub/ü.png"])
  func showsImagesNextToTheDocument(_ source: String) async throws {
    let image = folder.appendingPathComponent(source.removingPercentEncoding!)
    try FileManager.default.createDirectory(at: image.deletingLastPathComponent(), withIntermediateDirectories: true)
    try png().write(to: image)
    _ = try await open("![alt](\(source))\n")
    try await waitUntil("the image loads") { try await js("return document.querySelector('.mu-image-container img')?.naturalWidth") as? Int == 7 }
    #expect(try await model.bridge.snapshot(id: model.id).markdown == "![alt](\(source))\n")
  }

  @Test func neverServesOtherLocalFiles() async throws {
    let secret = try file("secret.txt", Data("secret".utf8))
    _ = try await open("hello\n")
    let result = try await js(
      "try { return await (await fetch('marktext-file://local\(secret.path)')).text() } catch { return 'blocked' }")
    #expect(result as? String == "blocked")
  }

  // MARK: Menus

  @Test(arguments: [
    ("strong", "**word**\n"), ("em", "*word*\n"), ("u", "<u>word</u>\n"), ("del", "~~word~~\n"),
    ("inline_code", "`word`\n"), ("inline_math", "$word$\n"), ("mark", "<mark>word</mark>\n"),
    ("sup", "<sup>word</sup>\n"), ("sub", "<sub>word</sub>\n"),
  ])
  func formatsTheSelection(_ type: String, _ expected: String) async throws {
    _ = try await open("word\n")
    model.bridge.selectAll()
    model.bridge.format(type)
    try await waitUntil("format \(type) gives \(expected)") { try await model.bridge.snapshot(id: model.id).markdown == expected }
  }

  @Test(arguments: [
    ("heading 2", "## word\n"), ("blockquote", "> word\n"), ("ul-bullet", "- word\n"), ("ol-order", "1. word\n"),
    ("ul-task", "- [ ] word\n"), ("pre", "word\n\n```\n\n```\n"), ("mathblock", "word\n\n$$\n\n$$\n"),
  ])
  func changesTheParagraph(_ type: String, _ expected: String) async throws {
    _ = try await open("word\n")
    model.bridge.paragraph(type)
    var last = ""
    try await waitUntil("paragraph \(type) gives \(expected), last \(last)") {
      last = try await model.bridge.snapshot(id: model.id).markdown
      return last == expected
    }
    if last != expected { Issue.record("\(type): \(last.debugDescription)") }
  }

  @Test func menuShortcutsAreUnique() {
    var seen: [String: String] = [:]
    func visit(_ menu: NSMenu) {
      for item in menu.items {
        if let submenu = item.submenu { visit(submenu) }
        guard !item.keyEquivalent.isEmpty else { continue }
        let key = "\(item.keyEquivalentModifierMask.rawValue) \(item.keyEquivalent)"
        #expect(seen[key] == nil, "\(item.title) and \(seen[key] ?? "") share a shortcut")
        seen[key] = item.title
      }
    }
    visit(NSApp.mainMenu!)
    #expect(seen.count > 40)
  }

  // MARK: Pasted images

  @Test func pastedImageDataBecomesAFile() throws {
    let data = try png()
    let path = try ImageStore.store("data:image/png;base64,\(data.base64EncodedString())")
    defer { try? FileManager.default.removeItem(atPath: path) }
    #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == data)
    #expect(path.hasSuffix(".png"))
    #expect(try ImageStore.store("/tmp/a.png") == "/tmp/a.png")
  }
}
