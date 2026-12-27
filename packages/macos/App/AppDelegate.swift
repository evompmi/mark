import AppKit
import MarkTextCore

final class AppDelegate: NSObject, NSApplicationDelegate {
  static var shared: AppDelegate { NSApp.delegate as! AppDelegate }

  private let files = DocumentFileStore()
  private(set) var windows: [WorkspaceWindowController] = []
  private let recentMenu = RecentDocumentsMenu()

  func applicationWillFinishLaunching(_ notification: Notification) {
    UserDefaults.standard.register(defaults: ["WebContinuousSpellCheckingEnabled": true, EditorOptions.spellingKey: false])
    NSWindow.allowsAutomaticWindowTabbing = false
    NSApp.mainMenu = MainMenu.make(recentDocuments: recentMenu.menu)
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    // Tests run in the background, where they can't catch what the user is typing.
    if isRunningTests { NSApp.setActivationPolicy(.accessory) } else { NSApp.activate() }
  }

  // MARK: Opening

  func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { !isRunningTests }

  func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
    newWindow(nil)
    return true
  }

  func application(_ application: NSApplication, open urls: [URL]) { open(urls) }

  private var isRunningTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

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

  /// Opens files as tabs and folders in the sidebar of the front window.
  func open(_ urls: [URL]) {
    guard !urls.isEmpty else { return }
    let front = windows.first { $0.window === NSApp.mainWindow } ?? windows.last ?? addWindow()
    front.window?.makeKeyAndOrderFront(nil)
    var files: [URL] = []
    for url in urls {
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
        front.addFolder(url)
      } else if let owner = windows.first(where: { $0 !== front && $0.workspace.tab(for: url) != nil }) {
        owner.openFile(url, asPreview: false)
      } else {
        files.append(url.standardizedFileURL)
      }
    }
    front.openFiles(files)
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

  func windowDidClose(_ controller: WorkspaceWindowController) { windows.removeAll { $0 === controller } }

  @objc func toggleSpelling(_ sender: Any?) {
    let isOn = !UserDefaults.standard.bool(forKey: EditorOptions.spellingKey)
    UserDefaults.standard.set(isOn, forKey: EditorOptions.spellingKey)
    windows.flatMap(\.workspace.tabs).forEach { $0.bridge.setOptions(["spellcheckEnabled": isOn]) }
  }

  // MARK: Quitting

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if windows.isEmpty { return .terminateNow }
    Task {
      for controller in windows {
        guard await controller.confirmClosing(controller.workspace.tabs) else {
          sender.reply(toApplicationShouldTerminate: false)
          return
        }
      }
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}

extension AppDelegate: NSMenuItemValidation {
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    if item.action == #selector(toggleSpelling) {
      item.state = UserDefaults.standard.bool(forKey: EditorOptions.spellingKey) ? .on : .off
    }
    return true
  }
}

/// Filled each time it opens, because the system keeps the list.
final class RecentDocumentsMenu: NSObject, NSMenuDelegate {
  let menu = NSMenu(title: "Open Recent")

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
    let clear = menu.addItem(withTitle: "Clear Menu", action: #selector(NSDocumentController.clearRecentDocuments), keyEquivalent: "")
    clear.target = urls.isEmpty ? nil : NSDocumentController.shared
    clear.isEnabled = !urls.isEmpty
  }

  @objc private func openRecent(_ item: NSMenuItem) { AppDelegate.shared.open([item.representedObject as! URL]) }
}
