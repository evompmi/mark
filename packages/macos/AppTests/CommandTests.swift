import AppKit
import MarkTextCore
import Testing

@testable import Mark

extension AppTests {
@MainActor @Suite(.serialized) final class CommandTests: AppTestCase {
  private func use(_ shortcuts: [String: String]) async {
    Preferences.shared[Shortcuts.setting] = shortcuts
    await AppDelegate.shared.applySettings()
  }

  private func item(_ id: String) throws -> NSMenuItem { try #require(Shortcuts.entries.first { $0.id == id }).item }
  private func commands() -> [Command] { Command.all(for: controller) }

  // MARK: Shortcuts

  @Test(arguments: [
    ("Command+Shift+P", "⇧⌘P"), ("Ctrl+Alt+E", "⌃⌥E"), ("CmdOrCtrl+=", "⌘="), ("Ctrl+Shift+Tab", "⌃⇧⇥"), ("F5", "F5"),
    ("Command+PageUp", "⌘⇞"), ("Command+Plus", "⌘+"), ("Command+Backspace", "⌘⌫"),
  ])
  func readsMarkTextsShortcuts(_ text: String, _ displayed: String) throws {
    let shortcut = try #require(Shortcut(text))
    #expect(shortcut.displayed == displayed)
    #expect(Shortcut(shortcut.stored) == shortcut)
    #expect(shortcut.isUsable)
  }

  @Test func rejectsWhatWouldTypeText() {
    #expect(Shortcut("Command") == nil && Shortcut("") == nil && Shortcut("Command+A+B") == nil)
    #expect(Shortcut("Option+A")?.isUsable == false && Shortcut("Shift+A")?.isUsable == false && Shortcut("Up")?.isUsable == false)
  }

  @Test func everyCommandHasItsOwnName() {
    #expect(Shortcuts.entries.count > 90)
    #expect(Set(Shortcuts.entries.map(\.id)).count == Shortcuts.entries.count)
    #expect(!Shortcuts.entries.contains { $0.title.hasPrefix("About") })
    #expect(Shortcuts.entries.allSatisfy { Shortcuts.shortcut(for: $0.id)?.isUsable != false })
  }

  @Test func usesTheChosenShortcuts() async throws {
    await use(["format.strong": "Command+Control+K", "format.emphasis": "", "format.underline": "nonsense"])
    #expect(try item("format.strong").keyEquivalent == "k")
    #expect(try item("format.strong").keyEquivalentModifierMask == [.command, .control])
    #expect(try item("format.emphasis").keyEquivalent == "")
    #expect(try item("format.underline").keyEquivalent == "u")
    #expect(Shortcuts.owner(of: Shortcut("Command+D")!, besides: "format.strong")?.id == "format.strike")
    await use([:])
    #expect(try item("format.strong").keyEquivalent == "b")
    #expect(try item("tabs.cycleBackward").keyEquivalent == "\u{19}")
  }

  @Test func aShortcutMovesFromOneCommandToAnother() throws {
    Shortcuts.set(Shortcut("Command+B"), for: "format.superscript")
    #expect(try item("format.superscript").keyEquivalent == "b")
    #expect(try item("format.strong").keyEquivalent == "")
    Shortcuts.set(Shortcuts.original("format.strong"), for: "format.strong")
    #expect(try item("format.strong").keyEquivalent == "b" && item("format.superscript").keyEquivalent == "")
    #expect(!Shortcuts.isCustom("format.strong") && Shortcuts.isCustom("format.superscript"))
    Shortcuts.resetAll()
    #expect(!Shortcuts.isCustom("format.superscript"))
  }

  /// The system adds one of Enter Full Screen, which reacts to its shortcut too.
  @Test func hiddenCopiesFollowTheChosenShortcut() async throws {
    let original = try item("window.toggle-full-screen")
    let copy = original.copy() as! NSMenuItem
    copy.isHidden = true
    original.menu?.addItem(copy)
    defer { copy.menu?.removeItem(copy) }
    await use(["window.toggle-full-screen": "Command+Control+K"])
    #expect(copy.keyEquivalent == "k")
    await use([:])
    #expect(copy.keyEquivalent == "f" && original.keyEquivalent == "f")
  }

  @Test func findsShortcutsInTheSettings() {
    #expect(ShortcutsView.entries(matching: "format bold").map(\.id) == ["format.strong"])
    #expect(ShortcutsView.entries(matching: "⌥⌘S").map(\.id) == ["view.source-code-mode"])
  }

  // MARK: Palette

  @Test func offersOnlyWhatWorksNow() async throws {
    _ = try await open("word\n")
    var ids = Set(commands().map(\.id))
    #expect(ids.isSuperset(of: ["format.strong", "file.save", "window.change-theme", "file.change-encoding", "file.preferences", "window.minimize"]))
    #expect(!ids.contains("view.command-palette"))
    #expect(ids.count == commands().count)
    workspace.modes.isSource = true
    ids = Set(commands().map(\.id))
    #expect(!ids.contains("format.strong") && !ids.contains("view.focus-mode") && ids.contains("file.save"))
    #expect(commands().first { $0.id == "view.source-code-mode" }?.isOn == true)
  }

  @Test func runsACommandAndAChoice() async throws {
    _ = try await open("word\n")
    model.bridge!.selectAll()
    let palette = CommandPalette(commands: commands())
    palette.text = "bold"
    #expect(palette.rows.first?.title == "Bold" && palette.rows.first?.shortcut == "⌘B")
    guard case .close(let bold) = palette.choose(0) else { Issue.record("closes"); return }
    bold()
    try await waitUntil("the word is bold") { try await self.markdown() == "**word**\n" }

    palette.text = "line ending"
    guard case .stay = palette.choose(0) else { Issue.record("shows the choices"); return }
    #expect(palette.text.isEmpty && palette.rows.count == 2 && palette.selection == 0)
    palette.text = "crlf"
    guard case .close(let crlf) = palette.choose(0) else { Issue.record("closes"); return }
    crlf()
    #expect(model.format.lineEnding == .crlf)
  }

  @Test func ranksTheBestMatchFirst() async throws {
    _ = try await open("word\n")
    func first(_ text: String) -> String? { CommandPalette.rank(commands(), for: text).first?.id }
    #expect(first("save") == "file.save")
    #expect(first("mode source") == "view.source-code-mode")
    #expect(first("paragraph quote") == "paragraph.quote-block")
    #expect(first("tpwr") == "view.typewriter-mode")
    #expect(first("zzzz") == nil)
  }
}
}
