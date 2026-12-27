import CryptoKit
import Foundation

/// How a document is stored, kept while it is open so that saving reproduces it.
public struct DocumentFormat: Equatable, Codable, Sendable {
  public var encoding: TextEncoding
  public var lineEnding: LineEnding
  public var trailingNewline: TrailingNewline

  public init(encoding: TextEncoding = .utf8, lineEnding: LineEnding = .lf, trailingNewline: TrailingNewline = .ensureSingle) {
    self.encoding = encoding
    self.lineEnding = lineEnding
    self.trailingNewline = trailingNewline
  }
}

/// Identifies the exact bytes last read from or written to disk.
public struct DiskFingerprint: Equatable, Codable, Sendable {
  let digest: Data

  init(_ data: Data) { digest = Data(SHA256.hash(data: data)) }
}

public struct LoadedDocument: Sendable {
  /// Always uses LF line endings and has no byte order mark.
  public var text: String
  public var format: DocumentFormat
  public var fingerprint: DiskFingerprint
  public var hadMixedLineEndings: Bool
  /// The guessed encoding couldn't read the file, so it is shown byte for byte as Windows 1252.
  public var usedFallbackEncoding: Bool
}

public struct LoadOptions: Sendable {
  public var preferredLineEnding = LineEnding.lf
  public var guessEncoding = true
  public var trailingNewline = TrailingNewline.preserve
  public var normalizeLineEndings = false

  public init() {}
}

public enum DocumentFileError: LocalizedError, Equatable {
  case encodingLoss(encoding: String, characters: [String])
  case changedOnDisk
  case notARegularFile

  public var errorDescription: String? {
    switch self {
    case .encodingLoss(let encoding, let characters):
      String(localized: "Some characters (\(characters.joined(separator: " "))) can’t be saved as \(encoding). Save as UTF-8 to keep them.")
    case .changedOnDisk: String(localized: "The file was changed by another app since you opened it.")
    case .notARegularFile: String(localized: "This isn’t a file that can be edited.")
    }
  }
}

/// Reads and writes documents. As an actor it runs one operation at a time, so two saves of the
/// same document can't overtake each other.
public actor DocumentFileStore {
  public init() {}

  public func load(_ url: URL, options: LoadOptions = LoadOptions()) throws -> LoadedDocument {
    let data = try Data(contentsOf: url)
    var encoding = TextEncoding.detect(in: data, guess: options.guessEncoding)
    var usedFallback = false
    var text: String
    if let decoded = encoding.decode(data) {
      text = decoded
    } else {
      // Windows 1252 gives every byte a character, so nothing is lost on the next save.
      encoding = TextEncoding("cp1252")
      usedFallback = true
      text = encoding.decode(data) ?? ""
    }

    let found = LineEndings.scan(text)
    let lineEnding: LineEnding = found.lf == found.crlf ? options.preferredLineEnding : (found.crlf ? .crlf : .lf)
    if found.crlf { text = LineEndings.convert(text, to: .lf) }

    return LoadedDocument(
      text: text,
      format: DocumentFormat(
        encoding: encoding,
        lineEnding: options.normalizeLineEndings ? .lf : lineEnding,
        trailingNewline: options.trailingNewline == .preserve ? .detect(in: text) : options.trailingNewline
      ),
      fingerprint: DiskFingerprint(data),
      hadMixedLineEndings: found.lf && found.crlf,
      usedFallbackEncoding: usedFallback
    )
  }

  /// Replaces the file in one step: a crash or power cut leaves either the old or the new version.
  ///
  /// - Parameter expected: The version this save is based on. If the file on disk differs, nothing
  ///   is written and `changedOnDisk` is thrown. Pass `nil` to overwrite whatever is there.
  @discardableResult
  public func save(_ text: String, to url: URL, format: DocumentFormat, replacing expected: DiskFingerprint? = nil) throws -> DiskFingerprint {
    // MarkText only touches line endings when it has to write CRLF.
    let content = format.lineEnding == .crlf ? LineEndings.convert(text, to: .crlf) : text
    guard let data = format.encoding.encode(content) else {
      throw DocumentFileError.encodingLoss(
        encoding: format.encoding.displayName, characters: format.encoding.unrepresentableCharacters(in: content))
    }
    let target = url.resolvingSymlinksInPath()
    if let expected, let current = try? Data(contentsOf: target), DiskFingerprint(current) != expected {
      throw DocumentFileError.changedOnDisk
    }
    try AtomicFile.write(data, to: target)
    return DiskFingerprint(data)
  }

  public func fingerprint(of url: URL) throws -> DiskFingerprint { DiskFingerprint(try Data(contentsOf: url)) }
}
