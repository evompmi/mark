import AppKit
import MarkTextCore
import Observation
import SwiftUI

final class WorkspaceWindowController: NSWindowController {
  let workspace: Workspace
  private let editor = EditorContainer()
  private(set) lazy var folderOutline = FolderOutlineController(tree: workspace.folders, actions: self)
  private let split = NSSplitViewController()
  private let sidebar: NSSplitViewItem
  private let outline: NSSplitViewItem
  private var isClosing = false
  private static var cascadePoint = NSPoint.zero

  init(files: DocumentFileStore) {
    workspace = Workspace(files: files)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    // The real contents need the finished controller, so they are filled in below.
    sidebar = NSSplitViewItem(sidebarWithViewController: NSViewController())
    outline = NSSplitViewItem(inspectorWithViewController: NSViewController())
    super.init(window: window)

    sidebar.viewController = hosting(SidebarView(workspace: workspace, folderOutline: folderOutline, actions: self))
    sidebar.minimumThickness = 200
    sidebar.maximumThickness = 480
    sidebar.isCollapsed = true
    outline.viewController = hosting(OutlineView(workspace: workspace).frame(maxWidth: .infinity, maxHeight: .infinity).themeBackground(\.sidebar))
    outline.minimumThickness = 180
    outline.maximumThickness = 420
    outline.isCollapsed = true
    let content = NSSplitViewItem(viewController: hosting(WorkspaceView(workspace: workspace, editor: editor, actions: self).themeBackground(\.background)))
    content.minimumThickness = 420
    split.splitViewItems = [sidebar, content, outline]

    window.contentViewController = split
    window.setContentSize(NSSize(width: 1100, height: 760))
    window.contentMinSize = NSSize(width: 480, height: 320)
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.tabbingMode = .disallowed
    window.delegate = self
    let toolbar = NSToolbar(identifier: "workspace")
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    window.toolbar = toolbar
    window.toolbarStyle = .unifiedCompact
    window.center()
    Self.cascadePoint = window.cascadeTopLeft(from: Self.cascadePoint)
    workspace.folderSearch.folders = { [weak self] in self?.workspace.folders.roots.map(\.url) ?? [] }
    workspace.onSelect = { [editor] in
      editor.show($0?.bridge?.webView)
      AppDelegate.shared.scheduleSleep()
    }
    settingsDidChange()
    trackTitle()
    trackSession()
  }

  required init?(coder: NSCoder) { fatalError("Windows are created in code") }

  private func hosting(_ view: some View) -> NSViewController {
    let controller = NSHostingController(rootView: view)
    // Otherwise the content's ideal size would resize the window.
    controller.sizingOptions = []
    return controller
  }

  /// Shows nothing yet, so it can take a file or folder that asks for its own window.
  var isUnused: Bool { workspace.folders.roots.isEmpty && workspace.tabs.allSatisfy(\.isBlank) }

  func focusEditor() { workspace.current?.bridge?.webView.focus() }

  private func trackTitle() {
    withObservationTracking {
      let document = workspace.current
      window?.title = document?.title ?? workspace.folders.roots.first?.name ?? "Märk"
      window?.representedURL = document?.url
      window?.isDocumentEdited = workspace.tabs.contains(where: \.isEdited)
    } onChange: { [weak self] in
      Task { @MainActor in self?.trackTitle() }
    }
  }

  /// Applies the settings that concern the window itself.
  func settingsDidChange() {
    window?.appearance = NSAppearance(named: ThemeModel.shared.current.isDark ? .darkAqua : .aqua)
    workspace.folders.rules = EditorOptions.folderRules
    workspace.tabs.forEach { $0.applyAppearance() }
    if EditorOptions.showsOutlineInSidebar {
      outline.isCollapsed = true
    } else if workspace.pane == .outline {
      workspace.pane = .files
    }
  }

  // MARK: Session

  private func trackSession() {
    withObservationTracking {
      for tab in workspace.tabs { _ = (tab.url, tab.textVersion, tab.isEdited, tab.format, tab.isPreview, tab.isReadOnly) }
      _ = (workspace.current?.id, workspace.showsTabBar, workspace.modes, workspace.folders.roots.count)
    } onChange: { [weak self] in
      Task { @MainActor in
        AppDelegate.shared.session?.schedule()
        self?.trackSession()
      }
    }
  }

  func saved(discarding discarded: Set<UUID>) async -> SavedWindow {
    var saved = SavedWindow(frame: window?.frame ?? .zero)
    for tab in workspace.tabs {
      let isHidden = tab !== workspace.current
      if let tab = await tab.saved(discardingChanges: discarded.contains(tab.id), isHidden: isHidden) { saved.tabs.append(tab) }
    }
    saved.currentTab = workspace.current?.id
    saved.folders = workspace.folders.roots.map(\.url)
    saved.expandedFolders = folderOutline.expandedFolders
    func width(_ item: NSSplitViewItem) -> Double? { item.isCollapsed ? nil : item.viewController.view.frame.width }
    saved.sidebarWidth = width(sidebar)
    saved.outlineWidth = width(outline)
    saved.showsTabBar = workspace.showsTabBar
    saved.isFocused = workspace.modes.isFocused
    saved.isTypewriter = workspace.modes.isTypewriter
    saved.isSource = workspace.modes.isSource
    return saved
  }

  func restore(_ saved: SavedWindow) {
    if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(saved.frame) }) { window?.setFrame(saved.frame, display: false) }
    let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
    saved.folders.filter(exists).forEach(workspace.folders.add)
    folderOutline.expandedFolders = saved.expandedFolders
    workspace.showsTabBar = saved.showsTabBar
    workspace.modes = ViewModes(
      isFocused: saved.isFocused ?? false, isTypewriter: saved.isTypewriter ?? false, isSource: saved.isSource ?? false)
    sidebar.isCollapsed = saved.sidebarWidth == nil
    outline.isCollapsed = saved.outlineWidth == nil || EditorOptions.showsOutlineInSidebar
    split.view.layoutSubtreeIfNeeded()
    if let width = saved.sidebarWidth { split.splitView.setPosition(width, ofDividerAt: 0) }
    if let width = saved.outlineWidth { split.splitView.setPosition(split.view.bounds.width - width, ofDividerAt: 1) }
    workspace.restore(saved.tabs.filter { tab in tab.draft != nil || tab.url.map(exists) == true }, current: saved.currentTab)
    prepareTabs()
    focusEditor()
  }

  // MARK: Opening

  func openEmptyTab() async throws {
    try await workspace.addEmptyTab()
    prepareTabs()
    focusEditor()
  }

  func open(_ url: URL, asPreview: Bool = false) async throws {
    let isCurrentInSidebar = window?.firstResponder is FolderOutlineView
    guard let tab = try await workspace.open(url, asPreview: asPreview) else { return }
    prepareTabs()
    // Arrow keys keep working in the sidebar while looking through files.
    if !(asPreview && isCurrentInSidebar) { tab.bridge?.webView.focus() }
    if !asPreview { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
  }

  func prepareTabs() {
    for tab in workspace.tabs {
      tab.onOpenLink = { [weak self, weak tab] in if let self, let tab { open(link: $0, from: tab) } }
      tab.onOpenDocuments = { [weak self] in self?.open($0) }
      tab.folderRoots = { [weak self] in self?.workspace.folders.roots.map(\.url) ?? [] }
      tab.onWakeFailure = { [weak self, weak tab] in if let self, let tab { wakeDidFail(tab, $0) } }
    }
  }

  private func wakeDidFail(_ tab: DocumentModel, _ error: any Error) {
    if tab.isUnread { workspace.close(tab) }
    report("“\(tab.title)” couldn’t be opened.", error.localizedDescription)
  }

  private func open(_ urls: [URL]) {
    AppDelegate.shared.open(urls)
  }

  // MARK: Saving

  /// Returns whether the document is now safely on disk.
  @discardableResult
  func save(_ model: DocumentModel) async -> Bool { model.url == nil ? await saveAs(model) : await write(model, to: nil) }

  @discardableResult
  func saveAs(_ model: DocumentModel) async -> Bool {
    guard let window else { return false }
    let panel = NSSavePanel()
    panel.allowedContentTypes = DocumentType.openable
    panel.allowsOtherFileTypes = true
    panel.isExtensionHidden = false
    panel.nameFieldStringValue = model.url?.lastPathComponent ?? String(localized: "Untitled") + ".md"
    panel.directoryURL = (model.url ?? workspace.folders.roots.first.map { $0.url.appendingPathComponent("a") })?.deletingLastPathComponent()
    guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return false }
    // The save panel has already asked about replacing an existing file.
    guard await write(model, to: url, overwriting: true) else { return false }
    NSDocumentController.shared.noteNewRecentDocumentURL(url)
    return true
  }

  private func write(_ model: DocumentModel, to url: URL?, overwriting: Bool = false) async -> Bool {
    do {
      try await model.save(to: url, overwriting: overwriting)
      return true
    } catch DocumentFileError.changedOnDisk {
      switch await ask(
        "“\(model.title)” was changed by another app.",
        String(localized: "Saving replaces those changes with your version."), ["Save As…", "Replace", "Cancel"], destructive: 1)
      {
      case 0: return await saveAs(model)
      case 1: return await write(model, to: url, overwriting: true)
      default: return false
      }
    } catch let error as DocumentFileError {
      guard case .encodingLoss = error else { return await report(error, model) }
      guard await ask("This text can’t be saved as \(model.format.encoding.displayName).", error.localizedDescription, ["Save as UTF-8", "Cancel"]) == 0
      else { return false }
      model.format.encoding = .utf8
      return await write(model, to: url, overwriting: overwriting)
    } catch {
      return await report(error, model)
    }
  }

  private func report(_ error: any Error, _ model: DocumentModel) async -> Bool {
    _ = await ask("“\(model.title)” couldn’t be saved.", error.localizedDescription, ["OK"])
    return false
  }

  /// Index of the chosen button.
  func ask(_ title: String.LocalizationValue, _ detail: String, _ buttons: [String.LocalizationValue], destructive: Int? = nil) async -> Int {
    let alert = NSAlert()
    alert.messageText = String(localized: title)
    alert.informativeText = detail
    for (index, name) in buttons.enumerated() {
      let button = alert.addButton(withTitle: String(localized: name))
      button.hasDestructiveAction = index == destructive
      if name == "Cancel" { button.keyEquivalent = "\u{1b}" }
    }
    guard let window else { return buttons.count - 1 }
    let response = await alert.beginSheetModal(for: window)
    return response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
  }

  /// Asks about every document with unsaved changes. Returns `false` when the user wants to keep
  /// one of them open.
  /// - Parameter discarded: Documents that needn't be saved, with their `changeCount` at the time
  ///   the user said so. Later changes are asked about again.
  func confirmClosing(_ tabs: [DocumentModel], discarded: inout [UUID: Int]) async -> Bool {
    for tab in tabs {
      await tab.autosaveNow()
      // The last keystrokes may not have been reported yet.
      await tab.refreshEditedState()
      guard tab.isEdited, discarded[tab.id] != tab.changeCount else { continue }
      workspace.select(tab)
      window?.makeKeyAndOrderFront(nil)
      // Inside the list of buttons, this condition makes the compiler hang while it collects texts.
      var saveTitle: String.LocalizationValue = "Save"
      if tab.isReadOnly { saveTitle = "Switch to Edit Mode and Save" }
      switch await ask(
        "Do you want to save the changes you made to “\(tab.title)”?",
        String(localized: "Your changes will be lost if you don’t save them."),
        [saveTitle, "Cancel", "Don’t Save"], destructive: 2)
      {
      case 0:
        tab.setReadOnly(false)
        guard await save(tab) else { return false }
      case 2: discarded[tab.id] = tab.changeCount
      default: return false
      }
    }
    return true
  }

  // MARK: Links

  private func open(link: String, from model: DocumentModel) {
    if let url = URL(string: link), let scheme = url.scheme?.lowercased(), scheme != "file" {
      if ["http", "https", "mailto"].contains(scheme) { NSWorkspace.shared.open(url) }
      return
    }
    let path = link.replacing(/^file:\/\//, with: "").prefix { $0 != "#" }
    guard !path.isEmpty, path.hasPrefix("/") || model.url != nil else { return }
    let file = URL(fileURLWithPath: path.removingPercentEncoding ?? String(path), relativeTo: model.url?.deletingLastPathComponent()).standardizedFileURL
    if MarkdownFile.matches(file) {
      openFile(file, asPreview: false)
    } else {
      // Opening could run a program that a document points to, so only show it.
      NSWorkspace.shared.activateFileViewerSelecting([file])
    }
  }
}

extension WorkspaceWindowController: NSWindowDelegate {
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard !isClosing else { return false }
    isClosing = true
    Task {
      var discarded: [UUID: Int] = [:]
      if await confirmClosing(workspace.tabs, discarded: &discarded) {
        // The last window comes back at the next launch, without the changes that were discarded.
        if AppDelegate.shared.windows.count == 1 { await AppDelegate.shared.session?.save(discarding: Set(discarded.keys)) }
        sender.close()
      }
      isClosing = false
    }
    return false
  }

  func windowWillClose(_ notification: Notification) { AppDelegate.shared.windowDidClose(self) }
  func windowDidMove(_ notification: Notification) { AppDelegate.shared.session?.schedule() }
  func windowDidResize(_ notification: Notification) { AppDelegate.shared.session?.schedule() }
}

// MARK: - Tabs and folders

extension WorkspaceWindowController: WorkspaceActions {
  var allTabs: [DocumentModel] { workspace.tabs }

  func newTab() { perform { try await self.openEmptyTab() } }

  func select(_ tab: DocumentModel) {
    workspace.select(tab)
    focusEditor()
  }

  func close(_ tabs: [DocumentModel]) {
    guard window?.attachedSheet == nil else { return }
    Task {
      var discarded: [UUID: Int] = [:]
      guard await confirmClosing(tabs, discarded: &discarded) else { return }
      workspace.close(tabs)
      focusEditor()
    }
  }

  func openFile(_ url: URL, asPreview: Bool) {
    // A file open in another window is shown there, so two editors never compete for one file.
    if let owner = AppDelegate.shared.windows.first(where: { $0 !== self && $0.workspace.tab(for: url) != nil }) {
      owner.window?.makeKeyAndOrderFront(nil)
      return owner.openFile(url, asPreview: asPreview)
    }
    perform { try await self.open(url, asPreview: asPreview) }
  }

  /// Opens the files one after the other, so their tabs are in the same order.
  func openFiles(_ urls: [URL], readOnly: Bool = false) {
    Task {
      for url in urls {
        do {
          try await open(url)
          if readOnly { workspace.tab(for: url)?.setReadOnly(true) }
        } catch {
          _ = await ask("“\(url.lastPathComponent)” couldn’t be opened.", error.localizedDescription, ["OK"])
        }
      }
    }
  }

  func openFile(_ url: URL, showing match: TextMatch) {
    perform {
      try await self.open(url)
      guard let tab = self.workspace.tab(for: url) else { return }
      try await tab.waitUntilAwake()
      await tab.refreshEditedState()
      let target = match.position(from: tab.savedText, in: tab.latestMarkdown)
      tab.bridge?.select(from: target.start, to: target.end)
    }
  }

  func revert(_ tab: DocumentModel) { perform { try await tab.revertToDisk() } }

  func saveCopy(_ tab: DocumentModel) { Task { await saveAs(tab) } }

  func rename(_ tab: DocumentModel) {
    guard let url = tab.url, let window else { return }
    let alert = NSAlert()
    alert.messageText = String(localized: "Rename “\(tab.title)”")
    let field = NSTextField(string: tab.title)
    field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    alert.addButton(withTitle: String(localized: "Rename"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    Task {
      guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn, field.stringValue != tab.title else { return }
      if let renamed = await rename(url, to: field.stringValue) { workspace.folders.refresh(renamed.deletingLastPathComponent()) }
    }
  }

  func revealInSidebar(_ tab: DocumentModel) {
    guard let url = tab.url else { return }
    guard workspace.folders.node(for: url) != nil else {
      return report("This file isn’t in the sidebar.", String(localized: "Add its folder to the sidebar first."))
    }
    workspace.pane = .files
    sidebar.isCollapsed = false
    // The tree appears with the next layout.
    Task { folderOutline.reveal(url) }
  }

  func addFolder(_ url: URL?) {
    if let url { return show(folder: url) }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = true
    panel.prompt = String(localized: "Add")
    guard let window else { return }
    Task { if await panel.beginSheetModal(for: window) == .OK { panel.urls.forEach(show(folder:)) } }
  }

  private func show(folder: URL) {
    workspace.folders.add(folder)
    workspace.pane = .files
    sidebar.isCollapsed = false
    workspace.folderSearch.foldersDidChange()
    NSDocumentController.shared.noteNewRecentDocumentURL(folder)
  }

  func removeFolder(_ root: FolderNode) {
    workspace.folders.remove(root)
    workspace.folderSearch.foldersDidChange()
  }

  func createItem(isFolder: Bool, in folder: URL) -> URL? {
    for number in 1...999 {
      let name = (isFolder ? String(localized: "New Folder") : String(localized: "Untitled")) + (number == 1 ? "" : " \(number)")
      do {
        return try isFolder ? FileOperations.createFolder(named: name, in: folder) : FileOperations.createFile(named: name, in: folder)
      } catch FileOperationError.alreadyExists {
      } catch {
        report("The item couldn’t be created.", error.localizedDescription)
        return nil
      }
    }
    return nil
  }

  func rename(_ url: URL, to name: String) async -> URL? {
    await relocate(url, failure: "“\(url.lastPathComponent)” couldn’t be renamed.") { try FileOperations.rename(url, to: name) }
  }

  func moveItem(_ url: URL, into folder: URL, asking: Bool) async -> URL? {
    if asking,
      await ask("Move “\(url.lastPathComponent)” to “\(folder.lastPathComponent)”?", folder.path, ["Move", "Cancel"]) != 0 { return nil }
    return await relocate(url, failure: "“\(url.lastPathComponent)” couldn’t be moved.") { try FileOperations.move(url, into: folder) }
  }

  func copyItem(_ url: URL, into folder: URL) -> URL? {
    do { return try FileOperations.copy(url, into: folder) } catch {
      report("“\(url.lastPathComponent)” couldn’t be copied.", error.localizedDescription)
      return nil
    }
  }

  func trash(_ url: URL) async {
    guard await ask("Move “\(url.lastPathComponent)” to the Trash?", String(localized: "You can put it back from the Trash."), ["Move to Trash", "Cancel"], destructive: 0) == 0
    else { return }
    do { try await NSWorkspace.shared.recycle([url]) } catch {
      report("“\(url.lastPathComponent)” couldn’t be moved to the Trash.", error.localizedDescription)
    }
  }

  /// Moves a file or folder, and tells every open document inside it about its new place.
  private func relocate(_ url: URL, failure: String.LocalizationValue, _ operation: () throws -> URL) async -> URL? {
    // These paths can only be compared while the files are still in their old place.
    let affected = AppDelegate.shared.windows.flatMap(\.workspace.tabs).compactMap { tab -> (DocumentModel, String)? in
      (tab.url?.path(below: url)).map { (tab, $0) }
    }
    // A save that is still running would write to the old place.
    for (tab, _) in affected { await tab.finishSaving() }
    do {
      let new = try operation()
      for (tab, path) in affected { tab.fileDidMove(to: path.isEmpty ? new : new.appendingPathComponent(path)) }
      return new
    } catch {
      report(failure, error.localizedDescription)
      return nil
    }
  }

  private func report(_ title: String.LocalizationValue, _ detail: String) { Task { _ = await ask(title, detail, ["OK"]) } }

  private func perform(_ action: @escaping () async throws -> Void) {
    Task { do { try await action() } catch { report("The file couldn’t be opened.", error.localizedDescription) } }
  }
}

// MARK: - Toolbar

extension WorkspaceWindowController: NSToolbarDelegate {
  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.flexibleSpace, Self.sidebarButton, .sidebarTrackingSeparator, .flexibleSpace, .inspectorTrackingSeparator, .flexibleSpace, Self.outlineButton]
  }

  func toolbar(
    _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool
  ) -> NSToolbarItem? {
    let item = NSToolbarItem(itemIdentifier: identifier)
    switch identifier {
    case Self.sidebarButton:
      item.label = String(localized: "Sidebar")
      item.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: String(localized: "Show or Hide Sidebar"))
      item.toolTip = String(localized: "Show or Hide Sidebar")
      item.action = #selector(toggleSidebarPane)
    case Self.outlineButton:
      item.label = String(localized: "Outline")
      item.image = NSImage(systemSymbolName: "list.bullet.indent", accessibilityDescription: String(localized: "Show or Hide Outline"))
      item.toolTip = String(localized: "Show or Hide Outline")
      item.action = #selector(toggleOutline)
    default: return nil
    }
    item.isBordered = true
    item.target = self
    return item
  }

  private static let sidebarButton = NSToolbarItem.Identifier("sidebar")
  private static let outlineButton = NSToolbarItem.Identifier("outline")

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }
}

// MARK: - Menu actions

extension WorkspaceWindowController: NSMenuItemValidation {
  private var bridge: EditorBridge? { workspace.current?.bridge }
  /// A text field of the window, such as Find, rather than the document.
  private var focusedField: NSTextView? { window?.firstResponder as? NSTextView }

  @objc func newTab(_ sender: Any?) { newTab() }
  @objc func openFolder(_ sender: Any?) { addFolder(nil) }
  @objc func closeTab(_ sender: Any?) {
    if let tab = workspace.current { close([tab]) } else { window?.performClose(sender) }
  }
  @objc func saveDocument(_ sender: Any?) { if let tab = workspace.current { Task { await save(tab) } } }
  @objc func saveDocumentAs(_ sender: Any?) { if let tab = workspace.current { Task { await saveAs(tab) } } }
  @objc func renameDocument(_ sender: Any?) { if let tab = workspace.current { rename(tab) } }
  @objc func undo(_ sender: Any?) { if let focusedField { focusedField.undoManager?.undo() } else { bridge?.undo() } }
  @objc func redo(_ sender: Any?) { if let focusedField { focusedField.undoManager?.redo() } else { bridge?.redo() } }
  @objc func selectWholeDocument(_ sender: Any?) { if let focusedField { focusedField.selectAll(sender) } else { bridge?.selectAll() } }
  @objc func applyFormat(_ sender: NSMenuItem) { bridge?.format(sender.representedObject as! String) }
  @objc func applyParagraph(_ sender: NSMenuItem) { bridge?.paragraph(sender.representedObject as! String) }
  @objc func runEditorCommand(_ sender: NSMenuItem) { bridge?.run(sender.representedObject as! String) }

  @objc func showFind(_ sender: Any?) { Task { await workspace.find.show(replacing: false) } }
  @objc func showReplace(_ sender: Any?) { Task { await workspace.find.show(replacing: true) } }
  @objc func findNext(_ sender: Any?) { Task { await workspace.find.find(next: true) } }
  @objc func findPrevious(_ sender: Any?) { Task { await workspace.find.find(next: false) } }
  @objc func findInFolder(_ sender: Any?) {
    Task {
      let text = await bridge?.selectedText() ?? ""
      workspace.pane = .search
      sidebar.isCollapsed = false
      workspace.folderSearch.focus(on: text)
    }
  }

  @objc func quickOpen(_ sender: Any?) { showQuickOpen(folders: workspace.folders.roots.map(\.url)) }
  @objc func quickOpenRecent(_ sender: Any?) { showQuickOpen(folders: []) }

  private func showQuickOpen(folders: [URL]) {
    guard let window else { return }
    let recent = NSDocumentController.shared.recentDocumentURLs.filter { !$0.hasDirectoryPath } + workspace.tabs.compactMap(\.url)
    let model = QuickOpenModel(recent: recent, folders: folders) { [weak self] in self?.openFile($0, asPreview: false) }
    PalettePanel.show(model, over: window)
  }

  @objc func toggleReadingMode(_ sender: Any?) {
    if let tab = workspace.current { tab.setReadOnly(!tab.isReadOnly) }
  }
  @objc func toggleSidebarPane(_ sender: Any?) { sidebar.animator().isCollapsed.toggle() }
  @objc func toggleOutline(_ sender: Any?) {
    guard EditorOptions.showsOutlineInSidebar else { return outline.animator().isCollapsed.toggle() }
    let isShowing = isOutlineVisible
    workspace.pane = .outline
    sidebar.animator().isCollapsed = isShowing
  }
  @objc func toggleFocusMode(_ sender: Any?) { workspace.modes.isFocused.toggle() }
  @objc func toggleTypewriterMode(_ sender: Any?) { workspace.modes.isTypewriter.toggle() }
  @objc func toggleSourceMode(_ sender: Any?) { workspace.modes.isSource.toggle() }
  @objc func reloadImages(_ sender: Any?) { bridge?.reloadImages() }
  @objc func revealCurrentTab(_ sender: Any?) { if let tab = workspace.current { revealInSidebar(tab) } }
  @objc func showCommandPalette(_ sender: Any?) {
    guard let window else { return }
    PalettePanel.show(CommandPalette(commands: Command.all(for: self)), over: window)
  }
  @objc func addFolderToSidebar(_ sender: Any?) { addFolder(nil) }
  @objc func toggleAlwaysOnTop(_ sender: Any?) { window?.level = window?.level == .floating ? .normal : .floating }
  @objc func collapseOutline(_ sender: Any?) { workspace.current?.setOutlineExpanded(false) }
  @objc func expandOutline(_ sender: Any?) { workspace.current?.setOutlineExpanded(true) }
  @objc func setLineEnding(_ sender: NSMenuItem) {
    if let ending = LineEnding(rawValue: sender.representedObject as! String) { workspace.current?.format.lineEnding = ending }
  }

  @objc func moveDocument(_ sender: Any?) {
    guard let url = workspace.current?.url, let window else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = String(localized: "Move")
    panel.directoryURL = url.deletingLastPathComponent()
    Task {
      guard await panel.beginSheetModal(for: window) == .OK, let folder = panel.url else { return }
      if await moveItem(url, into: folder, asking: false) != nil {
        workspace.folders.refresh(url.deletingLastPathComponent())
        workspace.folders.refresh(folder)
      }
    }
  }

  @objc func takeScreenshot(_ sender: Any?) {
    guard let tab = workspace.current else { return }
    Task {
      do {
        guard let file = try await Screenshot.take() else { return }
        tab.bridge?.pasteImage(file)
      } catch { report("The screenshot couldn’t be taken.", error.localizedDescription) }
    }
  }

  @objc func toggleTabBar(_ sender: Any?) { workspace.showsTabBar.toggle() }
  @objc func selectNextTab(_ sender: Any?) { selectNeighbor(1) }
  @objc func selectPreviousTab(_ sender: Any?) { selectNeighbor(-1) }
  @objc func selectTab(_ sender: NSMenuItem) { if let tab = workspace.tabs[safe: sender.tag] { select(tab) } }

  private func selectNeighbor(_ offset: Int) {
    workspace.selectNeighbor(offset: offset)
    focusEditor()
  }

  private var isOutlineVisible: Bool {
    EditorOptions.showsOutlineInSidebar ? !sidebar.isCollapsed && workspace.pane == .outline : !outline.isCollapsed
  }
  private var canEdit: Bool { workspace.current.map { !$0.isReadOnly && !$0.isViewing } ?? false }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(toggleSidebarPane): item.title = sidebar.isCollapsed ? String(localized: "Show Sidebar") : String(localized: "Hide Sidebar")
    case #selector(toggleOutline): item.title = isOutlineVisible ? String(localized: "Hide Outline") : String(localized: "Show Outline")
    case #selector(toggleFocusMode): item.state = workspace.modes.isFocused ? .on : .off
    case #selector(toggleTypewriterMode): item.state = workspace.modes.isTypewriter ? .on : .off
    case #selector(toggleSourceMode): item.state = workspace.modes.isSource ? .on : .off
    case #selector(toggleAlwaysOnTop): item.state = window?.level == .floating ? .on : .off
    case #selector(setLineEnding): item.state = workspace.current?.format.lineEnding.rawValue == item.representedObject as? String ? .on : .off
    case #selector(toggleTabBar): item.title = workspace.showsTabBar ? String(localized: "Hide Tab Bar") : String(localized: "Show Tab Bar")
    case #selector(toggleReadingMode): item.state = workspace.current?.isReadOnly == true ? .on : .off
    default: break
    }
    // Commands would act on the document behind an open sheet.
    guard window?.attachedSheet == nil else { return false }
    switch item.action {
    case #selector(runEditorCommand) where (item.representedObject as? String)?.hasPrefix("copyAs") == true:
      return workspace.current != nil && focusedField == nil && !workspace.modes.isSource
    case #selector(applyFormat), #selector(applyParagraph), #selector(runEditorCommand), #selector(takeScreenshot):
      return canEdit && focusedField == nil && !workspace.modes.isSource
    case #selector(toggleFocusMode), #selector(toggleTypewriterMode): return !workspace.modes.isSource
    case #selector(saveDocument), #selector(showReplace), #selector(setLineEnding): return canEdit
    case #selector(collapseOutline), #selector(expandOutline): return workspace.current?.headings.isEmpty == false
    case #selector(saveDocumentAs), #selector(showFind), #selector(findNext), #selector(findPrevious), #selector(toggleReadingMode),
      #selector(exportHTML), #selector(exportPDF), #selector(printDocument), #selector(convertWithPandoc):
      return workspace.current != nil
    case #selector(renameDocument), #selector(moveDocument), #selector(revealCurrentTab): return workspace.current?.url != nil
    case #selector(selectNextTab), #selector(selectPreviousTab): return workspace.tabs.count > 1
    case #selector(selectTab): return item.tag < workspace.tabs.count
    default: return true
    }
  }
}
