import AppKit

/// A key with its modifiers. Stored as MarkText does, such as `Command+Shift+P`.
struct Shortcut: Equatable {
  /// As in `NSMenuItem.keyEquivalent`, and never an uppercase letter.
  var key: String
  var modifiers: NSEvent.ModifierFlags

  private static let modifierNames: [(flag: NSEvent.ModifierFlags, symbol: String, names: [String])] = [
    (.control, "⌃", ["Control", "Ctrl"]), (.option, "⌥", ["Option", "Alt"]), (.shift, "⇧", ["Shift"]),
    (.command, "⌘", ["Command", "Cmd", "CmdOrCtrl", "CommandOrControl", "Super", "Meta"]),
  ]

  private typealias SpecialKey = (key: String, symbol: String, names: [String])
  private static let specialKeys: [SpecialKey] = namedKeys + functionKeys
  private static let functionKeys: [SpecialKey] = (1...20).map { number in
    let name = "F\(number)"
    return (String(UnicodeScalar(UInt16(0xF703 + number))!), name, [name])
  }
  private static let namedKeys: [SpecialKey] = [
    ("\t", "⇥", ["Tab"]), ("\r", "↩", ["Enter", "Return"]), (" ", "Space", ["Space"]), ("\u{8}", "⌫", ["Backspace"]),
    ("\u{F728}", "⌦", ["Delete"]), ("\u{1B}", "⎋", ["Escape", "Esc"]), ("+", "+", ["Plus"]), ("\u{F700}", "↑", ["Up"]),
    ("\u{F701}", "↓", ["Down"]), ("\u{F702}", "←", ["Left"]), ("\u{F703}", "→", ["Right"]), ("\u{F729}", "↖", ["Home"]),
    ("\u{F72B}", "↘", ["End"]), ("\u{F72C}", "⇞", ["PageUp"]), ("\u{F72D}", "⇟", ["PageDown"]),
  ]

  init(key: String, modifiers: NSEvent.ModifierFlags) {
    // Shift turns Tab into another character.
    self.key = key == "\u{19}" ? "\t" : key.lowercased()
    self.modifiers = modifiers.intersection([.command, .option, .control, .shift])
  }

  init?(_ text: String) {
    var modifiers: NSEvent.ModifierFlags = []
    var key: String?
    for part in text.split(separator: "+") {
      func matches(_ name: String) -> Bool { name.caseInsensitiveCompare(part) == .orderedSame }
      if let modifier = Self.modifierNames.first(where: { $0.names.contains(where: matches) }) {
        modifiers.insert(modifier.flag)
      } else {
        guard key == nil else { return nil }
        guard let found = Self.specialKeys.first(where: { $0.names.contains(where: matches) })?.key ?? (part.count == 1 ? String(part) : nil)
        else { return nil }
        key = found
      }
    }
    guard let key else { return nil }
    self.init(key: key, modifiers: modifiers)
  }

  init?(_ event: NSEvent) {
    guard let key = event.characters(byApplyingModifiers: []), !key.isEmpty else { return nil }
    // The keyboard's Delete key and the menu use different characters for it.
    self.init(key: key == "\u{7F}" ? "\u{8}" : key, modifiers: event.modifierFlags)
  }

  init?(_ item: NSMenuItem) {
    guard !item.keyEquivalent.isEmpty else { return nil }
    self.init(key: item.keyEquivalent, modifiers: item.keyEquivalentModifierMask)
  }

  /// Without ⌘ or ⌃, a key types a character. Function keys don't.
  var isUsable: Bool {
    !modifiers.isDisjoint(with: [.command, .control]) || (key.unicodeScalars.first.map { (0xF704...0xF717).contains($0.value) } ?? false)
  }

  var stored: String {
    let names = Self.modifierNames.filter { modifiers.contains($0.flag) }.map { $0.names[0] }
    return (names + [Self.specialKeys.first { $0.key == key }?.names[0] ?? key.uppercased()]).joined(separator: "+")
  }

  var displayed: String {
    Self.modifierNames.filter { modifiers.contains($0.flag) }.map(\.symbol).joined()
      + (Self.specialKeys.first { $0.key == key }?.symbol ?? key.uppercased())
  }
}

/// The user's own shortcuts, on top of the ones the menu starts with.
enum Shortcuts {
  /// Commands and their shortcuts, under MarkText's names. An empty one removes the shortcut.
  static let setting = "shortcuts"

  struct Entry: Identifiable {
    let id: String
    let title: String
    let menu: String
    let item: NSMenuItem
  }

  /// Every command that can have a shortcut, in the order of the menus.
  private(set) static var entries: [Entry] = []
  private static var defaults: [String: Shortcut] = [:]

  /// Call once, with the new menu bar.
  static func read(_ bar: NSMenu) {
    entries = []
    defaults = [:]
    func visit(_ menu: NSMenu, _ path: String) {
      for item in menu.items {
        if let submenu = item.submenu { visit(submenu, path.isEmpty ? submenu.title : path) }
        // The system names some items too, but not in this form.
        guard let id = item.identifier?.rawValue, id.wholeMatch(of: /[a-z]+(\.[A-Za-z0-9-]+)+/) != nil else { continue }
        let title = item.isHidden ? String(localized: "\(item.title) (Second Shortcut)") : item.title
        entries.append(Entry(id: id, title: title.replacing("…", with: ""), menu: path, item: item))
        defaults[id] = Shortcut(item)
      }
    }
    visit(bar, "")
    apply()
  }

  private static var chosen: [String: String] { Preferences.shared[setting] as? [String: String] ?? [:] }

  static func isCustom(_ id: String) -> Bool { chosen[id] != nil }

  static func shortcut(for id: String) -> Shortcut? {
    guard let text = chosen[id] else { return defaults[id] }
    if text.isEmpty { return nil }
    // Something unreadable must not take a working shortcut away.
    return Shortcut(text) ?? defaults[id]
  }

  static func owner(of shortcut: Shortcut, besides id: String) -> Entry? {
    entries.first { $0.id != id && self.shortcut(for: $0.id) == shortcut }
  }

  /// Takes the shortcut away from any other command. `nil` leaves the command without one.
  static func set(_ shortcut: Shortcut?, for id: String) {
    var values = chosen
    if let shortcut, let owner = owner(of: shortcut, besides: id) { values[owner.id] = "" }
    values[id] = shortcut == defaults[id] ? nil : shortcut?.stored ?? ""
    Preferences.shared[setting] = values
    apply()
  }

  static func original(_ id: String) -> Shortcut? { defaults[id] }

  static func resetAll() {
    Preferences.shared[setting] = nil
    apply()
  }

  static func apply() {
    for entry in entries {
      let copies = entry.item.menu?.items.filter { $0 !== entry.item && $0.identifier == entry.item.identifier } ?? []
      let shortcut = shortcut(for: entry.id)
      // AppKit expects this character for Shift and Tab.
      let isBacktab = shortcut?.key == "\t" && shortcut?.modifiers.contains(.shift) == true
      // The system adds a hidden copy of Enter Full Screen, which would keep the old shortcut.
      for item in [entry.item] + copies {
        item.keyEquivalentModifierMask = shortcut?.modifiers ?? []
        item.keyEquivalent = isBacktab ? "\u{19}" : shortcut?.key ?? ""
      }
    }
  }
}
