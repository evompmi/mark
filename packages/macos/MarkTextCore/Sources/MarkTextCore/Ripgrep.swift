import Foundation

/// A position in a document: zero-based line, and offset in UTF-16 units as JavaScript counts.
public struct TextPosition: Equatable, Hashable, Sendable {
  public var line: Int
  public var column: Int

  public init(line: Int, column: Int) {
    self.line = line
    self.column = column
  }
}

public struct TextMatch: Hashable, Sendable {
  public var start: TextPosition
  public var end: TextPosition
  /// The lines that contain the match, without the final line break.
  public var lineText: String
  /// Where the match is inside `lineText`, in UTF-16 units.
  public var range: Range<Int>

  public var matchedText: String {
    let units = lineText.utf16
    return String(units[units.index(units.startIndex, offsetBy: range.lowerBound)..<units.index(units.startIndex, offsetBy: range.upperBound)])
      ?? ""
  }
}

public struct FileMatches: Hashable, Sendable {
  public var url: URL
  public var matches: [TextMatch]
}

public struct SearchQuery: Equatable, Sendable {
  public var text: String
  public var isCaseSensitive = false
  public var isWholeWord = false
  public var isRegularExpression = false

  public init(_ text: String) { self.text = text }
}

/// The parts of MarkText's preferences that decide which files are searched.
public struct SearchScope: Equatable, Sendable {
  public var exclusions: [String] = []
  public var maxFileSize = ""
  public var includeHidden = false
  public var ignoreGitignore = false
  public var followLinks = true

  public init() {}
}

public struct SearchError: LocalizedError, Equatable {
  public var message: String
  public var errorDescription: String? { message }
}

/// Runs the bundled `rg` with the arguments MarkText uses.
public struct Ripgrep: Sendable {
  let executable: URL

  public init(executable: URL) { self.executable = executable }

  /// Yields one element per file. Ends with `SearchError` if part of the folder couldn't be
  /// searched, after yielding what was found. Stopping the iteration stops the search.
  public func search(_ query: SearchQuery, in folder: URL, scope: SearchScope = SearchScope()) -> AsyncThrowingStream<FileMatches, any Error> {
    var arguments = ["--json"]
    if query.isRegularExpression {
      // JavaScript patterns may escape slashes, which ripgrep rejects.
      arguments += ["--regexp", query.text.replacingOccurrences(of: "\\/", with: "/")]
      if query.text.contains("\\n") { arguments.append("--multiline") }
    } else {
      arguments.append("--fixed-strings")
    }
    arguments.append(query.isCaseSensitive ? "--case-sensitive" : "--ignore-case")
    if query.isWholeWord { arguments.append("--word-regexp") }
    arguments += scopeArguments(scope, folder)
    if !scope.maxFileSize.isEmpty { arguments += ["--max-filesize", scope.maxFileSize] }
    arguments.append("--")
    if !query.isRegularExpression { arguments.append(query.text) }
    arguments.append(folder.path)

    var current: FileMatches?
    return run(arguments, in: folder) { line in
      guard let event = try? JSONDecoder().decode(Event.self, from: line) else { return nil }
      switch event.type {
      case "begin": current = (event.data.path?.string).map { FileMatches(url: URL(fileURLWithPath: $0), matches: []) }
      case "match": current?.matches += event.data.matches
      case "end":
        defer { current = nil }
        return current?.matches.isEmpty == false ? current : nil
      default: break
      }
      return nil
    }
  }

  /// Every Markdown file below `folder`.
  public func files(in folder: URL, scope: SearchScope = SearchScope()) -> AsyncThrowingStream<URL, any Error> {
    run(["--files"] + scopeArguments(scope, folder) + ["--", folder.path], in: folder) { line in
      URL(fileURLWithPath: String(decoding: line, as: UTF8.self))
    }
  }

  private func scopeArguments(_ scope: SearchScope, _ folder: URL) -> [String] {
    var arguments: [String] = []
    if scope.followLinks { arguments.append("--follow") }
    if scope.includeHidden { arguments.append("--hidden") }
    if scope.ignoreGitignore { arguments.append("--no-ignore") }
    for name in MarkdownFile.extensions { arguments += ["--iglob", "**/*.\(name)"] }
    for glob in Self.globs(scope.exclusions, in: folder) { arguments += ["--iglob", "!" + glob] }
    return arguments
  }

  /// A pattern can name a file or folder at any depth, and may start with the root folder's name.
  static func globs(_ patterns: [String], in folder: URL) -> [String] {
    patterns.flatMap { pattern -> [String] in
      let root = folder.lastPathComponent
      if pattern.isEmpty { return [] }
      if pattern == root { return ["**/*"] }
      var glob = pattern.hasPrefix(root + "/") ? String(pattern.dropFirst(root.count + 1)) : pattern
      if glob.hasSuffix("/") { glob.removeLast() }
      if !glob.hasPrefix("**/") { glob = "**/" + glob }
      return glob.hasSuffix("/**") ? [glob] : [glob, glob + "/**"]
    }
  }

  private func run<Element: Sendable>(
    _ arguments: [String], in folder: URL, parse: @escaping (Data) -> Element?
  ) -> AsyncThrowingStream<Element, any Error> {
    // Only the reading queue below ever calls it.
    nonisolated(unsafe) let parse = parse
    return AsyncThrowingStream { continuation in
      let process = Process()
      let output = Pipe()
      let errors = Pipe()
      process.executableURL = executable
      process.arguments = arguments
      process.currentDirectoryURL = folder
      process.standardInput = FileHandle.nullDevice
      process.standardOutput = output
      process.standardError = errors
      // `waitUntilExit` can miss the exit and hang when it runs on a background queue.
      let exited = DispatchGroup()
      exited.enter()
      process.terminationHandler = { _ in exited.leave() }
      do { try process.run() } catch {
        exited.leave()
        continuation.finish(throwing: error)
        return
      }
      continuation.onTermination = { if case .cancelled = $0 { process.terminate() } }

      let queue = DispatchQueue(label: "ripgrep", attributes: .concurrent)
      let messages = Messages()
      let drained = DispatchGroup()
      // Both pipes have to be emptied at once, or a full one would stop ripgrep.
      queue.async(group: drained) { messages.data = errors.fileHandleForReading.readDataToEndOfFile() }
      queue.async {
        var buffer = Data()
        while case let chunk = output.fileHandleForReading.availableData, !chunk.isEmpty {
          buffer.append(chunk)
          while let end = buffer.firstIndex(of: 0x0A) {
            if let element = parse(Data(buffer[buffer.startIndex..<end])) { continuation.yield(element) }
            buffer.removeSubrange(buffer.startIndex...end)
          }
        }
        drained.wait()
        exited.wait()
        // 1 means that nothing was found.
        if process.terminationReason == .exit, process.terminationStatus > 1 {
          let message = String(decoding: messages.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
          continuation.finish(throwing: SearchError(message: message.isEmpty ? String(localized: "The search failed.") : message))
        } else {
          continuation.finish()
        }
      }
    }
  }

  private final class Messages: @unchecked Sendable { var data = Data() }
}

// MARK: - ripgrep's JSON

private struct Event: Decodable {
  struct Text: Decodable {
    var text: String?
    /// Used instead of `text` when the file isn't valid UTF-8.
    var bytes: Data?

    var data: Data { text.map { Data($0.utf8) } ?? bytes ?? Data() }
    var string: String { String(decoding: data, as: UTF8.self) }
  }

  struct Submatch: Decodable { var start: Int, end: Int }

  struct Payload: Decodable {
    var path: Text?
    var lines: Text?
    var line_number: Int?
    var submatches: [Submatch]?

    var matches: [TextMatch] {
      guard let bytes = lines?.data, let firstLine = line_number else { return [] }
      return (submatches ?? []).compactMap { submatch in
        guard submatch.start <= submatch.end, submatch.end <= bytes.count else { return nil }
        func offset(_ byte: Int) -> Int { String(decoding: bytes.prefix(byte), as: UTF8.self).utf16.count }
        let text = String(decoding: bytes, as: UTF8.self)
        let units = Array(text.utf16)
        let start = offset(submatch.start)
        let end = max(start, min(offset(submatch.end), units.count))
        func position(_ offset: Int) -> TextPosition {
          let before = units.prefix(offset)
          let column = before.lastIndex(of: 0x0A).map { offset - $0 - 1 } ?? offset
          return TextPosition(line: firstLine - 1 + before.count { $0 == 0x0A }, column: column)
        }
        // A multiline result repeats all its lines for every match, so keep only the ones needed.
        let from = units.prefix(start).lastIndex(of: 0x0A).map { $0 + 1 } ?? 0
        // A match can include the line break that ends its last line.
        var to = units[max(start, end - 1)...].firstIndex(of: 0x0A) ?? units.count
        if to > end, units[to - 1] == 0x0D { to -= 1 }
        return TextMatch(
          start: position(start), end: position(end), lineText: String(decoding: units[from..<to], as: UTF16.self),
          range: (start - from)..<(min(end, to) - from))
      }
    }
  }

  var type: String
  var data: Payload

  private enum Keys: String, CodingKey { case type, data }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: Keys.self)
    type = try container.decode(String.self, forKey: .type)
    data = try container.decode(Payload.self, forKey: .data)
  }
}

extension TextMatch {
  /// Finds the match in another version of the document. The editor rewrites some Markdown, which
  /// moves lines, so this looks for the same occurrence of the matched text.
  public func position(from original: String, in current: String) -> (start: TextPosition, end: TextPosition) {
    let needle = matchedText
    if needle.isEmpty || original.utf8.elementsEqual(current.utf8) { return (start, end) }
    let source = original as NSString
    let target = current as NSString
    let offset = Self.offset(of: start, in: source)

    func occurrences(in text: NSString, before limit: Int) -> [Int] {
      var found: [Int] = []
      var from = 0
      while from < limit {
        let range = text.range(of: needle, options: .literal, range: NSRange(location: from, length: text.length - from))
        guard range.location != NSNotFound, range.location < limit else { break }
        found.append(range.location)
        from = range.location + max(range.length, 1)
      }
      return found
    }
    let index = occurrences(in: source, before: offset).count
    let candidates = occurrences(in: target, before: target.length)
    guard index < candidates.count else { return (start, end) }
    let location = candidates[index]
    return (Self.position(of: location, in: target), Self.position(of: location + (needle as NSString).length, in: target))
  }

  private static func offset(of position: TextPosition, in text: NSString) -> Int {
    var line = 0
    var start = 0
    while line < position.line {
      let next = text.range(of: "\n", options: .literal, range: NSRange(location: start, length: text.length - start))
      guard next.location != NSNotFound else { break }
      start = next.location + 1
      line += 1
    }
    return min(start + position.column, text.length)
  }

  private static func position(of offset: Int, in text: NSString) -> TextPosition {
    let before = text.substring(to: offset) as NSString
    let lineStart = before.range(of: "\n", options: [.literal, .backwards]).location
    let line = (before as String).utf16.count { $0 == 0x0A }
    return TextPosition(line: line, column: lineStart == NSNotFound ? offset : offset - lineStart - 1)
  }
}
