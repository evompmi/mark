import Foundation
import Observation

/// The user's settings, under MarkText's names and with its defaults. Kept in `UserDefaults`.
@Observable final class Preferences {
  static let shared = Preferences(isTemporary: AppDelegate.isRunningTests)

  /// Called after each change.
  @ObservationIgnored var onChange: () -> Void = {}
  // `UserDefaults` doesn't tell views about changes.
  private var version = 0
  /// Tests use these, so they neither depend on the user's settings nor change them.
  @ObservationIgnored private var temporaryValues: [String: Any]?

  private init(isTemporary: Bool) { if isTemporary { temporaryValues = [:] } }

  static let defaults: [String: Any] = {
    let url = Bundle.main.url(forResource: "DefaultPreferences", withExtension: "json")!
    let shared = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    // Settings that MarkText lacks, or whose default suits this app better.
    let own: [String: Any] = [
      "cjkEmphasis": true, "showHiddenFiles": false, "tocPosition": "right",
      // MarkText keeps these in another file. Without a folder, `ImageStore.defaultFolder` is used.
      "imageFolderPath": "", "language": "", "currentUploader": "picgo", "cliScript": "",
    ]
    return shared.merging(own) { $1 }
  }()

  subscript(key: String) -> Any? {
    get {
      _ = version
      if let temporaryValues { return temporaryValues[key] ?? Self.defaults[key] }
      return UserDefaults.standard.object(forKey: key)
    }
    set {
      if temporaryValues != nil { temporaryValues?[key] = newValue } else {
        UserDefaults.standard.set(newValue, forKey: key)
        if key == AppLanguage.setting { AppLanguage.choose(newValue as? String) }
      }
      version += 1
      onChange()
    }
  }

  func bool(_ key: String) -> Bool { self[key] as? Bool ?? false }
  func string(_ key: String) -> String { self[key] as? String ?? "" }
  func double(_ key: String) -> Double { (self[key] as? NSNumber)?.doubleValue ?? 0 }
}
