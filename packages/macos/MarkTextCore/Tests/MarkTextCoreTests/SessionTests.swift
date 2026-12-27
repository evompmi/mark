import Foundation
import Testing

@testable import MarkTextCore

struct SessionTests {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("session-\(UUID().uuidString)")
  var store: SessionStore { SessionStore(file: folder.appendingPathComponent("deep/Session.json")) }

  @Test func savesAndLoadsEverything() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    #expect(try store.load() == nil)
    var window = SavedWindow(frame: CGRect(x: 1, y: 2, width: 300, height: 400))
    var tab = SavedTab(id: UUID(), url: folder.appendingPathComponent("é.md"))
    tab.view = "{}"
    tab.draft = SavedDraft(
      markdown: "e\u{301} 😀\n", format: DocumentFormat(encoding: TextEncoding("utf16le", hasBOM: true), lineEnding: .crlf),
      savedText: "a", savedMarkdown: "a\n", savedFormat: DocumentFormat(), fingerprint: DiskFingerprint(Data("a".utf8)))
    window.tabs = [tab]
    window.currentTab = tab.id
    window.folders = [folder]
    let session = SavedSession(windows: [window])
    try store.save(session)
    let loaded = try #require(try store.load())
    #expect(loaded == session)
    #expect(loaded.windows[0].tabs[0].draft?.markdown.utf8.elementsEqual("e\u{301} 😀\n".utf8) == true)
  }

  @Test func keepsAnUnreadableFile() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: store.file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{\"unsaved".utf8).write(to: store.file)
    #expect(throws: SessionError.self) { try store.load() }
    let kept = try FileManager.default.contentsOfDirectory(at: store.file.deletingLastPathComponent(), includingPropertiesForKeys: nil)
    #expect(kept.count == 1)
    #expect(try Data(contentsOf: kept[0]) == Data("{\"unsaved".utf8))
    #expect(try store.load() == nil)
  }
}
