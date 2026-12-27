import AppKit

/// The language of the interface. The texts are in `Localizable.xcstrings`, under their English wording.
enum AppLanguage {
  static let setting = "language"

  /// MarkText's names for its languages, and the system's.
  static let all: [(name: String, system: String, title: String)] = [
    ("en", "en", "English"), ("de", "de", "Deutsch"), ("es", "es", "Español"), ("fr", "fr", "Français"), ("it", "it", "Italiano"),
    ("ja", "ja", "日本語"), ("ko", "ko", "한국어"), ("nl", "nl", "Nederlands"), ("pl", "pl", "Polski"), ("pt", "pt", "Português"),
    ("ru", "ru", "Русский"), ("tr", "tr", "Türkçe"), ("zh-CN", "zh-Hans", "简体中文"), ("zh-TW", "zh-Hant", "繁體中文"),
  ]

  /// MarkText's name for the language that the app runs in, for the editor page.
  static var current: String {
    let running = Bundle.main.preferredLocalizations.first ?? "en"
    return all.first { $0.system == running }?.name ?? "en"
  }

  /// Takes effect at the next launch. Without a choice, the app follows System Settings.
  static func choose(_ name: String?) {
    let system = all.first { $0.name == name }?.system
    UserDefaults.standard.set(system.map { [$0] }, forKey: "AppleLanguages")
  }
}

extension NSMenu {
  convenience init(localized title: String.LocalizationValue) { self.init(title: String(localized: title)) }
}
