import AppKit
import MarkTextCore

final class AppDelegate: NSObject, NSApplicationDelegate {
  static var shared: AppDelegate { NSApp.delegate as! AppDelegate }

  private let files = DocumentFileStore()
  private(set) var windows: [WorkspaceWindowController] = []
  private let recentMenu = RecentDocumentsMenu()
  /// `nil` in tests, which must not replace the user's session.
  private(set) var session: SessionKeeper?
  private var pendingSleep: Task<Void, Never>?
  private var pendingSettings: Task<Void, Never>?
  private var appliedOptions: NSDictionary = [:]
  private var appearanceObserver: NSKeyValueObservation?

  func applicationWillFinishLaunching(_ notification: Notification) {
    UserDefaults.standard.register(defaults: Preferences.defaults.merging(["WebContinuousSpellCheckingEnabled": true]) { $1 })
    // The system would add a second Enter Full Screen command.
    UserDefaults.standard.register(defaults: ["NSFullScreenMenuItemEverywhere": false])
    NSWindow.allowsAutomaticWindowTabbing = false
    let menu = MainMenu.make(recentDocuments: recentMenu.menu)
    NSApp.mainMenu = menu
    Shortcuts.read(menu)
    ThemeModel.shared.current = Theme.chosen
    appliedOptions = EditorOptions.engine as NSDictionary
    Preferences.shared.onChange = { [weak self] in self?.scheduleSettings() }
    appearanceObserver = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
      Task { @MainActor in self?.scheduleSettings() }
    }
    // Before the system opens the files that the app was started with.
    if !Self.isRunningTests { restoreSession() }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    // Tests run in the background, where they can't catch what the user is typing.
    if Self.isRunningTests { NSApp.setActivationPolicy(.accessory) } else { NSApp.activate() }
  }

  func applicationDidResignActive(_ notification: Notification) { session?.schedule() }

  // MARK: Settings

  @objc func showSettings(_ sender: Any?) { SettingsWindow.show() }

  @objc func zoomIn(_ sender: Any?) { zoom(by: 0.125) }
  @objc func zoomOut(_ sender: Any?) { zoom(by: -0.125) }
  @objc func resetZoom(_ sender: Any?) { Preferences.shared["zoom"] = 1.0 }
  private func zoom(by step: Double) { Preferences.shared["zoom"] = min(max(EditorOptions.zoom + step, 0.5), 2) }

  /// Waits a little, because typing in a settings field changes it with every key.
  private func scheduleSettings() {
    pendingSettings?.cancel()
    pendingSettings = Task {
      do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
      await applySettings()
    }
  }

  func applySettings() async {
    ThemeModel.shared.current = Theme.chosen
    Shortcuts.apply()
    MainMenu.applySettings()
    windows.forEach { $0.settingsDidChange() }
    EditorBridge.settingsDidChange()
    let options = EditorOptions.engine
    let changes = options.filter { !($0.value as AnyObject).isEqual(appliedOptions[$0.key]) }
    appliedOptions = options as NSDictionary
    for tab in windows.flatMap(\.workspace.tabs) {
      if !changes.isEmpty { await tab.apply(changes) }
      tab.scheduleAutosave()
    }
  }

  // MARK: Session

  static var dataFolder: URL {
    URL.applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "Mark", directoryHint: .isDirectory)
  }

  private func restoreSession() {
    // `-sessionFile <path>` lets a test copy of the app leave the user's session alone.
    let file = UserDefaults.standard.string(forKey: "sessionFile").map { URL(filePath: $0) }
    let store = SessionStore(file: file ?? Self.dataFolder.appending(path: "Session.json"))
    do {
      for saved in try store.load()?.applying(EditorOptions.restoring).windows ?? [] {
        let controller = makeWindow()
        controller.restore(saved)
        controller.showWindow(nil)
      }
    } catch { Task { NSApp.presentError(error) } }
    let folderToOpen = Preferences.shared.string("defaultDirectoryToOpen")
    if EditorOptions.restoring.action == .folder, FileManager.default.fileExists(atPath: folderToOpen) {
      addWindow().addFolder(URL(filePath: folderToOpen))
    }
    session = SessionKeeper(store: store) { [weak self] in await self?.savedWindows(discarding: $0) ?? [] }
  }

  func savedWindows(discarding discarded: Set<UUID> = []) async -> [SavedWindow] {
    let order = NSApp.orderedWindows
    let positions = windows.map { controller in order.firstIndex { $0 === controller.window } ?? order.count }
    var saved: [SavedWindow] = []
    for (controller, _) in zip(windows, positions).sorted(by: { $0.1 > $1.1 }) { saved.append(await controller.saved(discarding: discarded)) }
    return saved
  }

  // MARK: Memory

  /// Documents that keep their editor besides the visible ones. Each editor takes about 140 MB.
  private static let awakeLimit = 3

  func scheduleSleep() {
    pendingSleep?.cancel()
    pendingSleep = Task {
      do { try await Task.sleep(for: .seconds(2)) } catch { return }
      await sleepUnusedDocuments()
    }
  }

  func sleepUnusedDocuments(keeping limit: Int = awakeLimit) async {
    func isVisible(_ tab: DocumentModel) -> Bool { windows.contains { $0.workspace.current === tab } }
    let hidden = windows.flatMap(\.workspace.tabs).filter { $0.isAwake && !isVisible($0) }.sorted { $0.lastShown > $1.lastShown }
    for tab in hidden.dropFirst(limit) { await tab.fallAsleep { isVisible(tab) } }
  }

  // MARK: Opening

  func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { !Self.isRunningTests && windows.isEmpty }

  func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
    newWindow(nil)
    return true
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    urls.filter(CommandLineInterface.isRequest).compactMap(CommandLineInterface.take).forEach(perform)
    open(urls.filter { !CommandLineInterface.isRequest($0) })
  }

  static var isRunningTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

  @objc func newWindow(_ sender: Any?) {
    let controller = addWindow()
    Task { do { try await controller.openEmptyTab() } catch { NSApp.presentError(error) } }
  }

  /// Used by the menu when no window is open; otherwise the window handles it.
  @objc func newTab(_ sender: Any?) { newWindow(sender) }
  @objc func openFolder(_ sender: Any?) { addWindow().addFolder(nil) }

  @objc func openDocument(_ sender: Any?) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = DocumentType.openable + [.folder]
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = true
    Task { if await panel.begin() == .OK { open(panel.urls) } }
  }

  private func perform(_ request: CommandLineInterface.Request) {
    if !request.files.isEmpty {
      open(request.files, newWindow: request.newWindow, readOnly: request.readOnly)
    } else if request.newWindow || windows.isEmpty {
      newWindow(nil)
    }
  }

  @objc func installCommandLineTool(_ sender: Any?) {
    let alert = NSAlert()
    do {
      let link = try CommandLineInterface.install()
      alert.messageText = String(localized: "The “mark” command is installed.")
      alert.informativeText = String(localized: "It is in \(link.deletingLastPathComponent().path). Try “mark --help” in Terminal.")
    } catch {
      alert.alertStyle = .warning
      alert.messageText = String(localized: "The command couldn’t be installed.")
      alert.informativeText = error.localizedDescription
    }
    alert.runModal()
  }

  @objc func openWebsite(_ item: NSMenuItem) { NSWorkspace.shared.open(URL(string: item.representedObject as! String)!) }

  func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    let menu = NSMenu()
    menu.addItem(withTitle: String(localized: "New Window"), action: #selector(newWindow(_:)), keyEquivalent: "")
    menu.addItem(withTitle: String(localized: "Open…"), action: #selector(openDocument(_:)), keyEquivalent: "")
    return menu
  }

  /// Opens files as tabs and folders in the sidebar of the front window.
  func open(_ urls: [URL], newWindow: Bool = false, readOnly: Bool = false) {
    guard !urls.isEmpty else { return }
    let front = newWindow ? addWindow() : windows.first { $0.window === NSApp.mainWindow } ?? windows.last ?? addWindow()
    front.window?.makeKeyAndOrderFront(nil)
    var files: [URL] = []
    var imports: [URL] = []
    for url in urls {
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
        if Preferences.shared.bool("openFolderInNewWindow"), !front.isUnused { addWindow().addFolder(url) } else { front.addFolder(url) }
      } else if Pandoc.canImport(url) {
        imports.append(url)
      } else if let owner = windows.first(where: { $0 !== front && $0.workspace.tab(for: url) != nil }) {
        owner.openFiles([url.standardizedFileURL], readOnly: readOnly)
        owner.window?.makeKeyAndOrderFront(nil)
      } else {
        if Preferences.shared.bool("openFilesInNewWindow"), !front.isUnused || !files.isEmpty {
          addWindow().openFiles([url.standardizedFileURL], readOnly: readOnly)
        } else {
          files.append(url.standardizedFileURL)
        }
      }
    }
    front.openFiles(files, readOnly: readOnly)
    if !imports.isEmpty { front.importFiles(imports) }
  }

  private func addWindow() -> WorkspaceWindowController {
    let controller = makeWindow()
    controller.showWindow(nil)
    return controller
  }

  func makeWindow() -> WorkspaceWindowController {
    let controller = WorkspaceWindowController(files: files)
    windows.append(controller)
    return controller
  }

  func windowDidClose(_ controller: WorkspaceWindowController) {
    windows.removeAll { $0 === controller }
    session?.schedule()
  }

  @objc func toggleSpelling(_ sender: Any?) {
    Preferences.shared["spellcheckerEnabled"] = !Preferences.shared.bool("spellcheckerEnabled")
  }

  @objc func toggleAutosave(_ sender: Any?) {
    Preferences.shared["autoSave"] = !EditorOptions.autosaves
  }

  // MARK: Quitting

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if windows.isEmpty { return .terminateNow }
    Task {
      var discarded: [UUID: Int] = [:]
      // Twice, because documents can change while another window's question is open.
      for controller in windows + windows {
        guard await controller.confirmClosing(controller.workspace.tabs, discarded: &discarded) else {
          sender.reply(toApplicationShouldTerminate: false)
          return
        }
      }
      await session?.end(discarding: Set(discarded.keys))
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}

extension AppDelegate: NSMenuItemValidation {
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    if item.action == #selector(toggleSpelling) {
      item.state = Preferences.shared.bool("spellcheckerEnabled") ? .on : .off
    } else if item.action == #selector(toggleAutosave) {
      item.state = EditorOptions.autosaves ? .on : .off
    }
    return true
  }
}

/// Filled each time it opens, because the system keeps the list.
final class RecentDocumentsMenu: NSObject, NSMenuDelegate {
  let menu = NSMenu(localized: "Open Recent")

  override init() {
    super.init()
    menu.delegate = self
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    let urls = NSDocumentController.shared.recentDocumentURLs
    for url in urls {
      let item = menu.addItem(withTitle: url.lastPathComponent, action: #selector(openRecent), keyEquivalent: "")
      item.target = self
      item.representedObject = url
      item.toolTip = url.path
      item.image = NSWorkspace.shared.icon(forFile: url.path)
      item.image?.size = NSSize(width: 16, height: 16)
    }
    if !urls.isEmpty { menu.addItem(.separator()) }
    let clear = menu.addItem(withTitle: String(localized: "Clear Menu"), action: #selector(NSDocumentController.clearRecentDocuments), keyEquivalent: "")
    clear.target = urls.isEmpty ? nil : NSDocumentController.shared
    clear.isEnabled = !urls.isEmpty
  }

  @objc private func openRecent(_ item: NSMenuItem) { AppDelegate.shared.open([item.representedObject as! URL]) }
}
