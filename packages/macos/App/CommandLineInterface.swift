import AppKit
import MarkTextCore

/// The `marktext` command: a second, short-lived copy of the app's program that passes a request on
/// to the app itself. The request is a file that the app opens like a document, because macOS
/// attaches other events only when it starts an app, and asks for permission to send them later.
enum CommandLineInterface {
  struct Request: Codable, Equatable {
    var files: [URL]
    var newWindow = false
    var readOnly = false
  }

  private static let requestExtension = "marktext-request"

  // MARK: In the terminal

  static var isRequested: Bool { CommandLine.arguments.dropFirst().first == "--cli" }

  static func run() -> Never {
    do {
      let folder = URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
      switch try CommandLineRequest.parse(Array(CommandLine.arguments.dropFirst(2)), in: folder) {
      case .help: print(CommandLineRequest.usage, terminator: "")
      case .version: print("MarkText Native \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
      case .open(let files, let newWindow, let readOnly):
        let request = try write(Request(files: files, newWindow: newWindow, readOnly: readOnly))
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        NSWorkspace.shared.open([request], withApplicationAt: Bundle.main.bundleURL, configuration: configuration) { _, error in
          if let error { fail(error) }
          exit(0)
        }
        RunLoop.main.run()
      }
    } catch { fail(error) }
    exit(0)
  }

  private nonisolated static func fail(_ error: any Error) -> Never {
    FileHandle.standardError.write(Data("marktext: \(error.localizedDescription)\n".utf8))
    exit(1)
  }

  static func write(_ request: Request) throws -> URL {
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(requestExtension)")
    try JSONEncoder().encode(request).write(to: file)
    return file
  }

  // MARK: In the app

  static func isRequest(_ url: URL) -> Bool { url.pathExtension == requestExtension }

  /// Reads a request and removes its file.
  static func take(_ url: URL) -> Request? {
    // Such a file from anywhere else, like a download, isn't from the command.
    guard url.deletingLastPathComponent().canonicalPath == FileManager.default.temporaryDirectory.canonicalPath,
      let data = try? Data(contentsOf: url)
    else { return nil }
    try? FileManager.default.removeItem(at: url)
    return try? JSONDecoder().decode(Request.self, from: data)
  }

  // MARK: Installing

  private static var program: URL { Bundle.main.resourceURL!.appending(path: "marktext") }

  /// Where a command is found without administrator rights, best first.
  static var folders: [URL] {
    ["/opt/homebrew/bin", "/usr/local/bin"].map { URL(filePath: $0) } + [URL.homeDirectory.appending(path: ".local/bin")]
  }

  /// Puts a link to the command into the first folder that allows it, and returns the link.
  static func install(in folders: [URL] = folders) throws -> URL {
    let manager = FileManager.default
    guard let folder = folders.first(where: { manager.isWritableFile(atPath: $0.path) }) ?? folders.last else { throw CocoaError(.fileNoSuchFile) }
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    let link = folder.appending(path: "marktext")
    if let target = try? manager.destinationOfSymbolicLink(atPath: link.path) {
      // A link to another copy of this app, perhaps one that has moved, may be replaced.
      guard target.hasSuffix("MarkText Native.app/Contents/Resources/marktext") else { throw exists(link) }
      try manager.removeItem(at: link)
    } else if manager.fileExists(atPath: link.path) {
      throw exists(link)
    }
    try manager.createSymbolicLink(at: link, withDestinationURL: program)
    return link
  }

  private static func exists(_ link: URL) -> ToolError {
    ToolError(message: String(localized: "“\(link.path)” already exists and belongs to another program."))
  }
}
