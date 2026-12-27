import AppKit
import MarkTextCore
import Testing

@testable import Mark

extension AppTests {
@MainActor @Suite(.serialized) final class WorkspaceTests: AppTestCase {
  private var titles: [String] { workspace.tabs.map(\.title) }

  // MARK: Tabs

  @Test func everyTabKeepsItsOwnTextAndUndo() async throws {
    let a = try await open("aaa\n", name: "a.md")
    press("1")
    let first = model
    let b = try await open("bbb\n", name: "b.md")
    press("2")
    let second = model
    #expect(titles == ["a.md", "b.md"])
    // The first tab isn't showing now.
    try await first.save()
    try await second.save()
    #expect(try read(a) == "1aaa\n")
    #expect(try read(b) == "2bbb\n")
    controller.select(first)
    first.bridge!.undo()
    try await waitUntil("undo reaches only the first tab") { try await markdown() == "aaa\n" }
    await second.refreshEditedState()
    #expect(!second.isEdited)
    press("3")
    #expect(try await markdown() == "3aaa\n")
  }

  @Test func theEditorFillsItsPlace() async throws {
    _ = try await open("# Title\n")
    let container = try #require(web.superview)
    #expect(container.bounds.width > 400 && container.bounds.height > 400)
    #expect(web.frame == container.bounds)
    try await waitUntil("the page has the same size") { try await js("return innerWidth") as? CGFloat == container.bounds.width }
    // The page is really drawn, not just loaded.
    let image = try await web.takeSnapshot(configuration: nil)
    let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init))
    var colors: Set<String> = []
    for x in stride(from: 0, to: bitmap.pixelsWide, by: 3) {
      for y in stride(from: 0, to: min(300, bitmap.pixelsHigh), by: 3) { colors.insert(bitmap.colorAt(x: x, y: y)?.description ?? "") }
    }
    #expect(colors.count > 3)
  }

  @Test func filesOpenInTheOrderGiven() async throws {
    let names = (1...5).map { "\($0).md" }
    controller.openFiles(try names.map { try file($0, "x\n") })
    try await waitUntil("all are open") { titles == names }
  }

  @Test func aFileOpensOnlyOnce() async throws {
    let url = try file("a.md", "text\n")
    let link = folder.appendingPathComponent("link.md")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
    async let one: Void = controller.open(url)
    async let two: Void = controller.open(url)
    _ = try await (one, two)
    try await controller.open(link)
    #expect(workspace.tabs.count == 1)
  }

  @Test func previewsReplaceEachOtherUntilEdited() async throws {
    let urls = try ["a.md", "b.md", "c.md", "d.md"].map { try file($0, "\($0)\n") }
    try await controller.open(urls[0], asPreview: true)
    try await controller.open(urls[1], asPreview: true)
    #expect(titles == ["b.md"])
    controller.focusEditor()
    press("x")
    // Without waiting for the editor to report the key.
    try await controller.open(urls[2], asPreview: true)
    #expect(titles == ["b.md", "c.md"])
    #expect(workspace.tabs[0].isEdited)
    try await controller.open(urls[2])
    try await controller.open(urls[3], asPreview: true)
    #expect(titles == ["b.md", "c.md", "d.md"])
  }

  @Test func theLastOfSeveralQuickClicksWins() async throws {
    let urls = try (0..<4).map { try file("\($0).md", "\($0)\n") }
    await withTaskGroup { group in
      for url in urls { group.addTask { try? await self.controller.open(url, asPreview: true) } }
    }
    #expect(workspace.tabs.count == 1)
    #expect(titles.first.map { urls.map(\.lastPathComponent).contains($0) } == true)
  }

  @Test func openingAFileReplacesAnUnusedEmptyTab() async throws {
    try await controller.openEmptyTab()
    _ = try await open("text\n")
    #expect(titles == ["a.md"])
    try await controller.openEmptyTab()
    press("x")
    _ = try await open("text\n", name: "b.md")
    #expect(titles == ["a.md", "Untitled", "b.md"])
  }

  @Test func closingSelectsTheNeighbourAndMovingReorders() async throws {
    for name in ["a.md", "b.md", "c.md"] { _ = try await open("x\n", name: name) }
    workspace.move(workspace.tabs[2].id, before: workspace.tabs[0].id)
    #expect(titles == ["c.md", "a.md", "b.md"])
    workspace.move(workspace.tabs[0].id, before: nil)
    #expect(titles == ["a.md", "b.md", "c.md"])
    let positions = Dictionary(uniqueKeysWithValues: workspace.tabs.enumerated().map { ($1.id, CGFloat($0 * 100)...CGFloat($0 * 100 + 100)) })
    let dragged = workspace.tabs[0].id
    workspace.drag(dragged, to: 140, positions: positions)
    #expect(titles == ["a.md", "b.md", "c.md"])
    workspace.drag(dragged, to: 160, positions: positions)
    #expect(titles == ["b.md", "a.md", "c.md"])
    workspace.drag(dragged, to: 290, positions: positions)
    #expect(titles == ["b.md", "c.md", "a.md"])
    workspace.drag(dragged, to: 10, positions: positions)
    #expect(titles == ["a.md", "b.md", "c.md"])
    workspace.select(workspace.tabs[1])
    controller.close([model])
    try await waitUntil("b.md closes") { titles == ["a.md", "c.md"] }
    #expect(model.title == "c.md")
    controller.close(workspace.tabs)
    try await waitUntil("all close") { workspace.tabs.isEmpty }
    #expect(workspace.current == nil)
  }

  private struct Weak {
    weak var tab: DocumentModel?
    weak var view: EditorWebView?
  }

  // Separate functions, because a test's own temporaries keep objects alive until it ends.
  private func openAndClose() async throws -> Weak {
    _ = try await open("x\n")
    // The interface only keeps a tab alive once it has drawn it.
    try await Task.sleep(for: .milliseconds(300))
    return closeCurrent()
  }

  private func closeCurrent() -> Weak {
    defer { controller.close([model]) }
    return Weak(tab: model, view: model.bridge!.webView)
  }

  @Test func closedDocumentsAreReleased() async throws {
    let released = try await openAndClose()
    try await waitUntil("the document and its web view are released") { released.tab == nil && released.view == nil }
  }

  private func openAndCloseWindow(showing file: URL, folder: URL?) async throws -> () -> WorkspaceWindowController? {
    let window = autoreleasepool { AppDelegate.shared.makeWindow() }
    autoreleasepool { window.window!.orderBack(nil) }
    try await window.open(file)
    if let folder { window.addFolder(folder) }
    try await Task.sleep(for: .milliseconds(300))
    autoreleasepool { window.window!.close() }
    return { [weak window] in window }
  }

  /// The controller alone, because the test runner keeps the window object itself until the test ends.
  @Test(arguments: [false, true]) func closedWindowsAreReleased(withFolder: Bool) async throws {
    let url = try file("a.md", "x\n")
    let released = try await openAndCloseWindow(showing: url, folder: withFolder ? folder : nil)
    try await waitUntil("the window's controller is released") { released() == nil }
  }

  /// A window whose tabs sleep, except the one named `current`.
  private func restoreWindow(_ names: [String], current: String) async throws -> WorkspaceWindowController {
    var saved = SavedWindow(frame: .zero)
    saved.tabs = try names.map { SavedTab(id: UUID(), url: try file($0, "x\n")) }
    saved.currentTab = saved.tabs[names.firstIndex(of: current)!].id
    let window = AppDelegate.shared.makeWindow()
    window.window?.orderBack(nil)
    window.restore(saved)
    try await window.workspace.current!.waitUntilAwake()
    return window
  }

  @Test func closingManyTabsWakesNoneOfThem() async throws {
    let window = try await restoreWindow(["a.md", "b.md", "c.md", "d.md"], current: "b.md")
    defer { window.window?.close() }
    let tabs = window.workspace.tabs
    window.close(tabs)
    try await waitUntil("all close") { window.workspace.tabs.isEmpty }
    #expect(window.workspace.current == nil)
    #expect(tabs.filter { $0.bridge != nil }.map(\.title) == ["b.md"])
  }

  @Test func closingSomeTabsSelectsOneThatStays() async throws {
    let window = try await restoreWindow(["a.md", "b.md", "c.md", "d.md"], current: "b.md")
    defer { window.window?.close() }
    let tabs = window.workspace.tabs
    window.close([tabs[1], tabs[2]])
    try await waitUntil("two close") { window.workspace.tabs.count == 2 }
    #expect(window.workspace.current?.title == "d.md")
    #expect(tabs[2].bridge == nil)
  }

  // MARK: Changes by other apps

  @Test func showsChangesMadeByAnotherApp() async throws {
    let url = try await open("one\n\ntwo\n")
    try Data("one\n\nthree\n".utf8).write(to: url, options: .atomic)
    try await waitUntil("the new text appears") { try await markdown() == "one\n\nthree\n" }
    #expect(!model.isEdited)
    controller.focusEditor()
    press("x")
    try await model.save()
    #expect(try read(url).contains("x"))
  }

  @Test func keepsMyChangesWhenAnotherAppSaves() async throws {
    let url = try await open("mine\n")
    press("x")
    try Data("theirs\n".utf8).write(to: url)
    try await waitUntil("a notice appears") { model.notice?.action == .resolveConflict }
    #expect(try await markdown() == "xmine\n")
    controller.revert(model)
    try await waitUntil("reloading shows their text") { try await markdown() == "theirs\n" }
    #expect(!model.isEdited)
    #expect(model.notice == nil)
  }

  @Test func ownSavesAreNotOtherAppsChanges() async throws {
    _ = try await open("text\n")
    for key in ["a", "b", "c"] {
      press(key)
      try await model.save()
    }
    press("d")
    try await Task.sleep(for: .milliseconds(900))
    #expect(model.notice == nil)
    #expect(try await markdown() == "abcdtext\n")
  }

  @Test func aDeletedFileCanBeSavedAgain() async throws {
    let url = try await open("text\n")
    try FileManager.default.removeItem(at: url)
    try await waitUntil("the loss is noticed") { model.isMissing }
    #expect(model.isEdited)
    try await model.save()
    #expect(try read(url) == "text\n")
    #expect(!model.isEdited)
  }

  // MARK: Sidebar

  private var outline: FolderOutlineView { controller.folderOutline.outline }

  private var rows: [String] {
    (0..<outline.numberOfRows).map { (outline.item(atRow: $0) as! FolderNode).name }
  }

  @Test func theSidebarFollowsTheDisk() async throws {
    _ = try file("sub/inner.md", "x\n")
    let top = try file("top.md", "x\n")
    controller.addFolder(folder)
    #expect(rows == [folder.lastPathComponent, "sub", "top.md"])
    _ = try file("new.md", "x\n")
    try await waitUntil("a new file appears") { rows.contains("new.md") }
    try FileManager.default.removeItem(at: top)
    try await waitUntil("a deleted file disappears") { !rows.contains("top.md") }
    // Showing a file opens the folders above it.
    try await controller.open(folder.appendingPathComponent("sub/inner.md"))
    try await waitUntil("the current file is selected") {
      outline.selectedRow >= 0 && (outline.item(atRow: outline.selectedRow) as? FolderNode)?.name == "inner.md"
    }
  }

  @Test func theSidebarFollowsChangesInOpenedFolders() async throws {
    _ = try file("sub/deep/inner.md", "x\n")
    _ = try file("node_modules/a.md", "x\n")
    controller.addFolder(folder)
    controller.folderOutline.reveal(folder.appendingPathComponent("sub/deep/inner.md"))
    _ = try file("node_modules/b.md", "x\n")
    _ = try file("sub/deep/é.md", "x\n")
    try await waitUntil("the new file appears") { rows == [folder.lastPathComponent, "sub", "deep", "inner.md", "é.md"] }
  }

  @Test func renamingAFolderKeepsItsDocumentsOpen() async throws {
    let old = try await open("text\n", name: "old/deep/a.md")
    controller.addFolder(folder)
    press("x")
    let renamed = await controller.rename(folder.appendingPathComponent("old"), to: "new")
    #expect(renamed?.lastPathComponent == "new")
    let new = folder.appendingPathComponent("new/deep/a.md")
    #expect(model.url?.path == new.path)
    try await Task.sleep(for: .milliseconds(700))
    #expect(!model.isMissing)
    try await model.save()
    #expect(try read(new) == "xtext\n")
    #expect(!FileManager.default.fileExists(atPath: old.path))
  }

  @Test func renamesInPlace() async throws {
    let url = try file("a.md", "x\n")
    controller.addFolder(folder)
    try await controller.open(url)
    try await waitUntil("the file is selected") { outline.selectedRow == 1 }
    controller.window?.makeFirstResponder(outline)
    press("\r", code: 36)
    let editor = try #require(outline.currentEditor() ?? (controller.window?.firstResponder as? NSText))
    #expect(editor.selectedRange == NSRange(location: 0, length: 1))
    editor.insertText("b")
    // Another app's change must not end the rename.
    _ = try file("other.md", "x\n")
    try await Task.sleep(for: .milliseconds(600))
    #expect(FileManager.default.fileExists(atPath: url.path))
    controller.window?.makeFirstResponder(outline)
    try await waitUntil("the tab follows") { model.title == "b.md" }
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("b.md").path))
    #expect(Set(rows) == [folder.lastPathComponent, "b.md", "other.md"])
  }

  // MARK: Find

  @Test func findsAndReplaces() async throws {
    _ = try await open("cat dog cat\n\nCat\n")
    let find = workspace.find
    await find.show(replacing: true)
    find.text = "cat"
    try await waitUntil("three matches") { model.search.count == 3 }
    find.options.isCaseSensitive = true
    try await waitUntil("two matches") { model.search.count == 2 }
    let before = model.search.index
    await find.find(next: true)
    #expect(model.search.index != before)
    find.replacement = "bird"
    await find.replace(all: true)
    #expect(try await markdown() == "bird dog bird\n\nCat\n")
    #expect(model.search.count == 0)
    model.bridge!.undo()
    try await waitUntil("undo restores both") { try await markdown() == "cat dog cat\n\nCat\n" }
    find.hide()
    try await waitUntil("the highlights go away") { try await js("return document.querySelector('.mu-highlight') === null") as? Bool == true }
  }

  @Test func replacesOneAtATimeWithGroups() async throws {
    _ = try await open("a1 a2\n")
    let find = workspace.find
    await find.show(replacing: true)
    find.options.isRegularExpression = true
    find.text = "a(\\d)"
    find.replacement = "b$1"
    try await waitUntil("two matches") { model.search.count == 2 }
    await find.replace(all: false)
    #expect(try await markdown() == "b1 a2\n")
    find.text = "("
    try await waitUntil("a bad pattern is explained") { model.search.error != nil }
  }

  @Test func searchFollowsTheTab() async throws {
    _ = try await open("word\n", name: "a.md")
    await workspace.find.show(replacing: false)
    workspace.find.text = "word"
    try await waitUntil("one match") { model.search.count == 1 }
    _ = try await open("word word\n", name: "b.md")
    try await waitUntil("two matches in the other tab") { model.search.count == 2 }
  }

  // MARK: Folder search

  @Test func folderSearchOpensTheMatch() async throws {
    // Muya removes the extra blank lines, which moves the match.
    let text = "* one\n\n\n\n\nneedle first\n\nüñ needle second\n"
    let url = try file("deep/a.md", text)
    workspace.folders.add(folder)
    workspace.folderSearch.query = SearchQuery("NEEDLE")
    try await waitUntil("the file is found") { workspace.folderSearch.results.first?.matches.count == 2 }
    controller.openFile(url, showing: workspace.folderSearch.results[0].matches[1])
    try await waitUntil("the match is selected") {
      guard workspace.current != nil else { return false }
      return try await js("return getSelection().toString() + '|' + getSelection().anchorNode?.parentElement?.closest('p')?.textContent") as? String
        == "needle|üñ needle second"
    }
    #expect(!model.isEdited)
    workspace.folderSearch.query.isRegularExpression = true
    workspace.folderSearch.query.text = "("
    try await waitUntil("a bad pattern is explained") { workspace.folderSearch.message?.isEmpty == false }
  }

  // MARK: Outline

  @Test func listsHeadingsAndScrollsToThem() async throws {
    let filler = String(repeating: "text\n\n", count: 80)
    _ = try await open("# One\n\n\(filler)## Two *em*\n\n\(filler)")
    try await waitUntil("headings arrive") { model.headings.map(\.text) == ["One", "Two em"] }
    #expect(model.headings.map(\.level) == [1, 2])
    model.bridge!.reveal(heading: model.headings[1].id)
    try await waitUntil("the heading scrolls into view") {
      let top = try await js("return document.querySelector('h2').getBoundingClientRect().top") as? Double ?? 9999
      return top >= 0 && top < 100
    }
    model.bridge!.select(from: TextPosition(line: 0, column: 2), to: TextPosition(line: 0, column: 2))
    try await waitUntil("the heading becomes active") { model.activeHeading == model.headings[0].id }
    press("x")
    try await waitUntil("typing in a heading updates the outline") { model.headings.first?.text == "xOne" }
  }

  // MARK: Quick open

  @Test func ranksFileNames() {
    let urls = ["/n/deep/readme.md", "/n/notes.md", "/n/my notes.md", "/notes/x.md", "/n/nxoxtxexs.md"].map { URL(fileURLWithPath: $0) }
    func names(_ text: String) -> [String] { QuickOpenModel.rank(urls.map(QuickOpenModel.Candidate.init), for: text).map(\.lastPathComponent) }
    #expect(names("notes") == ["notes.md", "my notes.md", "x.md", "nxoxtxexs.md"])
    #expect(names("NOTES.MD") == ["notes.md", "my notes.md", "nxoxtxexs.md"])
    #expect(names("zzz").isEmpty)
    #expect(names("r*me") == ["readme.md"])
    // The parts have to follow each other.
    #expect(names("me*r").isEmpty && names("my*notes*notes").isEmpty)
    #expect(names("notes*x.md").isEmpty && names("/notes*x.md") == ["x.md"])
    #expect(names("*").count == urls.count)
  }

  @Test func findsNamesWithAccentsHoweverTheyAreComposed() {
    let files = ["/n/e\u{301}te\u{301}.md", "/n/\u{e9}t\u{e9}.md"].map { QuickOpenModel.Candidate(URL(fileURLWithPath: $0)) }
    for text in ["\u{c9}t\u{e9}", "e\u{301}te\u{301}", "\u{e9}*\u{e9}"] { #expect(QuickOpenModel.rank(files, for: text).count == 2) }
    #expect(QuickOpenModel.rank(files, for: "ete").isEmpty)
  }

  @Test func quickOpenListsFilesInFolders() async throws {
    _ = try file("sub/alpha.md", "x")
    _ = try file("beta.png", "x")
    let model = QuickOpenModel(recent: [], folders: [folder])
    model.text = "a"
    try await waitUntil("the file is listed") { model.items.map(\.url.lastPathComponent) == ["alpha.md"] }
  }

  // MARK: Shortcuts

  private func item(_ title: String, in menu: NSMenu) -> NSMenuItem? {
    menu.items.first { $0.title == title } ?? menu.items.lazy.compactMap(\.submenu).compactMap { self.item(title, in: $0) }.first
  }

  @Test func tabCommandsSelectTabs() async throws {
    for name in ["a.md", "b.md", "c.md"] { _ = try await open("x\n", name: name) }
    // Only the key window's menu commands work, and tests must not take the keyboard, so this runs
    // the commands directly. AppKit adapts ⌃1 to ⌃9 to the keyboard layout.
    controller.selectNextTab(nil)
    #expect(model.title == "a.md")
    controller.selectPreviousTab(nil)
    #expect(model.title == "c.md")
    controller.selectTab(try #require(item("Tab 2", in: NSApp.mainMenu!)))
    #expect(model.title == "b.md")
  }
}
}
