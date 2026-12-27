import AppKit
import MarkTextCore
import SwiftUI

/// What the sidebar asks the window to do. The window reports errors itself.
@MainActor protocol FolderActions: AnyObject {
  func openFile(_ url: URL, asPreview: Bool)
  func addFolder(_ url: URL?)
  func removeFolder(_ root: FolderNode)
  /// Returns the new item.
  func createItem(isFolder: Bool, in folder: URL) -> URL?
  func rename(_ url: URL, to name: String) async -> URL?
  func moveItem(_ url: URL, into folder: URL, asking: Bool) async -> URL?
  func copyItem(_ url: URL, into folder: URL) -> URL?
  func trash(_ url: URL) async
}

struct FolderOutline: NSViewRepresentable {
  /// Belongs to the window, so folders stay expanded while another pane is showing.
  let controller: FolderOutlineController
  let currentFile: URL?

  func makeNSView(context: Context) -> NSScrollView { controller.scrollView }
  func updateNSView(_ view: NSScrollView, context: Context) { controller.currentFileDidChange(to: currentFile) }
}

/// Uses `NSOutlineView`, because SwiftUI's lists are slow with thousands of files and can't
/// rename items in place.
final class FolderOutlineController: NSObject {
  let scrollView = NSScrollView()
  let outline = FolderOutlineView()
  private let tree: FolderTree
  private weak var actions: (any FolderActions)?
  private var currentFile: URL?
  private var renamedNode: FolderNode?
  /// A file that was just created opens once it has its final name.
  private var opensAfterRenaming = false
  private var needsReload = false
  private var cutPasteboardCount: Int?

  init(tree: FolderTree, actions: any FolderActions) {
    self.tree = tree
    self.actions = actions
    super.init()
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
    column.resizingMask = .autoresizingMask
    outline.addTableColumn(column)
    outline.outlineTableColumn = column
    outline.headerView = nil
    outline.style = .sourceList
    outline.rowSizeStyle = .default
    outline.autoresizesOutlineColumn = false
    outline.dataSource = self
    outline.delegate = self
    outline.target = self
    outline.action = #selector(didClick)
    outline.doubleAction = #selector(didDoubleClick)
    outline.controller = self
    outline.setAccessibilityLabel(String(localized: "Folders"))
    outline.registerForDraggedTypes([.fileURL])
    outline.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
    outline.setDraggingSourceOperationMask(.copy, forLocal: false)
    let menu = NSMenu()
    menu.delegate = self
    outline.menu = menu
    scrollView.documentView = outline
    scrollView.hasVerticalScroller = true
    scrollView.drawsBackground = false
    tree.onChange = { [weak self] in self?.reload($0) }
    reload(nil)
  }

  private func reload(_ node: FolderNode?) {
    // Reloading would end an unfinished rename and accept a half-typed name.
    guard renamedNode == nil else {
      needsReload = true
      return
    }
    let selected = selectedNode
    if let node { outline.reloadItem(node, reloadChildren: true) } else {
      let known = Set((0..<outline.numberOfRows).compactMap { outline.item(atRow: $0) as? FolderNode }.map(ObjectIdentifier.init))
      outline.reloadData()
      for root in tree.roots where !known.contains(ObjectIdentifier(root)) { outline.expandItem(root) }
    }
    if let selected { select(selected, scrolling: false) }
  }

  /// Folders shown open, each one after the folder it is in.
  var expandedFolders: [URL] {
    get {
      (0..<outline.numberOfRows).compactMap { outline.item(atRow: $0) as? FolderNode }.filter(outline.isItemExpanded).map(\.url)
    }
    set {
      outline.collapseItem(nil, collapseChildren: true)
      for url in newValue { if let node = tree.node(for: url) { outline.expandItem(node) } }
    }
  }

  func currentFileDidChange(to url: URL?) {
    guard url != currentFile else { return }
    currentFile = url
    if let url, EditorOptions.revealsCurrentFile { reveal(url) }
  }

  @discardableResult
  func reveal(_ url: URL) -> FolderNode? {
    guard let node = tree.node(for: url) else { return nil }
    var parents: [FolderNode] = []
    while let parent = (parents.last ?? node).parent { parents.append(parent) }
    parents.reversed().forEach { outline.expandItem($0) }
    select(node, scrolling: true)
    return node
  }

  private func select(_ node: FolderNode, scrolling: Bool) {
    let row = outline.row(forItem: node)
    guard row >= 0 else { return }
    outline.selectRowIndexes([row], byExtendingSelection: false)
    if scrolling { outline.scrollRowToVisible(row) }
  }

  // MARK: Commands

  private var selectedNode: FolderNode? { outline.item(atRow: outline.selectedRow) as? FolderNode }
  /// The item a context menu was opened on, or else the selected one.
  private var targetNode: FolderNode? { outline.clickedRow >= 0 ? outline.item(atRow: outline.clickedRow) as? FolderNode : selectedNode }
  private func folder(of node: FolderNode) -> URL { node.isFolder ? node.url : node.url.deletingLastPathComponent() }

  @objc private func didClick() {
    // The second click of a double-click arrives here too.
    guard NSApp.currentEvent?.clickCount ?? 1 < 2, let node = targetNode else { return }
    if node.isFolder { toggle(node) } else { actions?.openFile(node.url, asPreview: EditorOptions.opensPreviews) }
  }

  @objc private func didDoubleClick() {
    if let node = targetNode, !node.isFolder { actions?.openFile(node.url, asPreview: false) }
  }

  private func toggle(_ node: FolderNode) {
    if outline.isItemExpanded(node) { outline.animator().collapseItem(node) } else { outline.animator().expandItem(node) }
  }

  fileprivate func openSelection() {
    guard let node = selectedNode else { return }
    if node.isFolder { toggle(node) } else { actions?.openFile(node.url, asPreview: false) }
  }

  @objc private func newFile() { create(isFolder: false) }
  @objc private func newFolder() { create(isFolder: true) }

  private func create(isFolder: Bool) {
    guard let target = targetNode, let url = actions?.createItem(isFolder: isFolder, in: folder(of: target)) else { return }
    tree.refresh(url.deletingLastPathComponent())
    guard let node = reveal(url) else { return }
    startRenaming(node)
    opensAfterRenaming = !isFolder
  }

  @objc fileprivate func renameSelection() { if let node = targetNode { startRenaming(node) } }

  private func startRenaming(_ node: FolderNode) {
    let row = outline.row(forItem: node)
    guard row >= 0, node.parent != nil, let field = field(at: row) else { return }
    select(node, scrolling: true)
    renamedNode = node
    opensAfterRenaming = false
    field.isEditable = true
    outline.window?.makeFirstResponder(field)
    let name = node.name as NSString
    field.currentEditor()?.selectedRange = NSRange(location: 0, length: (node.isFolder ? name : name.deletingPathExtension as NSString).length)
  }

  private func field(at row: Int) -> NSTextField? {
    (outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView)?.textField
  }

  @objc fileprivate func trashSelection() {
    guard let node = targetNode, node.parent != nil else { return }
    Task {
      await actions?.trash(node.url)
      tree.refresh(node.url.deletingLastPathComponent())
    }
  }

  @objc fileprivate func copySelection() { putOnPasteboard(cutting: false) }
  @objc fileprivate func cutSelection() { putOnPasteboard(cutting: true) }

  private func putOnPasteboard(cutting: Bool) {
    guard let node = targetNode, node.parent != nil else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects([node.url as NSURL])
    cutPasteboardCount = cutting ? NSPasteboard.general.changeCount : nil
  }

  private var pasteboardFiles: [URL] {
    NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
  }

  @objc fileprivate func pasteIntoSelection() {
    guard let target = targetNode else { return }
    let files = pasteboardFiles
    let isMoving = cutPasteboardCount == NSPasteboard.general.changeCount
    let destination = folder(of: target)
    Task {
      var last: URL?
      for file in files {
        last = isMoving
          ? await actions?.moveItem(file, into: destination, asking: false) : actions?.copyItem(file, into: destination)
        tree.refresh(file.deletingLastPathComponent())
      }
      if isMoving { NSPasteboard.general.clearContents() }
      cutPasteboardCount = nil
      tree.refresh(destination)
      if let last { reveal(last) }
    }
  }

  @objc private func copyPath() {
    guard let node = targetNode else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(node.url.path, forType: .string)
  }

  @objc private func showInFinder() { if let node = targetNode { NSWorkspace.shared.activateFileViewerSelecting([node.url]) } }
  @objc private func removeFolder() { if let node = targetNode { actions?.removeFolder(node) } }
  @objc private func addFolder() { actions?.addFolder(nil) }
}

extension FolderOutlineController: NSMenuDelegate {
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ title: String.LocalizationValue, _ action: Selector, enabled: Bool = true) {
      let item = menu.addItem(withTitle: String(localized: title), action: enabled ? action : nil, keyEquivalent: "")
      item.target = self
    }
    guard outline.clickedRow >= 0, let node = targetNode else { return add("Add Folder…", #selector(addFolder)) }
    let isRoot = node.parent == nil
    add("New File", #selector(newFile))
    add("New Folder", #selector(newFolder))
    menu.addItem(.separator())
    if !isRoot {
      add("Cut", #selector(cutSelection))
      add("Copy", #selector(copySelection))
    }
    add("Paste", #selector(pasteIntoSelection), enabled: !pasteboardFiles.isEmpty)
    menu.addItem(.separator())
    if !isRoot {
      add("Rename", #selector(renameSelection))
      add("Move to Trash", #selector(trashSelection))
      menu.addItem(.separator())
    }
    add("Copy Path", #selector(copyPath))
    add("Show in Finder", #selector(showInFinder))
    if isRoot {
      menu.addItem(.separator())
      add("Remove Folder from Sidebar", #selector(removeFolder))
    }
  }
}

extension FolderOutlineController: NSOutlineViewDataSource, NSOutlineViewDelegate {
  private func children(_ item: Any?) -> [FolderNode] { (item as? FolderNode).map(tree.children) ?? tree.roots }

  func outlineView(_ view: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { children(item).count }
  func outlineView(_ view: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { children(item)[index] }
  func outlineView(_ view: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as! FolderNode).isFolder }

  func outlineView(_ view: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
    let node = item as! FolderNode
    let identifier = NSUserInterfaceItemIdentifier("cell")
    let cell = view.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView ?? makeCell(identifier)
    cell.textField?.stringValue = node.name
    cell.textField?.isEditable = false
    cell.toolTip = node.url.path
    cell.imageView?.image = NSImage(systemSymbolName: node.isFolder ? "folder" : "doc.text", accessibilityDescription: node.isFolder ? String(localized: "Folder") : String(localized: "File"))
    return cell
  }

  private func makeCell(_ identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
    let cell = NSTableCellView()
    cell.identifier = identifier
    let image = NSImageView()
    let field = NSTextField(labelWithString: "")
    field.lineBreakMode = .byTruncatingMiddle
    field.delegate = self
    for view in [image, field] {
      view.translatesAutoresizingMaskIntoConstraints = false
      cell.addSubview(view)
      view.centerYAnchor.constraint(equalTo: cell.centerYAnchor).isActive = true
    }
    cell.imageView = image
    cell.textField = field
    NSLayoutConstraint.activate([
      image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
      image.widthAnchor.constraint(equalToConstant: 18),
      field.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 5),
      field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
    ])
    return cell
  }

  // MARK: Dragging

  func outlineView(_ view: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
    let node = item as! FolderNode
    return node.parent == nil ? nil : node.url as NSURL
  }

  private func draggedURLs(_ info: any NSDraggingInfo) -> [URL] {
    info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
  }

  func outlineView(
    _ view: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int
  ) -> NSDragOperation {
    let urls = draggedURLs(info)
    guard info.draggingSource as? NSOutlineView === outline else {
      // Folders from Finder are added to the sidebar.
      guard !urls.isEmpty, urls.allSatisfy(\.hasDirectoryPath) else { return [] }
      view.setDropItem(nil, dropChildIndex: NSOutlineViewDropOnItemIndex)
      return .copy
    }
    guard let node = item as? FolderNode else { return [] }
    let target = node.isFolder ? node : node.parent
    guard let target, let url = urls.first, !url.deletingLastPathComponent().isSameFile(as: target.url), target.url.path(below: url) == nil
    else { return [] }
    view.setDropItem(target, dropChildIndex: NSOutlineViewDropOnItemIndex)
    return .move
  }

  func outlineView(_ view: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
    let urls = draggedURLs(info)
    guard let target = item as? FolderNode else {
      urls.forEach { actions?.addFolder($0) }
      return !urls.isEmpty
    }
    Task {
      for url in urls {
        guard let moved = await actions?.moveItem(url, into: target.url, asking: true) else { continue }
        tree.refresh(url.deletingLastPathComponent())
        tree.refresh(target.url)
        reveal(moved)
      }
    }
    return true
  }
}

extension FolderOutlineController: NSTextFieldDelegate {
  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    guard selector == #selector(NSResponder.cancelOperation), let node = renamedNode else { return false }
    control.stringValue = node.name
    outline.window?.makeFirstResponder(outline)
    return true
  }

  func controlTextDidEndEditing(_ notification: Notification) {
    guard let field = notification.object as? NSTextField, let node = renamedNode else { return }
    renamedNode = nil
    field.isEditable = false
    let name = field.stringValue
    let opens = opensAfterRenaming
    opensAfterRenaming = false
    if needsReload {
      needsReload = false
      reload(nil)
    }
    Task {
      var url = node.url
      if name != node.name, !name.isEmpty {
        if let renamed = await actions?.rename(node.url, to: name) { url = renamed } else { field.stringValue = node.name }
        tree.refresh(url.deletingLastPathComponent())
        reveal(url)
      }
      if opens { actions?.openFile(url, asPreview: false) }
    }
  }
}

final class FolderOutlineView: NSOutlineView {
  fileprivate weak var controller: FolderOutlineController?

  override func keyDown(with event: NSEvent) {
    let isCommand = event.modifierFlags.contains(.command)
    switch event.specialKey {
    case .carriageReturn, .enter: controller?.renameSelection()
    case .delete where isCommand, .deleteForward: controller?.trashSelection()
    case .downArrow where isCommand: controller?.openSelection()
    default: if event.charactersIgnoringModifiers == " " { controller?.openSelection() } else { super.keyDown(with: event) }
    }
  }

  @objc func copy(_ sender: Any?) { controller?.copySelection() }
  @objc func cut(_ sender: Any?) { controller?.cutSelection() }
  @objc func paste(_ sender: Any?) { controller?.pasteIntoSelection() }
}
