import AppKit
import MarkTextCore
import UniformTypeIdentifiers

/// Copies and saves what the page's image and diagram viewer shows (`viewer.ts`).
enum ViewerImages {
  private static let sizeLimit = 40 * 1024 * 1024
  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 15
    return URLSession(configuration: configuration)
  }()

  static func copy(_ data: Data) throws {
    guard let image = NSImage(data: data), image.isValid else { throw CocoaError(.fileReadCorruptFile) }
    NSPasteboard.general.clearContents()
    guard NSPasteboard.general.writeObjects([image]) else { throw CocoaError(.fileWriteUnknown) }
  }

  /// - Parameter address: As in the page: a web address, or a local picture under `LocalImageScheme`.
  static func data(at address: String) async throws -> Data {
    guard let url = URL(string: address) else { throw URLError(.badURL) }
    switch url.scheme?.lowercased() {
    case LocalImageScheme.name:
      let file = URL(fileURLWithPath: url.path(percentEncoded: false))
      guard LocalImageScheme.imageType(of: file) != nil else { throw URLError(.unsupportedURL) }
      return try Data(contentsOf: file)
    case "data": return try Data(contentsOf: url)
    case "http", "https":
      let (data, response) = try await session.data(from: url)
      guard (response as? HTTPURLResponse)?.statusCode == 200, response.mimeType?.hasPrefix("image/") == true, data.count <= sizeLimit else {
        throw URLError(.badServerResponse)
      }
      return data
    default: throw URLError(.unsupportedURL)
    }
  }

  /// Returns `nil` if the user cancelled.
  static func save(_ data: Data, named name: String, over window: NSWindow?) async throws -> URL? {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [UTType(filenameExtension: (name as NSString).pathExtension) ?? .image]
    panel.nameFieldStringValue = name
    let response = if let window { await panel.beginSheetModal(for: window) } else { await panel.begin() }
    guard response == .OK, let file = panel.url else { return nil }
    try data.write(to: file, options: .atomic)
    return file
  }
}
