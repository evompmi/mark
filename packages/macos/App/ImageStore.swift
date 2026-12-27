import AppKit
import CryptoKit
import MarkTextCore
import UniformTypeIdentifiers

/// Decides what a document refers to when a picture is inserted (MarkText's `imageAction`).
enum ImageStore {
  /// The document that gets the picture.
  struct Place {
    /// `nil` until the document is saved.
    var document: URL?
    /// The folders in the sidebar.
    var roots: [URL] = []
  }

  private enum Picture {
    case file(URL)
    case data(Data, fileExtension: String)
  }

  static var defaultFolder: URL {
    URL.applicationSupportDirectory.appendingPathComponent("MarkText Native/images", isDirectory: true)
  }

  /// - Parameters:
  ///   - source: A path, or a `data:` address with a picture from the clipboard.
  ///   - uploadDidFail: Called with the reason before the picture is copied instead.
  static func store(_ source: String, in place: Place, uploadDidFail: (String) -> Void) async throws -> String {
    guard let picture = try picture(source, in: place) else { return source }
    let preferences = Preferences.shared
    switch preferences.string("imageInsertAction") {
    case "upload":
      do { return try await upload(picture) } catch {
        uploadDidFail(error.localizedDescription)
        return try await copy(picture, into: sharedFolder(for: place)).path
      }
    case "folder": break
    default: if case .file = picture { return source }
    }
    guard preferences.bool("imagePreferRelativeDirectory"), let document = place.document else {
      return try await copy(picture, into: sharedFolder(for: place)).path
    }
    let start = document.deletingLastPathComponent()
    var base = start
    if preferences.string("imageRelativeDirectoryBase") != "file" {
      let containing = place.roots.filter { document.path(below: $0) != nil }
      base = containing.max { $0.path.count < $1.path.count } ?? start
    }
    let folder = base.appending(path: resolved(preferences.string("imageRelativeDirectoryName"), for: place)).standardizedFileURL
    return relativePath(of: try await copy(picture, into: folder), from: start)
  }

  /// `nil` if the source isn't a picture on this Mac.
  private static func picture(_ source: String, in place: Place) throws -> Picture? {
    guard source.hasPrefix("data:") else {
      let path = source.replacing(/^file:\/\//, with: "")
      let files = [path, path.removingPercentEncoding ?? path].map {
        URL(fileURLWithPath: $0, relativeTo: place.document?.deletingLastPathComponent()).standardizedFileURL
      }
      return files.first { LocalImageScheme.imageType(of: $0) != nil && FileManager.default.fileExists(atPath: $0.path) }.map { .file($0) }
    }
    guard let url = URL(string: source), let comma = source.firstIndex(of: ",") else { throw CocoaError(.fileReadCorruptFile) }
    let type = source[source.index(source.startIndex, offsetBy: 5)..<comma].prefix { $0 != ";" }
    guard let format = UTType(mimeType: String(type)), format.conforms(to: .image), let fileExtension = format.preferredFilenameExtension else {
      throw CocoaError(.fileReadUnsupportedScheme)
    }
    return .data(try Data(contentsOf: url), fileExtension: fileExtension)
  }

  private static func sharedFolder(for place: Place) -> URL {
    let path = (resolved(Preferences.shared.string("imageFolderPath"), for: place) as NSString).expandingTildeInPath
    return path.hasPrefix("/") ? URL(filePath: path) : defaultFolder
  }

  private static func resolved(_ path: String, for place: Place) -> String {
    path.replacing("${filename}", with: place.document?.deletingPathExtension().lastPathComponent ?? "")
  }

  static func relativePath(of file: URL, from folder: URL) -> String {
    let file = file.standardizedFileURL.pathComponents, folder = folder.standardizedFileURL.pathComponents
    let shared = zip(file, folder).prefix { $0 == $1 }.count
    return (Array(repeating: "..", count: folder.count - shared) + file[shared...]).joined(separator: "/")
  }

  /// Names the copy after its content, so the same picture is only kept once.
  @concurrent private static func copy(_ picture: Picture, into folder: URL) async throws -> URL {
    let data: Data
    let fileExtension: String
    switch picture {
    case .file(let file):
      if file.deletingLastPathComponent().canonicalPath == folder.canonicalPath { return file }
      data = try Data(contentsOf: file)
      fileExtension = file.pathExtension
    case .data(let content, let type): (data, fileExtension) = (content, type)
    }
    let name = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let copy = folder.appendingPathComponent(name).appendingPathExtension(fileExtension)
    if !FileManager.default.fileExists(atPath: copy.path) { try data.write(to: copy, options: .atomic) }
    return copy
  }

  private static func upload(_ picture: Picture) async throws -> String {
    let temporary = FileManager.default.temporaryDirectory.appending(path: "marktext-upload-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: temporary) }
    let file = if case .file(let file) = picture { file } else { try await copy(picture, into: temporary) }
    let preferences = Preferences.shared
    guard preferences.string("currentUploader") == "cliScript" else { return try await ImageUploader.uploadWithPicGo(file) }
    let script = (preferences.string("cliScript") as NSString).expandingTildeInPath
    return try await ImageUploader.upload(file, script: URL(filePath: script))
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
