import AppKit
import CryptoKit
import UniformTypeIdentifiers

enum ImageStore {
  static var folder: URL {
    URL.applicationSupportDirectory.appendingPathComponent("MarkText Native/images", isDirectory: true)
  }

  /// Returns what the document should refer to. A path is kept as it is; image data pasted from
  /// the clipboard is saved to a file named after its content.
  static func store(_ source: String) throws -> String {
    guard source.hasPrefix("data:") else { return source }
    guard let url = URL(string: source), let comma = source.firstIndex(of: ",") else { throw CocoaError(.fileReadCorruptFile) }
    let type = source[source.index(source.startIndex, offsetBy: 5)..<comma].prefix { $0 != ";" }
    guard let format = UTType(mimeType: String(type)), format.conforms(to: .image), let suffix = format.preferredFilenameExtension else {
      throw CocoaError(.fileReadUnsupportedScheme)
    }
    let data = try Data(contentsOf: url)
    let name = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent(name).appendingPathExtension(suffix)
    if !FileManager.default.fileExists(atPath: file.path) { try data.write(to: file, options: .atomic) }
    return file.path
  }

  /// An empty string means that the user cancelled.
  static func choose(in window: NSWindow?) async -> String {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    let response = if let window { await panel.beginSheetModal(for: window) } else { await panel.begin() }
    return response == .OK ? panel.url?.path ?? "" : ""
  }

  static func completions(for path: String, relativeTo base: URL?) -> [(name: String, isDirectory: Bool)] {
    guard path.hasPrefix("/") || base != nil else { return [] }
    let typed = URL(fileURLWithPath: path, relativeTo: base)
    let folder = path.hasSuffix("/") ? typed : typed.deletingLastPathComponent()
    let prefix = path.hasSuffix("/") ? "" : typed.lastPathComponent.lowercased()
    let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
    return (entries ?? []).compactMap { entry in
      guard prefix.isEmpty || entry.lastPathComponent.lowercased().hasPrefix(prefix) else { return nil }
      let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
      return isDirectory || LocalImageScheme.imageType(of: entry) != nil ? (entry.lastPathComponent, isDirectory) : nil
    }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}

enum LinkFetcher {
  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 3
    return URLSession(configuration: configuration)
  }()

  /// The start of a web page, used to read its title. Empty when it can't be read.
  static func html(at address: String) async -> String {
    guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased()),
      let (bytes, response) = try? await session.bytes(from: url), response.mimeType == "text/html"
    else { return "" }
    var data = Data()
    do { for try await byte in bytes.prefix(512 * 1024) { data.append(byte) } } catch { return "" }
    return String(decoding: data, as: UTF8.self)
  }
}
