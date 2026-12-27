import Foundation
import Testing

@testable import MarkTextCore

@Suite struct FolderTests {
  let folder = try! TemporaryFolder()

  private func names(_ sort: FolderSort = FolderSort()) throws -> [String] {
    var rules = FolderRules()
    rules.sort = sort
    return try FolderListing.entries(in: folder.url, rules: rules).map(\.name)
  }

  private func makeFolder(_ name: String) throws -> URL {
    let url = folder.url.appendingPathComponent(name)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  @Test func listsFoldersThenMarkdownInNaturalOrder() throws {
    for name in ["b10.md", "b2.md", "A.markdown", "photo.png", ".hidden.md", "notes.TXT"] { _ = try folder.write("x", to: name) }
    for name in ["zeta", "Alpha", "node_modules", ".git"] { _ = try makeFolder(name) }
    #expect(try names() == ["Alpha", "zeta", "A.markdown", "b2.md", "b10.md", "notes.TXT"])
    #expect(try names(FolderSort(key: .title, descending: true)).prefix(3) == ["Alpha", "zeta", "notes.TXT"])
  }

  @Test func sortsByDate() throws {
    for (index, name) in ["c.md", "a.md", "b.md"].enumerated() {
      let url = try folder.write("x", to: name)
      try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(1_000_000 + index))], ofItemAtPath: url.path)
    }
    #expect(try names(FolderSort(key: .modified)) == ["c.md", "a.md", "b.md"])
    #expect(try names(FolderSort(key: .modified, descending: true)) == ["b.md", "a.md", "c.md"])
  }

  @Test func sortsFilesWithTheSameDateByName() throws {
    for name in ["b10.md", "b2.md", "a.md"] {
      let url = try folder.write("x", to: name)
      try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: url.path)
    }
    #expect(try names(FolderSort(key: .modified)) == ["a.md", "b2.md", "b10.md"])
  }

  @Test func linkedFoldersCanBeOpened() throws {
    let real = try makeFolder("real")
    _ = try folder.write("x", to: "real/a.md")
    let link = folder.url.appendingPathComponent("link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
    #expect(try FolderListing.entries(in: folder.url).map(\.isFolder) == [true, true])
    #expect(try FolderListing.entries(in: link).map(\.url.path) == [link.path + "/a.md"])
  }

  @Test func keepsTheSpellingOfPathsAndNames() throws {
    // The system's own name for this folder starts with /private.
    #expect(folder.url.path.hasPrefix("/var/"))
    let names = ["100% #1?.md", "e\u{301}.md", "\u{fc}.md"]
    for name in names { _ = try folder.write("x", to: name) }
    let entries = try FolderListing.entries(in: folder.url)
    #expect(Set(entries.map { Array($0.name.utf8) }) == Set(try folder.contents().map { Array($0.utf8) }))
    #expect(entries.allSatisfy { $0.url.path.utf8.elementsEqual((folder.url.path + "/" + $0.name).utf8) })
    #expect(try entries.allSatisfy { try String(contentsOf: $0.url, encoding: .utf8) == "x" })
  }

  @Test func leavesOutExcludedFiles() throws {
    _ = try makeFolder("drafts")
    for name in ["a.md", "b.md"] { _ = try folder.write("x", to: name) }
    var rules = FolderRules()
    rules.exclusions = ["b.*", "**/drafts"]
    #expect(try FolderListing.entries(in: folder.url, rules: rules).map(\.name) == ["a.md"])
  }

  @Test func knowsWhatIsInsideAFolder() throws {
    let inner = try makeFolder("a/b")
    #expect(inner.path(below: folder.url) == "a/b")
    #expect(folder.url.path(below: folder.url) == "")
    #expect(folder.url.path(below: inner) == nil)
    // “ab” starts with “a” but isn't inside it.
    #expect(folder.url.appendingPathComponent("ab").path(below: folder.url.appendingPathComponent("a")) == nil)
    #expect(folder.url.appendingPathComponent("missing.md").canonicalPath.hasPrefix("/private/"))
  }
}

@Suite struct FileOperationTests {
  let folder = try! TemporaryFolder()

  @Test func neverReplacesAFile() throws {
    let a = try folder.write("a", to: "a.md")
    let b = try folder.write("b", to: "b.md")
    let sub = try FileOperations.createFolder(named: "sub", in: folder.url)
    _ = try folder.write("other", to: "sub/a.md")
    #expect(throws: FileOperationError.alreadyExists("b.md")) { try FileOperations.rename(a, to: "b.md") }
    #expect(throws: FileOperationError.alreadyExists("a.md")) { try FileOperations.move(a, into: sub) }
    #expect(throws: FileOperationError.alreadyExists("a.md")) { try FileOperations.copy(a, into: sub) }
    #expect(throws: FileOperationError.alreadyExists("a.md")) { try FileOperations.createFile(named: "a", in: folder.url) }
    #expect(throws: FileOperationError.alreadyExists("sub")) { try FileOperations.createFolder(named: "sub", in: folder.url) }
    #expect(try String(contentsOf: a, encoding: .utf8) == "a")
    #expect(try String(contentsOf: b, encoding: .utf8) == "b")
  }

  @Test func createsRenamesAndMoves() throws {
    let file = try FileOperations.createFile(named: "note", in: folder.url)
    #expect(file.lastPathComponent == "note.md")
    #expect(try FileOperations.createFile(named: "plain.txt", in: folder.url).lastPathComponent == "plain.txt")
    let upper = try FileOperations.rename(file, to: "NOTE.md")
    #expect(try folder.contents() == ["NOTE.md", "plain.txt"])
    let sub = try FileOperations.createFolder(named: "sub", in: folder.url)
    #expect(try FileOperations.move(upper, into: sub).path == sub.path + "/NOTE.md")
    #expect(throws: FileOperationError.intoItself) { try FileOperations.move(sub, into: sub) }
    #expect(throws: FileOperationError.invalidName) { try FileOperations.rename(sub, to: "a/b") }
    #expect(throws: FileOperationError.invalidName) { try FileOperations.rename(sub, to: "") }
  }

  @Test func copiesNextToTheOriginal() throws {
    let file = try folder.write("x", to: "a.b.md")
    #expect(try FileOperations.copy(file, into: folder.url).lastPathComponent == "a.b (copy).md")
    #expect(try FileOperations.copy(file, into: folder.url).lastPathComponent == "a.b (copy 2).md")
  }
}

@MainActor @Suite struct PathWatcherTests {
  let folder = try! TemporaryFolder()

  /// Returns the changed paths once `path` is among them, or everything seen after five seconds.
  private func changes(at watched: URL, expecting path: String, during action: () throws -> Void) async throws -> Set<String> {
    var seen: Set<String> = []
    let watcher = PathWatcher(watched) { seen.formUnion($0) }
    try await Task.sleep(for: .milliseconds(100))
    try action()
    for _ in 0..<100 where !seen.contains(path) { try await Task.sleep(for: .milliseconds(50)) }
    withExtendedLifetime(watcher) {}
    return seen
  }

  @Test func seesASafeSaveOfAWatchedFile() async throws {
    let file = try folder.write("one", to: "a.md")
    let seen = try await changes(at: file, expecting: file.canonicalPath) {
      try AtomicFile.write(Data("two".utf8), to: file)
    }
    #expect(seen.contains(file.canonicalPath))
  }

  @Test func seesDeletingAndRecreating() async throws {
    let file = try folder.write("one", to: "a.md")
    let path = file.canonicalPath
    #expect(try await changes(at: file, expecting: path) { try FileManager.default.removeItem(at: file) }.contains(path))
    #expect(try await changes(at: file, expecting: path) { try Data("two".utf8).write(to: file) }.contains(path))
  }

  @Test func seesNewFilesDeepInAFolder() async throws {
    let deep = folder.url.appendingPathComponent("x/y")
    try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
    let file = deep.appendingPathComponent("new.md")
    let path = deep.canonicalPath + "/new.md"
    #expect(try await changes(at: folder.url, expecting: path) { try Data().write(to: file) }.contains(path))
  }
}

@Suite struct RipgrepTests {
  let folder = try! TemporaryFolder()
  let ripgrep: Ripgrep

  init() {
    // pnpm links to the package, and keeps the program for this Mac next to the link's target.
    let link = URL(fileURLWithPath: #filePath + "/../../../../../editor-host/node_modules/@vscode/ripgrep").standardizedFileURL
    ripgrep = Ripgrep(executable: link.resolvingSymlinksInPath().appendingPathComponent("../ripgrep-darwin-arm64/bin/rg").standardizedFileURL)
  }

  private func search(_ query: SearchQuery, scope: SearchScope = SearchScope()) async throws -> [String: [TextMatch]] {
    var found: [String: [TextMatch]] = [:]
    for try await file in ripgrep.search(query, in: folder.url, scope: scope) { found[file.url.lastPathComponent] = file.matches }
    return found
  }

  @Test func countsColumnsLikeJavaScript() async throws {
    _ = try folder.write("first\nüñ 😀 word and word\r\n", to: "a.md")
    let matches = try #require(try await search(SearchQuery("WORD"))["a.md"])
    #expect(matches.map(\.start) == [TextPosition(line: 1, column: 6), TextPosition(line: 1, column: 15)])
    #expect(matches[0].lineText == "üñ 😀 word and word")
    #expect(matches.map(\.matchedText) == ["word", "word"])
  }

  @Test func respectsTheOptions() async throws {
    _ = try folder.write("Cat cat category a.b axb", to: "a.md")
    var query = SearchQuery("cat")
    #expect(try await search(query)["a.md"]?.count == 3)
    query.isCaseSensitive = true
    #expect(try await search(query)["a.md"]?.count == 2)
    query.isWholeWord = true
    #expect(try await search(query)["a.md"]?.count == 1)
    #expect(try await search(SearchQuery("a.b"))["a.md"]?.count == 1)
    query = SearchQuery("a.b")
    query.isRegularExpression = true
    #expect(try await search(query)["a.md"]?.count == 2)
    #expect(try await search(SearchQuery("--files")).isEmpty)
  }

  @Test func findsAcrossLines() async throws {
    _ = try folder.write("zero\none\ntwo\nthree\n", to: "a.md")
    var query = SearchQuery("one\\ntwo")
    query.isRegularExpression = true
    let match = try #require(try await search(query)["a.md"]?.first)
    #expect(match.start == TextPosition(line: 1, column: 0))
    #expect(match.end == TextPosition(line: 2, column: 3))
    #expect(match.lineText == "one\ntwo")
  }

  @Test func searchesOnlyMarkdownAndSkipsExclusions() async throws {
    for name in ["a.md", "b.png", "C.MARKDOWN"] { _ = try folder.write("word", to: name) }
    for name in ["drafts/x.md", "deep/drafts/y.md", ".hidden/z.md"] {
      try FileManager.default.createDirectory(at: folder.url.appendingPathComponent(name).deletingLastPathComponent(), withIntermediateDirectories: true)
      _ = try folder.write("word", to: name)
    }
    #expect(try await Set(search(SearchQuery("word")).keys) == ["a.md", "C.MARKDOWN", "x.md", "y.md"])
    var scope = SearchScope()
    scope.exclusions = ["drafts"]
    scope.includeHidden = true
    #expect(try await Set(search(SearchQuery("word"), scope: scope).keys) == ["a.md", "C.MARKDOWN", "z.md"])
    var files: Set<String> = []
    for try await url in ripgrep.files(in: folder.url) { files.insert(url.lastPathComponent) }
    #expect(files == ["a.md", "C.MARKDOWN", "x.md", "y.md"])
  }

  @Test func reportsABadPattern() async throws {
    var query = SearchQuery("(")
    query.isRegularExpression = true
    let badQuery = query
    await #expect(throws: SearchError.self) { try await search(badQuery) }
  }

  @Test func stopsEarly() async throws {
    for index in 0..<200 { _ = try folder.write(String(repeating: "word\n", count: 200), to: "\(index).md") }
    var count = 0
    for try await _ in ripgrep.search(SearchQuery("word"), in: folder.url) {
      count += 1
      if count == 3 { break }
    }
    #expect(count == 3)
  }

  @Test func findsTheSameMatchAfterTheEditorRewritesTheText() {
    let original = "* word\n\n\n\n|a|word|\n|-|-|\n"
    let current = "- word\n\n| a | word |\n| - | ---- |\n"
    let match = TextMatch(start: TextPosition(line: 4, column: 3), end: TextPosition(line: 4, column: 7), lineText: "|a|word|", range: 3..<7)
    let result = match.position(from: original, in: current)
    #expect(result.start == TextPosition(line: 2, column: 6))
    #expect(result.end == TextPosition(line: 2, column: 10))
  }
}
