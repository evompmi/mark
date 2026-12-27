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

struct RestoreOptionsTests {
  private let session: SavedSession = {
    func tab(_ name: String?, draft: Bool = false) -> SavedTab {
      var tab = SavedTab(id: UUID(), url: name.map { URL(filePath: "/\($0)") })
      tab.view = "{}"
      if draft {
        tab.draft = SavedDraft(
          markdown: "x", format: DocumentFormat(), savedText: "", savedMarkdown: "", savedFormat: DocumentFormat(), fingerprint: nil)
      }
      return tab
    }
    var back = SavedWindow(frame: CGRect(x: 0, y: 0, width: 9, height: 9))
    back.tabs = [tab("a"), tab(nil, draft: true)]
    back.folders = [URL(filePath: "/f")]
    var front = back
    front.tabs = [tab("b")]
    front.folders = []
    return SavedSession(windows: [back, front])
  }()

  @Test(arguments: [
    (RestoreOptions.Action.restoreAll, [2, 1]), (.restoreLastWindow, [1, 1]), (.openLastFolder, [2]), (.blank, [1]), (.folder, [1]),
  ])
  func unsavedTextAlwaysComesBack(action: RestoreOptions.Action, tabs: [Int]) {
    var options = RestoreOptions()
    options.action = action
    let result = session.applying(options)
    #expect(result.windows.map(\.tabs.count) == tabs)
    #expect(result.windows.flatMap(\.tabs).contains { $0.draft != nil })
  }

  @Test func leavesOutWhatTheUserDoesNotWant() {
    var options = RestoreOptions()
    options.tabs = false
    options.positions = false
    options.layout = false
    let result = session.applying(options)
    #expect(result.windows.count == 1)
    #expect(result.windows[0].tabs.count == 1)
    #expect(result.windows[0].tabs[0].view == nil)
    #expect(result.windows[0].frame == .zero)
  }

  @Test func readsSessionsFromOlderVersions() throws {
    let json = #"{"windows":[{"frame":[[1,2],[3,4]],"tabs":[],"folders":[],"expandedFolders":[],"showsTabBar":true}]}"#
    #expect(try JSONDecoder().decode(SavedSession.self, from: Data(json.utf8)).windows.count == 1)
  }
}

struct GlobPatternTests {
  @Test(arguments: [
    ("*.tmp", "/a/b/c.tmp", true), ("*.tmp", "/a/c.tmp/d.md", false), ("**/drafts/**", "/a/drafts/x.md", true),
    ("**/drafts/**", "/a/draftsy/x.md", false), ("/a/*.md", "/a/b.md", true), ("/a/*.md", "/a/b/c.md", false),
    ("{one,two}.md", "/x/two.md", true), ("[!a]?.md", "/x/bc.md", true), ("[!a]?.md", "/x/ac.md", false),
    ("a+(b).md", "/x/a+(b).md", true), ("[", "/x/[", true),
  ])
  func matches(pattern: String, path: String, expected: Bool) { #expect(GlobPattern(pattern).matches(path) == expected) }
}
