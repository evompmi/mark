import MarkTextCore
import UniformTypeIdentifiers

enum DocumentType {
  static let openable: [UTType] = MarkdownFile.extensions.compactMap { UTType(filenameExtension: $0) }
}
