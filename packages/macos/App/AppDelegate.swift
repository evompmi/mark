import AppKit
import MarkTextCore

final class AppDelegate: NSObject, NSApplicationDelegate {
  static var shared: AppDelegate { NSApp.delegate as! AppDelegate }

  private let files = DocumentFileStore()
  private(set) var windows: [DocumentWindowController] = []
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
    newDocument(nil)
    return true
  }

  func application(_ application: NSApplication, open urls: [URL]) { open(urls) }

  private var isRunningTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

  @objc func newDocument(_ sender: Any?) {
    let controller = addWindow()
    Task {
      do {
        try await controller.model.startEmpty()
        controller.focusEditor()
      } catch { NSApp.presentError(error) }
    }
  }

  @objc func openDocument(_ sender: Any?) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = DocumentType.openable
    panel.allowsMultipleSelection = true
    Task { if await panel.begin() == .OK { open(panel.urls) } }
  }

  func open(_ urls: [URL]) { for url in urls { Task { await open(url.standardizedFileURL) } } }

  private func open(_ url: URL) async {
    if let existing = windows.first(where: { $0.model.url?.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() }) {
      existing.window?.makeKeyAndOrderFront(nil)
      return
    }
    // The document reads the file before it touches the window, so a failure leaves it usable.
    let blank = windows.first { $0.model.isBlank && $0.window?.isKeyWindow == true }
    let controller = blank ?? addWindow()
    do {
      try await controller.model.open(url)
      controller.focusEditor()
      NSDocumentController.shared.noteNewRecentDocumentURL(url)
    } catch {
      if blank == nil { controller.window?.close() }
      NSApp.presentError(error)
    }
  }

  private func addWindow() -> DocumentWindowController {
    let controller = DocumentWindowController(files: files)
    windows.append(controller)
    controller.showWindow(nil)
    return controller
  }

  func windowDidClose(_ controller: DocumentWindowController) { windows.removeAll { $0 === controller } }

  @objc func toggleSpelling(_ sender: Any?) {
    let isOn = !UserDefaults.standard.bool(forKey: EditorOptions.spellingKey)
    UserDefaults.standard.set(isOn, forKey: EditorOptions.spellingKey)
    windows.forEach { $0.model.bridge.setOptions(["spellcheckEnabled": isOn]) }
  }

  // MARK: Quitting

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if windows.isEmpty { return .terminateNow }
    Task {
      for controller in windows {
        guard await controller.confirmClose() else {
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
