import Foundation

/// A file name pattern such as `*.tmp` or `**/drafts/**`, as in MarkText's exclusion rules.
public struct GlobPattern: Sendable {
  private let expression: String
  private let matchesNameOnly: Bool

  public init(_ pattern: String) {
    matchesNameOnly = !pattern.contains("/")
    expression = "^" + Self.translate(pattern) + "$"
  }

  /// A pattern without a slash is compared with the last part of the path only.
  public func matches(_ path: String) -> Bool {
    let subject = matchesNameOnly ? (path as NSString).lastPathComponent : path
    return subject.range(of: expression, options: .regularExpression) != nil
  }

  private static func translate(_ pattern: String) -> String {
    var result = ""
    var rest = Substring(pattern)
    var openBraces = 0
    while let character = rest.first {
      if rest.hasPrefix("**/") {
        result += "(?:.*/)?"
        rest = rest.dropFirst(3)
        continue
      }
      if rest.hasPrefix("**") {
        result += ".*"
        rest = rest.dropFirst(2)
        continue
      }
      rest = rest.dropFirst()
      switch character {
      case "*": result += "[^/]*"
      case "?": result += "[^/]"
      case "{" where rest.contains("}"):
        result += "(?:"
        openBraces += 1
      case "}" where openBraces > 0:
        result += ")"
        openBraces -= 1
      case "," where openBraces > 0: result += "|"
      case "[":
        guard let end = rest.firstIndex(of: "]"), end != rest.startIndex else { result += "\\["; continue }
        var set = rest[..<end].replacing("\\", with: "\\\\").replacing("[", with: "\\[")
        if set.hasPrefix("!") { set = "^" + set.dropFirst() }
        result += "[\(set)]"
        rest = rest[rest.index(after: end)...]
      default: result += NSRegularExpression.escapedPattern(for: String(character))
      }
    }
    return result
  }
}
