import CED
import Foundation

/// A document's on-disk encoding. `name` uses MarkText's identifiers (for example `utf8`,
/// `cp1252`, `gbk`), so stored preferences and sessions stay readable by both apps.
public struct TextEncoding: Equatable, Hashable, Codable, Sendable {
  public var name: String
  public var hasBOM: Bool

  public init(_ name: String, hasBOM: Bool = false) {
    self.name = name
    self.hasBOM = hasBOM
  }

  public static let utf8 = TextEncoding("utf8")

  public static let displayNames: [String: String] = [
    "utf8": "UTF-8", "utf16be": "UTF-16 BE", "utf16le": "UTF-16 LE",
    "utf32be": "UTF-32 BE", "utf32le": "UTF-32 LE",
    "ascii": "Western (ISO 8859-1)", "latin3": "Western (ISO 8859-3)",
    "iso885915": "Western (ISO 8859-15)", "cp1252": "Western (Windows 1252)",
    "arabic": "Arabic (ISO 8859-6)", "cp1256": "Arabic (Windows 1256)",
    "latin4": "Baltic (ISO 8859-4)", "cp1257": "Baltic (Windows 1257)",
    "iso88592": "Central European (ISO 8859-2)", "windows1250": "Central European (Windows 1250)",
    "cp866": "Cyrillic (CP 866)", "iso88595": "Cyrillic (ISO 8859-5)",
    "koi8r": "Cyrillic (KOI8-R)", "koi8u": "Cyrillic (KOI8-U)", "cp1251": "Cyrillic (Windows 1251)",
    "iso885913": "Estonian (ISO 8859-13)",
    "greek": "Greek (ISO 8859-7)", "cp1253": "Greek (Windows 1253)",
    "hebrew": "Hebrew (ISO 8859-8)", "cp1255": "Hebrew (Windows 1255)",
    "latin5": "Turkish (ISO 8859-9)", "cp1254": "Turkish (Windows 1254)",
    "gb2312": "Simplified Chinese (GB2312)", "gb18030": "Simplified Chinese (GB18030)",
    "gbk": "Simplified Chinese (GBK)",
    "big5": "Traditional Chinese (Big5)", "big5hkscs": "Traditional Chinese (Big5-HKSCS)",
    "shiftjis": "Japanese (Shift JIS)", "eucjp": "Japanese (EUC-JP)", "euckr": "Korean (EUC-KR)",
    "latin6": "Nordic (ISO 8859-10)",
  ]

  public var displayName: String {
    (Self.displayNames[name] ?? name) + (hasBOM ? " with BOM" : "")
  }

  public var isSupported: Bool { unicodeEncoding != nil || CodePage.exists(name) }

  private var unicodeEncoding: String.Encoding? {
    switch name {
    case "utf8": .utf8
    case "utf16be": .utf16BigEndian
    case "utf16le": .utf16LittleEndian
    case "utf32be": .utf32BigEndian
    case "utf32le": .utf32LittleEndian
    default: nil
    }
  }

  private var byteOrderMark: [UInt8] {
    switch name {
    case "utf8": [0xEF, 0xBB, 0xBF]
    case "utf16be": [0xFE, 0xFF]
    case "utf16le": [0xFF, 0xFE]
    case "utf32be": [0x00, 0x00, 0xFE, 0xFF]
    case "utf32le": [0xFF, 0xFE, 0x00, 0x00]
    default: []
    }
  }

  /// Decoded text without its byte order mark, or `nil` when some bytes have no meaning in
  /// this encoding.
  public func decode(_ data: Data) -> String? {
    guard let encoding = unicodeEncoding else { return CodePage.named(name)?.decode(data) }
    let mark = byteOrderMark
    let body = Data(data.starts(with: mark) ? data.dropFirst(mark.count) : data[...])
    if name == "utf8" { return String(validating: body, as: UTF8.self) }
    guard let text = String(data: body, encoding: encoding), text.data(using: encoding) == body else { return nil }
    return text
  }

  /// Encoded bytes, or `nil` when some characters can't be represented.
  public func encode(_ text: String) -> Data? {
    guard let encoding = unicodeEncoding else { return CodePage.named(name)?.encode(text) }
    guard let body = text.data(using: encoding) else { return nil }
    return hasBOM ? Data(byteOrderMark) + body : body
  }

  /// Up to eight distinct characters that this encoding can't represent.
  public func unrepresentableCharacters(in text: String) -> [String] {
    var seen = Set<Unicode.Scalar>()
    var sample: [String] = []
    for scalar in text.unicodeScalars where seen.insert(scalar).inserted {
      if TextEncoding(name).encode(String(scalar)) == nil {
        sample.append(String(scalar))
        if sample.count == 8 { break }
      }
    }
    return sample
  }

  public static func detect(in data: Data, guess: Bool = true) -> TextEncoding {
    for name in ["utf8", "utf16be", "utf16le"] where data.starts(with: TextEncoding(name).byteOrderMark) {
      return TextEncoding(name, hasBOM: true)
    }
    guard guess else { return .utf8 }
    // The detector sometimes mistakes valid UTF-8 for a Chinese encoding, so it is only
    // asked about files that can't be UTF-8. A NUL byte means binary or UTF-16.
    if !data.contains(0), String(validating: data, as: UTF8.self) != nil { return .utf8 }
    let detected = data.withUnsafeBytes { bytes in
      String(cString: ced_detect_encoding(bytes.bindMemory(to: CChar.self).baseAddress, bytes.count))
    }
    return TextEncoding(detectorNames[detected] ?? detected.lowercased().filter { $0 != "-" && $0 != "_" })
  }

  // ASCII answers map to Windows 1252, never UTF-8: these files already failed UTF-8
  // validation, so reading them as UTF-8 would lose bytes on the next save.
  private static let detectorNames = [
    "BIG5-CP950": "big5", "KSC": "euckr", "ISO-2022-KR": "euckr", "GB": "gb2312", "ISO_2022_CN": "gb2312",
    "Unicode": "utf8", "JIS": "utf8", "SJS": "shiftjis", "shiftjis": "shiftjis",
    "ASCII-7-bit": "cp1252", "ASCII": "cp1252", "MACINTOSH": "macintosh",
  ]
}
