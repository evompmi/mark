import Foundation

/// Converts documents with the user's own Pandoc, using MarkText's arguments (`utils/pandoc.ts`).
public struct Pandoc: Sendable {
  public struct Format: Sendable, Identifiable {
    public let id: String
    public let name: String
    let writer: String
    public let fileExtension: String
    /// These formats can't contain pictures, only links to them.
    public var linksPictures: Bool { ["latex", "rst", "org", "mediawiki", "textile"].contains(writer) }
  }

  public static let formats = [
    Format(id: "docx", name: "Word", writer: "docx", fileExtension: "docx"),
    Format(id: "odt", name: "OpenDocument", writer: "odt", fileExtension: "odt"),
    Format(id: "rtf", name: "RTF", writer: "rtf", fileExtension: "rtf"),
    Format(id: "epub", name: "EPUB", writer: "epub3", fileExtension: "epub"),
    Format(id: "latex", name: "LaTeX", writer: "latex", fileExtension: "tex"),
    Format(id: "rst", name: "reStructuredText", writer: "rst", fileExtension: "rst"),
    Format(id: "org", name: "Org Mode", writer: "org", fileExtension: "org"),
    Format(id: "mediawiki", name: "MediaWiki", writer: "mediawiki", fileExtension: "wiki"),
    Format(id: "textile", name: "Textile", writer: "textile", fileExtension: "textile"),
  ]

  public static let importedExtensions = [
    "html", "docx", "odt", "latex", "tex", "ltx", "rst", "rest", "org", "wiki", "dokuwiki", "textile", "opml", "epub",
  ]

  /// The settings that decide how Markdown is read.
  public struct Syntax: Sendable {
    public var alerts = false
    public var superSubScript = false
    public var footnotes = true
    public var mathDollars = true
    public var mathGfm = false
    public var mathSingleBackslash = false
    public var mathDoubleBackslash = false
    public var fancyLists = false

    public init() {}
  }

  /// Every extension a reader knows, and whether it is on by default.
  typealias Extensions = [String: Bool]

  let program: URL

  public init(program: URL) { self.program = program }

  public static func find() async -> Pandoc? {
    if let path = ProcessInfo.processInfo.environment["MARKTEXT_PANDOC"], CommandLineTool.isExecutable(URL(filePath: path)) {
      return Pandoc(program: URL(filePath: path))
    }
    return await CommandLineTool.find("pandoc").map(Pandoc.init)
  }

  public static func canImport(_ file: URL) -> Bool { importedExtensions.contains(file.pathExtension.lowercased()) }

  // MARK: Importing

  public func markdown(from file: URL) async throws -> String {
    let result = try await CommandLineTool.run(program, ["-s", file.path, "-t", "markdown"], in: file.deletingLastPathComponent())
    guard result.status == 0 else { throw failure(result) }
    return result.output
  }

  // MARK: Exporting

  /// - Returns: Pandoc's warnings, such as pictures it couldn't find.
  public func convert(
    _ markdown: String, to format: Format, at file: URL, title: String, language: String, from folder: URL?, syntax: Syntax
  ) async throws -> [String] {
    let reader = Self.reader(syntax, gfm: await extensions(of: "gfm"), markdown: await extensions(of: "markdown"))
    var arguments = ["-f", reader, "-t", format.writer, "-s"]
    if format.writer == "epub3" { arguments.append("--metadata=title:\(title)") }
    arguments.append("--metadata=lang:\(language)")
    let target = file.deletingLastPathComponent()
    var workingFolder = folder
    if format.linksPictures, Self.shouldCopyPictures(await pictures(in: markdown, reader: reader), from: folder, to: target) {
      // The links that Pandoc writes start from the folder where it runs.
      arguments.append("--extract-media=.")
      if let folder { arguments.append("--resource-path=\(folder.path)") }
      workingFolder = target
    }
    arguments += ["-o", file.path]
    let result = try await CommandLineTool.run(program, arguments, input: markdown, in: workingFolder)
    guard result.status == 0 else { throw failure(result) }
    return result.errors.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }

  /// Pandoc replaces pictures it can't read with their description, so they are only copied if all
  /// of them can be found.
  static func shouldCopyPictures(_ links: [String], from folder: URL?, to target: URL) -> Bool {
    if links.contains(where: { $0.range(of: "^(https?:)?//", options: [.regularExpression, .caseInsensitive]) != nil }) { return false }
    guard let folder else { return links.allSatisfy { $0.hasPrefix("/") } }
    return folder.standardizedFileURL.path != target.standardizedFileURL.path
  }

  private func pictures(in markdown: String, reader: String) async -> [String] {
    guard let result = try? await CommandLineTool.run(program, ["-f", reader, "-t", "json"], input: markdown),
      let tree = try? JSONSerialization.jsonObject(with: Data(result.output.utf8))
    else { return [] }
    var found: [String] = []
    func visit(_ node: Any) {
      if let list = node as? [Any] { return list.forEach(visit) }
      guard let object = node as? [String: Any] else { return }
      if object["t"] as? String == "Image", let content = object["c"] as? [Any], content.count > 2, let link = (content[2] as? [Any])?.first as? String {
        found.append(link)
      }
      object.values.forEach(visit)
    }
    visit(tree)
    return found
  }

  private func extensions(of reader: String) async -> Extensions? {
    guard let result = try? await CommandLineTool.run(program, ["--list-extensions=\(reader)"]), result.status == 0 else { return nil }
    var found: Extensions = [:]
    for line in result.output.split(separator: "\n") {
      let line = line.trimmingCharacters(in: .whitespaces)
      if line.hasPrefix("+") || line.hasPrefix("-") { found[String(line.dropFirst())] = line.hasPrefix("+") }
    }
    return found.isEmpty ? nil : found
  }

  private func failure(_ result: CommandLineTool.Output) -> ToolError {
    let message = result.errors.trimmingCharacters(in: .whitespacesAndNewlines)
    return ToolError(message: message.isEmpty ? String(localized: "Pandoc stopped with error \(result.status).") : message)
  }

  /// What `gfm` always reads and therefore doesn't list, but `markdown` does.
  private static let commonSyntax: Set = [
    "all_symbols_escapable", "backtick_code_blocks", "escaped_line_breaks", "fenced_code_blocks", "intraword_underscores",
    "lists_without_preceding_blankline", "shortcut_reference_links", "space_in_atx_header", "startnum",
  ]

  /// `gfm` reads Markdown as the editor does, but has no math with backslashes and no fancy lists.
  /// For those, `markdown` is used with everything else set as in `gfm`. Pandoc refuses names it
  /// doesn't know, so without its lists only the safe ones are used.
  static func reader(_ syntax: Syntax, gfm: Extensions?, markdown: Extensions?) -> String {
    let isListed = gfm != nil && markdown != nil
    if syntax.mathSingleBackslash || syntax.mathDoubleBackslash || syntax.fancyLists {
      let chosen: Extensions = [
        "superscript": syntax.superSubScript, "subscript": syntax.superSubScript, "alerts": syntax.alerts, "footnotes": syntax.footnotes,
        "tex_math_dollars": syntax.mathDollars, "tex_math_single_backslash": syntax.mathSingleBackslash,
        "tex_math_double_backslash": syntax.mathDoubleBackslash, "fancy_lists": syntax.fancyLists,
      ]
      guard isListed, let gfm, let markdown else {
        return "markdown" + (syntax.mathDollars ? "" : "-tex_math_dollars") + (syntax.mathSingleBackslash ? "+tex_math_single_backslash" : "")
          + (syntax.mathDoubleBackslash ? "+tex_math_double_backslash" : "")
      }
      return "markdown"
        + markdown.sorted { $0.key < $1.key }.map { name, isDefault in
          let isWanted = chosen[name] ?? (commonSyntax.contains(name) || gfm[name] ?? false)
          return isWanted == isDefault ? "" : (isWanted ? "+" : "-") + name
        }.joined()
    }
    var reader = "gfm"
    if isListed, gfm?["alerts"] != nil { reader += syntax.alerts ? "+alerts" : "-alerts" }
    if syntax.superSubScript { reader += "+superscript+subscript" }
    if !syntax.footnotes { reader += "-footnotes" }
    if !syntax.mathDollars { reader += "-tex_math_dollars" }
    if isListed, gfm?["tex_math_gfm"] != nil { reader += syntax.mathGfm ? "+tex_math_gfm" : "-tex_math_gfm" }
    return reader
  }
}
