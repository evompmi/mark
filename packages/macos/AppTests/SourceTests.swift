import AppKit
import MarkTextCore
import Testing

@testable import Mark

extension AppTests {
@MainActor @Suite(.serialized) final class SourceTests: AppTestCase {
  // Muya would write all of this differently.
  private let unusual = "* one\n* two\n\n|a|b|\n|-|-|\n|1|2|\n\n__bold__   \n\n\n\ntext\n===\n"

  private func showSource(_ isOn: Bool) async throws {
    workspace.modes.isSource = isOn
    try await waitUntil("source mode is \(isOn)") { self.model.showsSource == isOn }
    await model.finishSaving()
  }

  /// Muya puts the caret after the first bullet, and the source keeps it there.
  private func typeAtTheStart() async throws {
    let start = TextPosition(line: 0, column: 0)
    model.bridge!.select(from: start, to: start)
    try await waitUntil("the caret is at the start") { try await self.caret() == [0, 0] }
    press("x")
  }

  private func caret() async throws -> [Int] {
    try await js("const { line, ch } = document.querySelector('.CodeMirror').CodeMirror.getCursor(); return [line, ch]") as? [Int] ?? []
  }

  @Test func showsTheFileAsItIsAndLeavesItUntouched() async throws {
    let url = try await open(unusual)
    for _ in 0..<3 {
      try await showSource(true)
      #expect(try await markdown() == unusual)
      #expect(!model.isEdited)
      try await showSource(false)
      #expect(!model.isEdited)
    }
    try await model.save()
    #expect(try read(url) == unusual)
  }

  @Test func onlyTheEditedPartOfTheFileChanges() async throws {
    let url = try await open(unusual)
    try await showSource(true)
    try await typeAtTheStart()
    try await model.save()
    let saved = try read(url)
    #expect(saved == "x" + unusual, "\(saved.debugDescription)")
    try await waitUntil("the document is clean") { !model.isEdited }
    try await showSource(false)
    #expect(!model.isEdited)
    try await model.save()
    #expect(try read(url) == "x" + unusual)
  }

  @Test func undoingInTheSourceMakesTheDocumentCleanAgain() async throws {
    _ = try await open(unusual)
    try await showSource(true)
    press("x")
    try await waitUntil("typing marks the document as edited") { model.isEdited }
    controller.undo(nil)
    try await waitUntil("undo makes it clean") { !model.isEdited }
    controller.redo(nil)
    try await waitUntil("redo edits it again") { model.isEdited }
  }

  @Test func theVisualEditorKeepsItsUndoSteps() async throws {
    _ = try await open(unusual)
    press("x")
    try await waitUntil("typing marks the document as edited") { model.isEdited }
    try await showSource(true)
    #expect(model.isEdited)
    try await showSource(false)
    #expect(model.isEdited)
    controller.undo(nil)
    try await waitUntil("undo makes it clean") { !model.isEdited }
  }

  @Test func changesFromTheSourceCanBeUndoneInTheVisualEditor() async throws {
    _ = try await open("hello\n")
    try await showSource(true)
    press("x")
    try await showSource(false)
    #expect(try await markdown() == "xhello\n")
    #expect(model.isEdited)
    controller.undo(nil)
    try await waitUntil("undo brings the old text back") { try await self.markdown() == "hello\n" }
  }

  @Test func typingWhileTheModeChangesIsNeverLost() async throws {
    let url = try await open("text\n")
    for number in 0..<20 {
      press("x")
      workspace.modes.isSource.toggle()
      press("y")
      if number % 3 == 0 { try await Task.sleep(for: .milliseconds(30)) }
      if number % 4 == 0 { try await model.save() }
      press("z")
    }
    try await model.save()
    #expect(try read(url) == String(repeating: "xyz", count: 20) + "text\n")
    await model.refreshEditedState()
    #expect(!model.isEdited)
    #expect(model.bridge?.lastScriptError == nil)
  }

  @Test func theCaretStaysInTheSameParagraph() async throws {
    _ = try await open("# One\n\n* a\n* bcd\n\n\nLast words\n")
    let place = TextPosition(line: 6, column: 5)
    try await showSource(true)
    model.bridge!.select(from: place, to: place)
    try await showSource(false)
    press("X")
    #expect(try await markdown().contains("Last Xwords"))
    try await showSource(true)
    // The visual editor writes one empty line where the file had two.
    #expect(try await caret() == [5, 6])
  }

  @Test func tabsFollowTheWindowAndKeepTheirTextWhileAsleep() async throws {
    let url = try await open(unusual)
    let first = model
    try await showSource(true)
    try await typeAtTheStart()
    _ = try await open("second\n", name: "b.md")
    #expect(model.showsSource)
    await AppDelegate.shared.sleepUnusedDocuments(keeping: 0)
    #expect(!first.isAwake)
    controller.select(first)
    try await first.waitUntilAwake()
    #expect(try await markdown() == "x" + unusual)
    controller.undo(nil)
    try await waitUntil("undo still works after waking") { !first.isEdited }
    controller.redo(nil)
    try await first.save()
    #expect(try read(url) == "x" + unusual)
  }

  @Test func aSleepingTabChangesItsModeWhenItWakes() async throws {
    let url = try await open(unusual)
    let first = model
    _ = try await open("second\n", name: "b.md")
    await AppDelegate.shared.sleepUnusedDocuments(keeping: 0)
    try await showSource(true)
    controller.select(first)
    try await first.waitUntilAwake()
    try await waitUntil("the source shows") { first.showsSource }
    await first.finishSaving()
    #expect(try await markdown() == unusual)
    try await typeAtTheStart()
    try await first.save()
    #expect(try read(url) == "x" + unusual)
  }

  @Test func unsavedSourceComesBackAfterARestart() async throws {
    let url = try await open(unusual)
    try await showSource(true)
    try await typeAtTheStart()
    await model.refreshEditedState()
    let saved = await controller.saved(discarding: [])
    #expect(saved.isSource == true)
    controller.workspace.close(model)

    let next = AppDelegate.shared.makeWindow()
    defer { next.window?.close() }
    next.restore(saved)
    let restored = try #require(next.workspace.current)
    try await restored.waitUntilAwake()
    #expect(restored.showsSource && restored.isEdited)
    try await restored.save()
    #expect(try read(url) == "x" + unusual)
  }

  @Test func showsAnotherAppsChange() async throws {
    let url = try await open("one\n")
    try await showSource(true)
    try Data("* two\n".utf8).write(to: url)
    try await waitUntil("the new text shows") { try await self.markdown() == "* two\n" }
    #expect(!model.isEdited)
    try await showSource(false)
    #expect(!model.isEdited)
  }

  @Test func recoversWhenTheWebProcessDies() async throws {
    let url = try await open(unusual)
    try await showSource(true)
    try await typeAtTheStart()
    await model.refreshEditedState()
    let process = try #require(web.value(forKey: "_webProcessIdentifier") as? Int32)
    #expect(kill(process, SIGKILL) == 0)
    try await waitUntil("the editor comes back", seconds: 10) { model.notice != nil }
    try await model.save()
    #expect(try read(url) == "x" + unusual)
  }

  @Test func findsAndReplaces() async throws {
    _ = try await open("one two one\n\nOne\n")
    try await showSource(true)
    let bridge = model.bridge!
    var options = SearchOptions()
    #expect(await bridge.search("one", options, selectingMatch: true) == SearchState(index: 0, count: 3))
    #expect(await bridge.find(next: false).index == 2)
    options.isCaseSensitive = true
    #expect(await bridge.search("one", options, selectingMatch: true).count == 2)
    options.isRegularExpression = true
    #expect(await bridge.search("(", options, selectingMatch: false).error != nil)
    _ = await bridge.search("(o)(ne)", options, selectingMatch: true)
    _ = await bridge.replace(with: "$2-$1$$", options, all: true)
    #expect(try await markdown() == "ne-o$ two ne-o$\n\nOne\n")
    controller.undo(nil)
    try await waitUntil("one undo reverts all") { try await self.markdown() == "one two one\n\nOne\n" }
  }

  @Test func theOutlineSkipsCodeAndFrontMatter() async throws {
    _ = try await open("---\ntitle: x\n---\n\n# A *b*\n\n```\n# no\n```\n\nC\n---\n\n### D ###\n")
    try await showSource(true)
    try await waitUntil("three headings") { self.model.headings.map(\.text) == ["A b", "C", "D"] }
    #expect(model.headings.map(\.level) == [1, 2, 3])
    model.bridge!.reveal(heading: model.headings[2].id)
    try await waitUntil("the caret is at the heading") { try await self.caret() == [13, 0] }
    #expect(model.activeHeading == model.headings[2].id)
  }

  @Test func readingModeBlocksTyping() async throws {
    _ = try await open("text\n")
    model.setReadOnly(true)
    try await showSource(true)
    press("x")
    #expect(try await markdown() == "text\n")
    model.setReadOnly(false)
    try await waitUntil("typing is allowed") {
      try await self.js("return document.querySelector('.CodeMirror').CodeMirror.getOption('readOnly')") as? Bool == false
    }
    press("x")
    let text = try await markdown()
    #expect(text == "xtext\n", "\(text.debugDescription)")
  }

  /// WebKit looks at the caret's old place in the hidden document, which once froze the page for seconds.
  @Test(arguments: [0, 2]) func opensALargeFileInReasonableTime(secondsOfReading: Int) async throws {
    let text = (1...12_000).map { "Line \($0) with *some* text and a [link](https://example.com).\n" }.joined(separator: "\n")
    _ = try await open(text)
    try await Task.sleep(for: .seconds(secondsOfReading))
    let start = ContinuousClock.now
    workspace.modes.isSource = true
    try await waitUntil("the source shows", seconds: 10) { self.model.showsSource }
    print("SOURCE \(text.utf8.count) bytes: \(ContinuousClock.now - start)")
    let typing = ContinuousClock.now
    for _ in 0..<5 { press("x") }
    #expect(try await markdown().hasPrefix("xxxxx"))
    print("SOURCE 5 keys: \(ContinuousClock.now - typing)")
  }
}
}
