import AppKit
import MarkTextCore
import Testing

@testable import Mark

extension AppTests {
@MainActor @Suite(.serialized) final class SessionTests: AppTestCase {
  private let long = (1...200).map { "Paragraph \($0)\n" }.joined(separator: "\n")

  private func type(_ text: String) async throws {
    for character in text { press(String(character)) }
    await model.refreshEditedState()
  }

  /// Saves the window, and opens it again as a new launch would.
  private func relaunch(discarding: Set<UUID> = []) async throws -> WorkspaceWindowController {
    let store = SessionStore(file: folder.appendingPathComponent("Session.json"))
    try store.save(SavedSession(windows: [await controller.saved(discarding: discarding)]))
    let restored = AppDelegate.shared.makeWindow()
    restored.window?.orderBack(nil)
    restored.restore(try #require(try store.load()).windows[0])
    return restored
  }

  @Test func sleepKeepsTextUndoCaretAndScroll() async throws {
    _ = try await open("# Title\n\n" + long)
    let tab = model
    try await type("New ")
    _ = try await js("document.querySelector('#scroller').scrollTop = 900")
    let before = try await markdown()
    weak let editor = tab.bridge
    try await controller.openEmptyTab()
    await AppDelegate.shared.sleepUnusedDocuments(keeping: 0)
    #expect(!tab.isAwake)
    #expect(tab.isEdited)
    try await waitUntil("the editor is released") { editor == nil }

    controller.select(tab)
    // Typed before the text is back.
    press("X")
    try await tab.waitUntilAwake()
    #expect(try await markdown() == before.replacing("New ", with: "New X"))
    tab.bridge!.undo()
    try await waitUntil("undo reaches back past the sleep") {
      tab.bridge!.undo()
      return try await self.markdown().hasPrefix("# Title")
    }
    await tab.refreshEditedState()
    #expect(!tab.isEdited)
  }

  @Test func theSessionHasTheLastKeysOfAHiddenTab() async throws {
    _ = try await open("word\n", name: "a.md")
    let tab = model
    _ = try await open("other\n", name: "b.md")
    controller.select(tab)
    try await type("x")
    press("y")
    controller.select(workspace.tabs[1])
    for _ in 0..<2 {
      let saved = await controller.saved(discarding: [])
      #expect(saved.tabs[0].draft?.markdown == "xyword\n" && saved.tabs[1].draft == nil)
    }
  }

  @Test func wakingKeepsTheScrollPosition() async throws {
    _ = try await open(long)
    let tab = model
    let scrolled = try await js("const s = document.querySelector('#scroller'); s.scrollTop = 900; return s.scrollTop") as? Int
    #expect(scrolled == 900)
    try await controller.openEmptyTab()
    await AppDelegate.shared.sleepUnusedDocuments(keeping: 0)
    controller.select(tab)
    try await tab.waitUntilAwake()
    try await Task.sleep(for: .milliseconds(300))
    let restored = try await js("return document.querySelector('#scroller').scrollTop") as? Int
    #expect(restored == 900)
  }

  @Test func savesASleepingDocument() async throws {
    let url = try await open("old\n")
    let tab = model
    try await type("very ")
    try await controller.openEmptyTab()
    await AppDelegate.shared.sleepUnusedDocuments(keeping: 0)
    try await tab.save()
    #expect(!tab.isAwake)
    #expect(!tab.isEdited)
    #expect(try read(url) == "very old\n")
  }

  @Test func noticesChangesMadeDuringSleep() async throws {
    let url = try await open("one\n")
    let tab = model
    try await controller.openEmptyTab()
    await AppDelegate.shared.sleepUnusedDocuments(keeping: 0)
    try Data("two\n".utf8).write(to: url)
    try await Task.sleep(for: .milliseconds(500))
    controller.select(tab)
    try await tab.waitUntilAwake()
    try await waitUntil("the new version appears") { try await self.markdown() == "two\n" }
    #expect(!tab.isEdited)
  }

  @Test func restoresTabsFoldersAndUnsavedText() async throws {
    let sub = try file("sub/inner.md", "inner\n")
    controller.addFolder(folder)
    controller.folderOutline.reveal(sub)
    let clean = try await open("clean\n", name: "clean.md")
    let dirty = try await open("dirty\n", name: "dirty.md")
    try await type("still ")
    try await controller.openEmptyTab()
    try await type("untitled")
    model.setReadOnly(true)
    let gone = try await open("gone\n", name: "gone.md")
    controller.select(workspace.tabs[1])
    try FileManager.default.removeItem(at: gone)

    let restored = try await relaunch()
    defer { restored.window?.close() }
    let tabs = restored.workspace.tabs
    // The deleted file had a notice but no edits, so its text is kept as unsaved.
    #expect(tabs.prefix(3).map(\.url) == [clean, dirty, nil])
    #expect(restored.workspace.current === tabs[1])
    #expect(tabs.filter(\.isAwake).count <= 1)
    try await tabs[1].waitUntilAwake()
    #expect(try await tabs[1].bridge!.snapshot(id: tabs[1].id).markdown == "still dirty\n")
    #expect(tabs[1].isEdited && !tabs[0].isEdited && tabs[2].isEdited)
    #expect(tabs[2].isReadOnly)
    #expect(restored.folderOutline.expandedFolders.contains { $0.lastPathComponent == "sub" })

    try await tabs[1].save()
    #expect(try read(dirty) == "still dirty\n")
    restored.select(tabs[2])
    try await tabs[2].waitUntilAwake()
    #expect(try await tabs[2].bridge!.snapshot(id: tabs[2].id).markdown == "untitled\n")
    restored.select(tabs[0])
    try await tabs[0].waitUntilAwake()
    #expect(!tabs[0].isEdited)
    #expect(tabs[0].savedText == "clean\n")
  }

  @Test func forgetsDiscardedChanges() async throws {
    let url = try await open("kept\n")
    try await type("not ")
    let discarded: Set = [model.id]
    let restored = try await relaunch(discarding: discarded)
    defer { restored.window?.close() }
    let tab = try #require(restored.workspace.current)
    try await tab.waitUntilAwake()
    #expect(tab.url == url)
    #expect(tab.savedText == "kept\n" && !tab.isEdited)
  }

  @Test func offersAChoiceWhenTheFileChangedWhileTheAppWasClosed() async throws {
    let url = try await open("base\n")
    try await type("my ")
    let saved = await controller.saved(discarding: [])
    controller.workspace.close(model)
    try Data("theirs\n".utf8).write(to: url)
    controller.restore(saved)
    let tab = model
    try await waitUntil("the choice appears") { tab.notice?.action == .resolveConflict }

    // Taking the other version can be undone.
    try await tab.revertToDisk()
    #expect(try await markdown() == "theirs\n")
    #expect(!tab.isEdited)
    tab.bridge!.undo()
    try await waitUntil("undo brings my version back") { try await self.markdown() == "my base\n" }
  }

  @Test func keepingMyVersionReplacesTheOther() async throws {
    let url = try await open("base\n")
    try await type("my ")
    try Data("theirs\n".utf8).write(to: url)
    try await waitUntil("the choice appears") { model.notice?.action == .resolveConflict }
    model.keepOwnVersion()
    #expect(model.notice == nil && model.isEdited)
    try await model.save()
    #expect(try read(url) == "my base\n")
    #expect(!model.isEdited)
  }

  @Test func savesAutomaticallyExceptInReadingMode() async throws {
    // Registered values aren't written to the user's preferences.
    Preferences.shared["autoSave"] = true
    Preferences.shared["autoSaveDelay"] = 100
    defer { for key in ["autoSave", "autoSaveDelay"] { Preferences.shared[key] = nil } }
    let url = try await open("text\n")
    try await type("auto ")
    try await waitUntil("saved") { try self.read(url) == "auto text\n" && !model.isEdited }

    try await type("2")
    model.setReadOnly(true)
    try await Task.sleep(for: .milliseconds(400))
    #expect(try read(url) == "auto text\n")
    try await type("ignored")
    model.setReadOnly(false)
    try await waitUntil("saved after reading") { try self.read(url) == "auto 2text\n" }
  }

  @Test func automaticSavingNeverReplacesAnotherVersion() async throws {
    Preferences.shared["autoSave"] = true
    Preferences.shared["autoSaveDelay"] = 100
    defer { for key in ["autoSave", "autoSaveDelay"] { Preferences.shared[key] = nil } }
    let url = try await open("base\n")
    try Data("theirs\n".utf8).write(to: url)
    try await type("my ")
    try await waitUntil("the choice appears") { model.notice?.action == .resolveConflict }
    try await type("own ")
    try await Task.sleep(for: .milliseconds(400))
    #expect(try read(url) == "theirs\n")
  }

  @Test func steadyTypingStillReachesTheSession() async throws {
    _ = try await open("x\n")
    let tab = model
    let end = ContinuousClock.now + .seconds(3)
    while ContinuousClock.now < end, !tab.latestMarkdown.hasPrefix("a") {
      press("a")
      try await Task.sleep(for: .milliseconds(50))
    }
    #expect(tab.latestMarkdown.hasPrefix("a"))
  }

  @Test func closingEveryWindowKeepsTheLastSession() async throws {
    let store = SessionStore(file: folder.appendingPathComponent("Session.json"))
    var windows = [SavedWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 400))]
    let keeper = SessionKeeper(store: store) { _ in windows }
    await keeper.save()
    windows = []
    await keeper.save()
    #expect(try store.load()?.windows.count == 1)

    windows = [SavedWindow(frame: .zero), SavedWindow(frame: .zero)]
    await keeper.end(discarding: [])
    windows.removeLast()
    await keeper.save()
    #expect(try store.load()?.windows.count == 2)
  }
}
}
