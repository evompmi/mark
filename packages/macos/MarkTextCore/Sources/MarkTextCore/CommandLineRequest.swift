import Foundation

/// What the `marktext` command was asked to do.
public enum CommandLineRequest: Equatable {
  case help
  case version
  case open([URL], newWindow: Bool, readOnly: Bool)

  public static let usage = """
    Usage: marktext [options] [path ...]

    Opens Markdown files, and folders in the sidebar.

      -n, --new-window   Open in a new window
          --read-only    Open files in Reading Mode
          --version      Print the version
      -h, --help         Print this text

    """

  /// - Parameter folder: Where relative paths start.
  public static func parse(_ arguments: [String], in folder: URL) throws -> CommandLineRequest {
    var paths: [String] = []
    var newWindow = false
    var readOnly = false
    var areOptionsOver = false
    for argument in arguments {
      switch argument {
      case _ where areOptionsOver: paths.append(argument)
      case "--": areOptionsOver = true
      case "-h", "--help": return .help
      case "--version": return .version
      case "-n", "--new-window": newWindow = true
      case "--read-only": readOnly = true
      case _ where argument.hasPrefix("-"): throw ToolError(message: "Unknown option “\(argument)”. Try “marktext --help”.")
      default: paths.append(argument)
      }
    }
    let files = try paths.map { path in
      let url = path.hasPrefix("file://") ? URL(string: path) : URL(filePath: path, relativeTo: folder)
      guard let file = url?.standardizedFileURL, FileManager.default.fileExists(atPath: file.path) else {
        throw ToolError(message: "“\(path)” doesn’t exist.")
      }
      return file
    }
    return .open(files, newWindow: newWindow, readOnly: readOnly)
  }
}
