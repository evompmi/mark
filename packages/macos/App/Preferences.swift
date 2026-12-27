import Foundation
import Observation

/// The user's settings, under MarkText's names and with its defaults. Kept in `UserDefaults`.
@Observable final class Preferences {
  static let shared = Preferences()

  /// Called after each change.
  @ObservationIgnored var onChange: () -> Void = {}
  // `UserDefaults` doesn't tell views about changes.
  private var version = 0

  static let defaults: [String: Any] = {
    let url = Bundle.main.url(forResource: "DefaultPreferences", withExtension: "json")!
    let shared = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    // Settings that MarkText lacks, or whose default suits this app better.
    return shared.merging(["cjkEmphasis": true, "showHiddenFiles": false, "tocPosition": "right"]) { $1 }
  }()

  subscript(key: String) -> Any? {
    get {
      _ = version
      return UserDefaults.standard.object(forKey: key)
    }
    set {
      UserDefaults.standard.set(newValue, forKey: key)
      version += 1
      onChange()
    }
  }

  func bool(_ key: String) -> Bool { self[key] as? Bool ?? false }
  func string(_ key: String) -> String { self[key] as? String ?? "" }
  func double(_ key: String) -> Double { (self[key] as? NSNumber)?.doubleValue ?? 0 }
}
