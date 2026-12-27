import AppKit
import MarkTextCore
import Testing

@testable import MarkTextNative

extension AppTests {
@MainActor @Suite(.serialized) final class SettingsTests: AppTestCase {
  /// Changes settings without writing to the user's own, and applies them.
  private func use(_ values: [String: Any]) async {
    UserDefaults.standard.register(defaults: values)
    await AppDelegate.shared.applySettings()
  }

  private func restoreDefaults() async { await use(Preferences.defaults) }

  private func style(_ property: String, of selector: String = "body") async throws -> String {
    try await js("return getComputedStyle(document.querySelector('\(selector)')).\(property)") as? String ?? ""
  }

  @Test func everySettingExistsAndHasAValidDefault() throws {
    let settings = SettingsPage.allCases.flatMap(\.sections).flatMap(\.settings)
    #expect(Set(settings.map(\.id)).count == settings.count)
    for setting in settings {
      let value = try #require(Preferences.defaults[setting.id] as? AnyHashable, "\(setting.id)")
      switch setting.kind {
      case .toggle: #expect(value is Bool, "\(setting.id)")
      case .choice(let options): #expect(options.contains { $0.value == value }, "\(setting.id)")
      case .number(let range, _, _): #expect(range.contains((value as! NSNumber).doubleValue), "\(setting.id)")
      case .theme: #expect(Theme.all.contains { $0.id == value as? String }, "\(setting.id)")
      default: break
      }
    }
    #expect(SettingsView.sections(matching: "code font").flatMap(\.settings).contains { $0.id == "codeFontFamily" })
    #expect(SettingsView.sections(matching: "zzz").isEmpty)
  }

  @Test func everyThemeHasItsOwnColors() {
    #expect(Theme.all.count == 33)
    for theme in Theme.all.dropFirst() {
      #expect(theme.background != .white, "\(theme.id)")
      #expect(theme.accent != Theme.all[0].accent, "\(theme.id)")
    }
    #expect(Theme.all.filter { !$0.isDark }.count == 10)
  }

  @Test func appliesAThemeToThePageAndTheWindow() async throws {
    _ = try await open("text\n")
    await use(["followSystemTheme": false, "theme": "nord"])
    try await waitUntil("nord background") { try await self.style("backgroundColor") == "rgb(46, 52, 64)" }
    #expect(controller.window?.appearance?.name == .darkAqua)
    await use(["theme": "solarized-light"])
    try await waitUntil("solarized background") { try await self.style("backgroundColor") == "rgb(253, 246, 227)" }
    #expect(controller.window?.appearance?.name == .aqua)
    // A document opened later gets the theme too.
    _ = try await open("next\n", name: "b.md")
    try await waitUntil("same background") { try await self.style("backgroundColor") == "rgb(253, 246, 227)" }
    await restoreDefaults()
  }

  @Test func appliesTextOptionsAndCustomStyles() async throws {
    _ = try await open("text\n")
    await use(["fontSize": 24, "customCss": ".mu-container { letter-spacing: 3px }", "textDirection": "rtl", "editorLineWidth": "300px"])
    try await waitUntil("font size") { try await self.style("fontSize", of: ".mu-container") == "24px" }
    #expect(try await style("letterSpacing", of: ".mu-container") == "3px")
    #expect(try await style("direction", of: ".mu-container") == "rtl")
    #expect(try await style("maxWidth", of: ".mu-container") == "400px")
    #expect(!model.isEdited)
    await restoreDefaults()
  }

  @Test func anOptionThatChangesTheMarkdownIsNotAnEdit() async throws {
    let url = try await open("- a\n  - b\n")
    let first = model
    _ = try await open("- c\n  - d\n", name: "b.md")
    await AppDelegate.shared.sleepUnusedDocuments(keeping: 0)
    await use(["listIndentation": 4])
    #expect(!model.isEdited)
    controller.select(first)
    try await first.waitUntilAwake()
    await first.refreshEditedState()
    #expect(!first.isEdited)
    try await first.save()
    #expect(try read(url) == "- a\n  - b\n")
    await restoreDefaults()
  }

  @Test func typingWhileAnOptionChangesIsNeverLost() async throws {
    let url = try await open("- a\n  - b\n")
    for number in 0..<20 {
      press("x")
      let change = Task { await use(["listIndentation": number % 2 == 0 ? 4 : 2]) }
      press("y")
      await change.value
      press("z")
    }
    try await model.save()
    let typed = String(repeating: "xyz", count: 20)
    #expect(try read(url).contains(typed))
    await model.refreshEditedState()
    #expect(!model.isEdited)
    await restoreDefaults()
  }

  @Test func aSingleKeyDuringAnOptionChangeCountsAsAnEdit() async throws {
    let url = try await open("- a\n  - b\n")
    for number in 0..<10 {
      press("x")
      await use(["listIndentation": number % 2 == 0 ? 4 : 2])
      await model.refreshEditedState()
      #expect(model.isEdited)
      try await model.save()
      #expect(try read(url).contains(String(repeating: "x", count: number + 1)))
    }
    await restoreDefaults()
  }

  @Test func typewriterModeKeepsTheLineInPlace() async throws {
    _ = try await open((1...100).map { "Line \($0)\n" }.joined(separator: "\n"))
    workspace.modes.isTypewriter = true
    workspace.modes.isFocused = true
    model.bridge!.select(from: TextPosition(line: 120, column: 0), to: TextPosition(line: 120, column: 0))
    try await Task.sleep(for: .milliseconds(200))
    press("x")
    try await waitUntil("the caret is at the typewriter line") {
      let top = try await self.js("return getSelection().getRangeAt(0).getBoundingClientRect().top") as? Double ?? 0
      return abs(top - 320) < 30
    }
    #expect(try await js("return document.querySelector('.mu-focus-mode') !== null") as? Bool == true)
  }

  @Test func folderRulesApplyAtOnce() async throws {
    for name in ["a.md", ".hidden.md", "b.md", "drafts/c.md"] { _ = try file(name, "x") }
    controller.addFolder(folder)
    let tree = workspace.folders
    func names() -> [String] { tree.children(of: tree.roots[0]).map(\.name) }
    await use(["fileSortBy": "title"])
    #expect(names() == ["drafts", "a.md", "b.md"])
    await use(["showHiddenFiles": true, "treePathExcludePatterns": ["drafts", "b.*"], "fileSortOrder": "desc"])
    #expect(names() == ["a.md", ".hidden.md"])
    await restoreDefaults()
  }

  @Test func opensFilesForReadingAndUsesTheFormatForNewFiles() async throws {
    await use(["defaultOpenMode": "read", "endOfLine": "crlf", "defaultEncoding": "utf16le"])
    _ = try await open("text\n")
    #expect(model.isReadOnly)
    try await controller.openEmptyTab()
    #expect(!model.isReadOnly && !model.isEdited)
    #expect(model.format.lineEnding == .crlf && model.format.encoding.name == "utf16le")
    await restoreDefaults()
  }

  @Test func outlineCanMoveToTheLeftSidebar() async throws {
    await use(["tocPosition": "left"])
    controller.toggleOutline(nil)
    #expect(workspace.pane == .outline)
    await use(["tocPosition": "right"])
    #expect(workspace.pane == .files)
    await restoreDefaults()
  }
}
}
