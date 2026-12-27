import AppKit
import Observation
import SwiftUI

/// One of MarkText's themes. The page uses its style sheet; the window takes a few colours from it.
struct Theme: Identifiable, Equatable {
  let id: String
  let background: NSColor
  let text: NSColor
  let accent: NSColor
  let sidebar: NSColor

  private static let names = [
    "light", "ayu-light", "catppuccin-latte", "everforest-light", "graphite", "gruvbox-light", "rose-pine-dawn", "solarized-light",
    "tokyo-night-light", "ulysses", "dark", "ayu-dark", "ayu-mirage", "catppuccin-mocha", "cyberdream", "dracula", "everforest-dark",
    "gruvbox-dark", "horizon-dark", "kanagawa", "material-dark", "monokai-pro", "nightfox", "nord", "one-dark", "oxocarbon-dark",
    "palenight", "rose-pine", "rose-pine-moon", "solarized-dark", "synthwave-84", "tokyo-night", "tokyo-night-storm",
  ]
  /// Reads every style sheet, so only for lists of themes.
  static let all = names.map { Theme($0) }

  static func named(_ id: String) -> Theme { Theme(names.contains(id) ? id : names[0]) }

  /// The theme chosen for the system's present appearance, or for both.
  static var chosen: Theme {
    let preferences = Preferences.shared
    guard preferences.bool("followSystemTheme") else { return named(preferences.string("theme")) }
    let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    return named(preferences.string(isDark ? "darkModeTheme" : "lightModeTheme"))
  }

  init(_ id: String) {
    self.id = id
    let url = Bundle.main.url(forResource: "\(id).theme", withExtension: "css", subdirectory: "Themes")
    let css = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    func color(_ name: String) -> NSColor? { Self.color(name, in: css) }
    background = color("editorBgColor") ?? .white
    text = color("editorColor") ?? NSColor(white: 0.3, alpha: 1)
    accent = color("themeColor") ?? NSColor(red: 0.13, green: 0.71, blue: 0.44, alpha: 1)
    sidebar = color("sideBarBgColor") ?? background
  }

  var title: String { id.split(separator: "-").map(\.capitalized).joined(separator: " ") }
  var isDark: Bool { (background.usingColorSpace(.sRGB)?.brightnessComponent ?? 1) < 0.5 }
  /// The two basic themes keep the system's own window colours.
  var tintsWindow: Bool { id != "light" && id != "dark" }

  /// Reads a variable such as `--themeColor: #81a1c1;`.
  static func color(_ name: String, in css: String) -> NSColor? {
    guard let match = try? Regex("--\(name):\\s*([^;]+);").firstMatch(in: css), let value = match.output[1].substring else { return nil }
    if let reference = value.firstMatch(of: /^var\(--([\w-]+)\)$/) { return color(String(reference.1), in: css) }
    if let hex = value.wholeMatch(of: /#([0-9a-fA-F]{3,8})\s*/)?.1 {
      let digits = hex.count == 3 ? hex.map { "\($0)\($0)" }.joined() : String(hex)
      guard digits.count >= 6, let number = Int(digits.prefix(6), radix: 16) else { return nil }
      func part(_ shift: Int) -> CGFloat { CGFloat(number >> shift & 255) / 255 }
      return NSColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1)
    }
    guard value.hasPrefix("rgb") else { return nil }
    let numbers = value.matches(of: /[\d.]+/).compactMap { Double($0.output) }
    guard numbers.count >= 3 else { return nil }
    return NSColor(srgbRed: numbers[0] / 255, green: numbers[1] / 255, blue: numbers[2] / 255, alpha: numbers.count > 3 ? numbers[3] : 1)
  }
}

/// The theme that is showing, for views to observe.
@Observable final class ThemeModel {
  static let shared = ThemeModel()
  var current = Theme.named("light")
}

extension View {
  /// Paints the area in the theme's colour, unless the theme uses the system's.
  func themeBackground(_ color: KeyPath<Theme, NSColor>) -> some View { modifier(ThemeBackground(color: color)) }
}

/// A modifier of its own, so that it is drawn again when the theme changes.
private struct ThemeBackground: ViewModifier {
  let color: KeyPath<Theme, NSColor>

  func body(content: Content) -> some View {
    let theme = ThemeModel.shared.current
    content
      .background { if theme.tintsWindow { Color(nsColor: theme[keyPath: color]).ignoresSafeArea() } }
      .tint(theme.tintsWindow ? Color(nsColor: theme.accent) : nil)
  }
}
