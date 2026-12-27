import Foundation

public enum MarkdownFile {
  /// MarkText's list of Markdown extensions; the first is the default.
  public static let extensions = ["md", "markdown", "mdown", "mkdn", "mkd", "mdwn", "mdtxt", "mdtext", "mdx", "text", "txt"]

  public static func matches(_ url: URL) -> Bool { extensions.contains(url.pathExtension.lowercased()) }
}

public struct FolderEntry: Hashable, Sendable {
  public var url: URL
  public var isFolder: Bool
  public var created: Date
  public var modified: Date

  public var name: String { url.lastPathComponent }
}

public struct FolderSort: Equatable, Sendable {
  public enum Key: String, Sendable { case created, modified, title }

  public var key: Key
  public var descending: Bool

  public init(key: Key = .title, descending: Bool = false) {
    self.key = key
    self.descending = descending
  }

  func isOrdered(_ a: FolderEntry, _ b: FolderEntry) -> Bool {
    if a.isFolder != b.isFolder { return a.isFolder }
    let byName = a.name.localizedStandardCompare(b.name)
    // Only files follow the chosen order.
    if a.isFolder { return byName == .orderedAscending }
    let order: ComparisonResult = switch key {
    case .created: a.created.compare(b.created)
    case .modified: a.modified.compare(b.modified)
    case .title: byName
    }
    if order == .orderedSame { return byName == .orderedAscending }
    return order == (descending ? .orderedDescending : .orderedAscending)
  }
}

/// Which items a folder shows, and in which order.
public struct FolderRules: Equatable, Sendable {
  public var sort = FolderSort()
  public var showsHidden = false
  /// Patterns of files and folders to leave out.
  public var exclusions: [String] = []

  public init() {}
}

public enum FolderListing {
  /// Subfolders and Markdown files directly inside `folder`. `node_modules`, app archives and the
  /// Finder's own files are always left out.
  public nonisolated static func entries(in folder: URL, rules: FolderRules = FolderRules()) throws -> [FolderEntry] {
    let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .creationDateKey, .contentModificationDateKey]
    let exclusions = rules.exclusions.map(GlobPattern.init)
    // Listing by path keeps the folder's own spelling; the URL variant can return /private/var for /var.
    return try FileManager.default.contentsOfDirectory(atPath: folder.path).compactMap { name in
      guard rules.showsHidden || !name.hasPrefix("."), name != ".git", name != ".DS_Store", !name.hasPrefix("node_modules"), !name.hasSuffix(".asar") else { return nil }
      let url = folder.appendingPathComponent(name)
      guard !exclusions.contains(where: { $0.matches(url.path) }) else { return nil }
      guard var values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
      if values.isSymbolicLink == true, let target = try? url.resolvingSymlinksInPath().resourceValues(forKeys: Set(keys)) { values = target }
      let isFolder = values.isDirectory == true && values.isPackage != true
      guard isFolder || (values.isDirectory != true && MarkdownFile.matches(url)) else { return nil }
      return FolderEntry(
        url: url, isFolder: isFolder, created: values.creationDate ?? .distantPast, modified: values.contentModificationDate ?? .distantPast)
    }
    .sorted(by: rules.sort.isOrdered)
  }
}

extension URL {
  /// The path without symbolic links, which is how the system reports file changes. Works for a
  /// missing file as long as its folder exists.
  public var canonicalPath: String {
    if let real = realpath(path, nil) {
      defer { free(real) }
      return String(cString: real)
    }
    guard path != "/", !path.isEmpty else { return path }
    let parent = deletingLastPathComponent().canonicalPath
    return (parent == "/" ? "" : parent) + "/" + lastPathComponent
  }

  /// Whether both name the same existing file, or the same path if there is no file.
  public func isSameFile(as other: URL) -> Bool { canonicalPath == other.canonicalPath }

  /// The part of the path below `folder`, empty for the folder itself, or `nil` when outside it.
  public func path(below folder: URL) -> String? {
    let base = folder.canonicalPath
    let path = canonicalPath
    if path == base { return "" }
    let prefix = base == "/" ? "/" : base + "/"
    return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : nil
  }
}
