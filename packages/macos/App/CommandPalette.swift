import AppKit
import MarkTextCore
import Observation

struct Command: Identifiable {
  enum Action {
    case run(() -> Void)
    case choose([Command])
  }

  let id: String
  let title: String
  var menu = ""
  var shortcut = ""
  /// The choice that applies now, or a mode that is on.
  var isOn = false
  let action: Action
}

/// Finds a command by name and runs it.
@Observable final class CommandPalette: PaletteModel {
  private(set) var prompt = String(localized: "Type a command")
  let emptyTitle = String(localized: "No Matching Commands")
  let isLoading = false
  var selection = 0
  var text = "" { didSet { update() } }
  private(set) var matches: [Command] = []
  private var commands: [Command]

  init(commands: [Command]) {
    self.commands = commands
    matches = commands
  }

  var rows: [PaletteRow] {
    matches.map { command in
      var symbol = command.isOn ? "checkmark" : ""
      if case .choose = command.action { symbol = "ellipsis" }
      return PaletteRow(id: command.id, symbol: symbol, title: command.title, detail: command.menu, shortcut: command.shortcut)
    }
  }

  func choose(_ index: Int) -> PaletteChoice {
    guard let command = matches[safe: index] else { return .stay }
    switch command.action {
    case .run(let action): return .close(action)
    case .choose(let choices):
      commands = choices
      prompt = command.title
      text = ""
      selection = choices.firstIndex(where: \.isOn) ?? 0
      return .stay
    }
  }

  private func update() {
    selection = 0
    matches = Self.rank(commands, for: text)
  }

  /// Best matches first: titles that start with the text, titles that contain every word, titles
  /// and menus together, then titles with the same letters in order.
  static func rank(_ commands: [Command], for text: String) -> [Command] {
    let query = text.lowercased().trimmingCharacters(in: .whitespaces)
    guard !query.isEmpty else { return commands }
    let words = query.split(separator: " ")
    func score(_ command: Command) -> Int? {
      let title = command.title.lowercased()
      if title.hasPrefix(query) { return 0 }
      if words.allSatisfy({ title.contains($0) }) { return 1 }
      if words.allSatisfy({ "\(command.menu.lowercased()) \(title)".contains($0) }) { return 2 }
      var rest = query.replacing(" ", with: "")[...]
      for character in title where character == rest.first { rest.removeFirst() }
      return rest.isEmpty ? 3 : nil
    }
    let scored = commands.enumerated().compactMap { index, command in score(command).map { (score: $0, index: index, command: command) } }
    return scored.sorted { ($0.score, $0.index) < ($1.score, $1.index) }.map(\.command)
  }
}

extension Command {
  /// Everything that can be done in this window now: the menu bar's commands, and choices that are
  /// otherwise in the settings or the status bar.
  static func all(for controller: WorkspaceWindowController) -> [Command] {
    Shortcuts.entries.compactMap { menuCommand($0, controller) } + choices(for: controller)
  }

  private static func menuCommand(_ entry: Shortcuts.Entry, _ controller: WorkspaceWindowController) -> Command? {
    let item = entry.item
    guard !item.isHidden, entry.id != "view.command-palette", let action = item.action, let target = target(of: action, in: controller.window)
    else { return nil }
    // This also brings the title and the checkmark up to date.
    if let validator = target as? any NSMenuItemValidation, !validator.validateMenuItem(item) { return nil }
    return Command(
      id: entry.id, title: item.title.replacing("…", with: ""), menu: entry.menu, shortcut: Shortcuts.shortcut(for: entry.id)?.displayed ?? "",
      isOn: item.state == .on, action: .run { NSApp.sendAction(action, to: target, from: item) })
  }

  /// What the menu would find, even while the palette has the keyboard.
  private static func target(of action: Selector, in window: NSWindow?) -> NSObject? {
    var responder = window?.firstResponder ?? window
    while let current = responder {
      if current.responds(to: action) { return current }
      responder = current.nextResponder
    }
    return [NSApp, AppDelegate.shared].first { $0.responds(to: action) }
  }

  private static func choices(for controller: WorkspaceWindowController) -> [Command] {
    let preferences = Preferences.shared
    func setting(_ id: String, _ title: String.LocalizationValue, _ key: String, _ options: [(title: String, value: AnyHashable)]) -> Command {
      let current = preferences[key] as? AnyHashable
      return Command(
        id: id, title: String(localized: title), menu: String(localized: "Settings"),
        action: .choose(
          options.map { option in
            Command(id: "\(id).\(option.value)", title: option.title, isOn: option.value == current, action: .run { preferences[key] = option.value.base })
          }))
    }
    let followsSystem = preferences.bool("followSystemTheme")
    let isDark = ThemeModel.shared.current.isDark
    var commands = [
      setting(
        "window.change-theme", "Change Theme", followsSystem ? isDark ? "darkModeTheme" : "lightModeTheme" : "theme",
        Theme.all.filter { !followsSystem || $0.isDark == isDark }.map { ($0.title, $0.id) }),
      setting("file.zoom", "Zoom", "zoom", stride(from: 0.5, through: 2, by: 0.125).map { (value: Double) in (value.formatted(.percent.precision(.fractionLength(0...1))), value) }),
      setting("view.text-direction", "Text Direction", "textDirection", [(String(localized: "Left to Right"), "ltr"), (String(localized: "Right to Left"), "rtl")]),
    ]
    guard let tab = controller.workspace.current, !tab.isReadOnly else { return commands }

    func format<Value: Equatable>(
      _ id: String, _ title: String.LocalizationValue, _ path: WritableKeyPath<DocumentFormat, Value>, _ options: [(title: String, value: Value)]
    ) -> Command {
      Command(
        id: id, title: String(localized: title), menu: String(localized: "Document"),
        action: .choose(
          options.map { option in
            Command(id: "\(id).\(option.value)", title: option.title, isOn: tab.format[keyPath: path] == option.value, action: .run { tab.format[keyPath: path] = option.value })
          }))
    }
    commands += [
      format(
        "file.change-encoding", "Change Encoding", \.encoding,
        TextEncoding.displayNames.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }.map { ($0.value, TextEncoding($0.key)) }),
      format("file.line-ending", "Change Line Ending", \.lineEnding, [(String(localized: "LF (macOS and Linux)"), .lf), (String(localized: "CRLF (Windows)"), .crlf)]),
      format(
        "file.trailing-newline", "Empty Lines at the End", \.trailingNewline,
        [(String(localized: "Remove"), .trimAll), (String(localized: "Keep One"), .ensureSingle), (String(localized: "Don’t Change"), .untouched)]),
    ]
    return commands
  }
}
