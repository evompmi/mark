import Foundation

public enum LineEnding: String, Codable, Sendable {
  case lf, crlf

  var characters: String { self == .lf ? "\n" : "\r\n" }
}

/// What happens to the newlines at the end of a document on save. The raw values are
/// MarkText's `trimTrailingNewline` preference.
public enum TrailingNewline: Int, Codable, Sendable {
  case trimAll = 0
  case ensureSingle = 1
  /// As a preference: detect from the file. On a loaded document: it ended with several.
  case preserve = 2
  case untouched = 3

  static func detect(in text: String) -> TrailingNewline {
    let end = text.utf8.suffix(2)
    if end.isEmpty { return .untouched }
    if end.elementsEqual([0x0A, 0x0A]) { return .preserve }
    return end.last == 0x0A ? .ensureSingle : .trimAll
  }

  public func apply(to text: String) -> String {
    guard self == .trimAll || self == .ensureSingle else { return text }
    var scalars = text.unicodeScalars
    while let last = scalars.last, last == "\n" || last == "\r" { scalars.removeLast() }
    if self == .ensureSingle, !scalars.isEmpty { scalars.append("\n") }
    return String(scalars)
  }
}

// Swift treats "\r\n" as one character, so everything here works on bytes or scalars.
enum LineEndings {
  /// MarkText's rules, including that a lone newline at the very start doesn't count.
  static func scan(_ text: String) -> (lf: Bool, crlf: Bool) {
    var lf = false
    var crlf = false
    var previous: UInt8?
    for byte in text.utf8 {
      if byte == 0x0A {
        if previous == 0x0D { crlf = true } else if previous != nil { lf = true }
        if lf && crlf { break }
      }
      previous = byte
    }
    return (lf || text.utf8.elementsEqual([0x0A]), crlf)
  }

  static func convert(_ text: String, to ending: LineEnding) -> String {
    let unified = text.replacing(/\r\n/.matchingSemantics(.unicodeScalar), with: "\n")
    return ending == .lf ? unified : unified.replacing(/\n/.matchingSemantics(.unicodeScalar), with: "\r\n")
  }
}
