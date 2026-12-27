import Foundation
import MarkTextCore
import Observation

/// A file or folder in the sidebar. The object stays the same while the item exists, so the
/// outline view remembers what is selected and expanded.
final class FolderNode {
  let url: URL
  let isFolder: Bool
  private(set) weak var parent: FolderNode?
  /// `nil` until the folder is first opened.
  fileprivate(set) var children: [FolderNode]?

  fileprivate init(_ url: URL, isFolder: Bool, parent: FolderNode?) {
    self.url = url
    self.isFolder = isFolder
    self.parent = parent
  }

  var name: String { url.lastPathComponent }
}

/// The folders open in one window. Folders are read when they are first opened in the sidebar.
@Observable final class FolderTree {
  private(set) var roots: [FolderNode] = []
  /// Called with the folder whose children changed, or `nil` when the list of roots did.
  @ObservationIgnored var onChange: (FolderNode?) -> Void = { _ in }
  @ObservationIgnored private var watchers: [ObjectIdentifier: PathWatcher] = [:]
  @ObservationIgnored var rules: FolderRules {
    didSet { if rules != oldValue { roots.forEach(readAgain) } }
  }

  init(rules: FolderRules) { self.rules = rules }

  func add(_ folder: URL) {
    guard !roots.contains(where: { $0.url.isSameFile(as: folder) }) else { return }
    let root = FolderNode(folder.standardizedFileURL, isFolder: true, parent: nil)
    roots.append(root)
    watchers[ObjectIdentifier(root)] = PathWatcher(root.url) { [weak self, weak root] paths in
      if let self, let root { filesDidChange(paths, in: root) }
    }
    onChange(nil)
  }

  func remove(_ root: FolderNode) {
    roots.removeAll { $0 === root }
    watchers[ObjectIdentifier(root)] = nil
    onChange(nil)
  }

  func children(of node: FolderNode) -> [FolderNode] {
    if node.isFolder, node.children == nil { read(node) }
    return node.children ?? []
  }

  /// Finds the item, reading the folders above it if needed.
  func node(for url: URL) -> FolderNode? {
    for root in roots {
      guard let path = url.path(below: root.url) else { continue }
      var node = root
      for name in path.split(separator: "/") {
        guard let child = children(of: node).first(where: { $0.name.compare(String(name), options: .literal) == .orderedSame }) else { return nil }
        node = child
      }
      return node
    }
    return nil
  }

  /// Rereads a folder now, without waiting for the system to report the change.
  func refresh(_ folder: URL) {
    for root in roots { filesDidChange([folder.canonicalPath], in: root) }
  }

  private func filesDidChange(_ paths: [String], in root: FolderNode) {
    let base = root.url.canonicalPath
    let prefix = base == "/" ? base : base + "/"
    /// `nil` for folders that the tree leaves out or hasn't read. Nothing in them needs a search, even
    /// if thousands of files change there.
    var folders: [String: FolderNode?] = [:]
    func node(at path: String) -> FolderNode? {
      if path == base { return root }
      guard path.hasPrefix(prefix) else { return nil }
      let parent = (path as NSString).deletingLastPathComponent
      let folder: FolderNode?
      if let known = folders[parent] { folder = known } else {
        folder = node(at: parent)
        folders[parent] = .some(folder)
      }
      guard let children = folder?.children else { return nil }
      let name = (path as NSString).lastPathComponent
      return children.first { $0.name.compare(name, options: .literal) == .orderedSame }
    }
    var changed: [ObjectIdentifier: FolderNode] = [:]
    for path in Set(paths.flatMap { [$0, ($0 as NSString).deletingLastPathComponent] }) {
      // A folder that hasn't been read yet will be up to date when it is.
      if let node = node(at: path), node.children != nil { changed[ObjectIdentifier(node)] = node }
    }
    for node in changed.values where read(node) { onChange(node) }
  }

  private func readAgain(_ node: FolderNode) {
    guard node.children != nil else { return }
    if read(node) { onChange(node) }
    node.children?.forEach(readAgain)
  }

  /// Returns whether anything changed.
  @discardableResult
  private func read(_ node: FolderNode) -> Bool {
    let entries = (try? FolderListing.entries(in: node.url, rules: rules)) ?? []
    let old = node.children ?? []
    let known = Dictionary(old.map { ($0.url.path, $0) }) { first, _ in first }
    let new = entries.map { entry in
      if let same = known[entry.url.path], same.isFolder == entry.isFolder { return same }
      return FolderNode(entry.url, isFolder: entry.isFolder, parent: node)
    }
    node.children = new
    return !new.elementsEqual(old) { $0 === $1 }
  }
}
