import Foundation

public enum FileOperationError: LocalizedError, Equatable {
  case invalidName
  case alreadyExists(String)
  case intoItself

  public var errorDescription: String? {
    switch self {
    case .invalidName: String(localized: "A name can’t be empty, start with a dot, or contain “/”.")
    case .alreadyExists(let name): String(localized: "“\(name)” already exists in this folder.")
    case .intoItself: String(localized: "A folder can’t be moved into itself.")
    }
  }
}

/// Changes to files from the sidebar. Nothing here replaces an existing file.
public enum FileOperations {
  /// Adds `.md` unless the name already has a Markdown extension.
  public static func createFile(named name: String, in folder: URL) throws -> URL {
    let url = try destination(MarkdownFile.matches(URL(fileURLWithPath: "/" + name)) ? name : name + ".md", in: folder)
    try Data().write(to: url, options: .withoutOverwriting)
    return url
  }

  public static func createFolder(named name: String, in folder: URL) throws -> URL {
    let url = try destination(name, in: folder)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    return url
  }

  public static func rename(_ url: URL, to name: String) throws -> URL {
    try checkName(name)
    let target = url.deletingLastPathComponent().appendingPathComponent(name)
    if target.path == url.path { return url }
    // Changing only the case names the same file on most Mac volumes.
    if exists(target), !isSameItem(url, target) { throw FileOperationError.alreadyExists(name) }
    try FileManager.default.moveItem(at: url, to: target)
    return target
  }

  public static func move(_ url: URL, into folder: URL) throws -> URL {
    if folder.path(below: url) != nil { throw FileOperationError.intoItself }
    let target = folder.appendingPathComponent(url.lastPathComponent)
    if exists(target) {
      if isSameItem(url, target) { return url }
      throw FileOperationError.alreadyExists(url.lastPathComponent)
    }
    try FileManager.default.moveItem(at: url, to: target)
    return target
  }

  /// Copying within the same folder makes “name (copy)”, then “name (copy 2)”.
  public static func copy(_ url: URL, into folder: URL) throws -> URL {
    if folder.path(below: url) != nil { throw FileOperationError.intoItself }
    var target = folder.appendingPathComponent(url.lastPathComponent)
    if exists(target) {
      guard isSameItem(url, target) else { throw FileOperationError.alreadyExists(url.lastPathComponent) }
      let suffix = url.pathExtension.isEmpty ? "" : "." + url.pathExtension
      let base = url.lastPathComponent.dropLast(suffix.count)
      var number = 1
      repeat {
        target = folder.appendingPathComponent("\(base) (copy\(number == 1 ? "" : " \(number)"))\(suffix)")
        number += 1
      } while exists(target)
    }
    try FileManager.default.copyItem(at: url, to: target)
    return target
  }

  private static func checkName(_ name: String) throws {
    guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/") else { throw FileOperationError.invalidName }
  }

  private static func destination(_ name: String, in folder: URL) throws -> URL {
    try checkName(name)
    let url = folder.appendingPathComponent(name)
    if exists(url) { throw FileOperationError.alreadyExists(name) }
    return url
  }

  /// Unlike `fileExists`, also sees a link whose target is missing.
  private static func exists(_ url: URL) -> Bool { identity(url) != nil }

  private static func isSameItem(_ a: URL, _ b: URL) -> Bool { identity(a).map { $0 == identity(b) } ?? false }

  private static func identity(_ url: URL) -> [UInt64]? {
    var info = stat()
    return lstat(url.path, &info) == 0 ? [UInt64(bitPattern: Int64(info.st_dev)), info.st_ino] : nil
  }
}
