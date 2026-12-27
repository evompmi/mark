import Foundation
import UniformTypeIdentifiers

enum DocumentType {
  /// MarkText's list of Markdown extensions; the first is the default.
  static let extensions = ["md", "markdown", "mdown", "mkdn", "mkd", "mdwn", "mdtxt", "mdtext", "mdx", "text", "txt"]

  static func isMarkdown(_ url: URL) -> Bool { extensions.contains(url.pathExtension.lowercased()) }

  static let openable: [UTType] = extensions.compactMap { UTType(filenameExtension: $0) }
}
