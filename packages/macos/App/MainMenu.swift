import AppKit
import MarkTextCore

/// The menu bar. Commands have MarkText's names (`common/commands/constants.ts`), and its shortcuts
/// for macOS (`keybindingsDarwin.ts`) unless the user chose others.
enum MainMenu {
  static func make(recentDocuments: NSMenu) -> NSMenu {
    let bar = NSMenu()
    bar.add(applicationMenu)
    bar.add(fileMenu(recentDocuments))
    bar.add(editMenu)
    bar.add(paragraphMenu)
    bar.add(formatMenu)
    bar.add(viewMenu)
    let window = windowMenu
    bar.add(window)
    NSApp.windowsMenu = window
    let help = helpMenu
    bar.add(help)
    NSApp.helpMenu = help
    return bar
  }

  private static var applicationMenu: NSMenu {
    let name = ProcessInfo.processInfo.processName
    let menu = NSMenu(title: name)
    menu.add("", "About \(name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
    menu.addItem(.separator())
    menu.add("file.preferences", "Settings…", #selector(AppDelegate.showSettings(_:)), ",")
    menu.add("", "Install Command Line Tool…", #selector(AppDelegate.installCommandLineTool(_:)))
    menu.addItem(.separator())
    let services = NSMenu(localized: "Services")
    menu.add(services)
    NSApp.servicesMenu = services
    menu.addItem(.separator())
    menu.add("mt.hide", "Hide \(name)", #selector(NSApplication.hide(_:)), "h")
    menu.add("mt.hide-others", "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
    menu.add("", "Show All", #selector(NSApplication.unhideAllApplications(_:)))
    menu.addItem(.separator())
    menu.add("file.quit", "Quit \(name)", #selector(NSApplication.terminate(_:)), "q")
    return menu
  }

  private static func fileMenu(_ recentDocuments: NSMenu) -> NSMenu {
    let menu = NSMenu(localized: "File")
    menu.add("file.new-tab", "New Tab", #selector(WorkspaceWindowController.newTab(_:)), "t")
    menu.add("file.new-window", "New Window", #selector(AppDelegate.newWindow(_:)), "n")
    menu.addItem(.separator())
    menu.add("file.open-file", "Open…", #selector(AppDelegate.openDocument(_:)), "o")
    menu.add("file.open-folder", "Open Folder…", #selector(WorkspaceWindowController.openFolder(_:)), "o", [.command, .shift])
    menu.add("file.add-folder", "Add Folder…", #selector(WorkspaceWindowController.addFolderToSidebar(_:)))
    menu.add("file.quick-open", "Quick Open…", #selector(WorkspaceWindowController.quickOpen(_:)), "p")
    menu.add("file.quick-open-recent", "Quick Open Recent…", #selector(WorkspaceWindowController.quickOpenRecent(_:)), "r", .control)
    menu.add(recentDocuments)
    menu.addItem(.separator())
    menu.add("file.close-tab", "Close Tab", #selector(WorkspaceWindowController.closeTab(_:)), "w")
    menu.add("file.close-window", "Close Window", #selector(NSWindow.performClose(_:)), "w", [.command, .shift])
    menu.addItem(.separator())
    menu.add("file.save", "Save", #selector(WorkspaceWindowController.saveDocument(_:)), "s")
    menu.add("file.save-as", "Save As…", #selector(WorkspaceWindowController.saveDocumentAs(_:)), "s", [.command, .shift])
    menu.add("file.toggle-auto-save", "Auto Save", #selector(AppDelegate.toggleAutosave(_:)))
    menu.add("file.reveal-in-sidebar", "Show in Sidebar", #selector(WorkspaceWindowController.revealCurrentTab(_:)))
    menu.add("file.move-file", "Move To…", #selector(WorkspaceWindowController.moveDocument(_:)))
    menu.add("file.rename-file", "Rename…", #selector(WorkspaceWindowController.renameDocument(_:)))
    menu.addItem(.separator())
    menu.add("file.import-file", "Import…", #selector(WorkspaceWindowController.importDocument(_:)))
    let export = NSMenu(localized: "Export")
    export.add("file.export-file-html", "HTML…", #selector(WorkspaceWindowController.exportHTML(_:)))
    export.add("file.export-file.pdf", "PDF…", #selector(WorkspaceWindowController.exportPDF(_:)), "e", [.control, .option])
    menu.add(export)
    let convert = NSMenu(localized: "Convert with Pandoc")
    for format in Pandoc.formats {
      convert.add("", "\(format.name) (.\(format.fileExtension))…", #selector(WorkspaceWindowController.convertWithPandoc(_:)), value: format.id)
    }
    menu.add(convert)
    convertItem = menu.items.last
    applySettings()
    menu.add("file.print", "Print…", #selector(WorkspaceWindowController.printDocument(_:)))
    return menu
  }

  private static var convertItem: NSMenuItem?

  static func applySettings() { convertItem?.isHidden = !Preferences.shared.bool("showPandocConvert") }

  private static var editMenu: NSMenu {
    let menu = NSMenu(localized: "Edit")
    let command = #selector(WorkspaceWindowController.runEditorCommand(_:))
    menu.add("edit.undo", "Undo", #selector(WorkspaceWindowController.undo(_:)), "z")
    menu.add("edit.redo", "Redo", #selector(WorkspaceWindowController.redo(_:)), "z", [.command, .shift])
    menu.addItem(.separator())
    menu.add("edit.cut", "Cut", #selector(NSText.cut(_:)), "x")
    menu.add("edit.copy", "Copy", #selector(NSText.copy(_:)), "c")
    menu.add("edit.paste", "Paste", #selector(NSText.paste(_:)), "v")
    menu.addItem(.separator())
    menu.add("edit.copy-as-rich", "Copy as Rich Text", command, "c", [.command, .shift], value: "copyAsRich")
    menu.add("edit.copy-as-html", "Copy as HTML", command, value: "copyAsHtml")
    menu.add("edit.paste-as-plaintext", "Paste as Plain Text", command, "v", [.command, .shift], value: "pasteAsPlainText")
    menu.addItem(.separator())
    menu.add("edit.select-all", "Select All", #selector(WorkspaceWindowController.selectWholeDocument(_:)), "a")
    menu.addItem(.separator())
    menu.add("edit.duplicate", "Duplicate Paragraph", command, "e", [.command, .shift], value: "duplicate")
    menu.add("edit.create-paragraph", "Insert Paragraph", command, "n", [.command, .shift], value: "insertParagraph")
    menu.add("edit.delete-paragraph", "Delete Paragraph", command, "d", [.command, .shift], value: "deleteParagraph")
    menu.addItem(.separator())
    let find = NSMenu(localized: "Find")
    find.add("edit.find", "Find…", #selector(WorkspaceWindowController.showFind(_:)), "f")
    find.add("edit.replace", "Find and Replace…", #selector(WorkspaceWindowController.showReplace(_:)), "f", [.command, .option])
    find.add("edit.find-next", "Find Next", #selector(WorkspaceWindowController.findNext(_:)), "g")
    find.add("edit.find-previous", "Find Previous", #selector(WorkspaceWindowController.findPrevious(_:)), "g", [.command, .shift])
    find.addItem(.separator())
    find.add("edit.find-in-folder", "Find in Folders…", #selector(WorkspaceWindowController.findInFolder(_:)), "f", [.command, .shift])
    menu.add(find)
    let endings = NSMenu(localized: "Line Endings")
    for ending in [LineEnding.lf, .crlf] {
      endings.add("", ending == .lf ? "LF (macOS and Linux)" : "CRLF (Windows)", #selector(WorkspaceWindowController.setLineEnding(_:)), value: ending.rawValue)
    }
    menu.add(endings)
    menu.add("edit.screenshot", "Insert Screenshot…", #selector(WorkspaceWindowController.takeScreenshot(_:)), "a", [.command, .option])
    menu.add("edit.toggle-spelling", "Check Spelling While Typing", #selector(AppDelegate.toggleSpelling(_:)))
    return menu
  }

  private static var paragraphMenu: NSMenu {
    let menu = NSMenu(localized: "Paragraph")
    func add(_ id: String, _ title: String.LocalizationValue, _ type: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) {
      menu.add(id, title, #selector(WorkspaceWindowController.applyParagraph(_:)), key, modifiers, value: type)
    }
    for level in 1...6 { add("paragraph.heading-\(level)", "Heading \(level)", "heading \(level)", "\(level)") }
    menu.addItem(.separator())
    add("paragraph.upgrade-heading", "Promote Heading", "upgrade heading", "=")
    add("paragraph.degrade-heading", "Demote Heading", "degrade heading", "-")
    menu.addItem(.separator())
    add("paragraph.table", "Table", "table", "t", [.command, .shift])
    add("paragraph.code-fence", "Code Block", "pre", "c", [.command, .option])
    add("paragraph.quote-block", "Quote", "blockquote", "q", [.command, .option])
    add("paragraph.math-formula", "Math Block", "mathblock", "m", [.command, .option])
    add("paragraph.html-block", "HTML Block", "html", "j", [.command, .option])
    menu.addItem(.separator())
    add("paragraph.order-list", "Ordered List", "ol-order", "o", [.command, .option])
    add("paragraph.bullet-list", "Bulleted List", "ul-bullet", "u", [.command, .option])
    add("paragraph.task-list", "Task List", "ul-task", "x", [.command, .option])
    add("paragraph.loose-list-item", "Loose List Item", "loose-list-item", "l", [.command, .option])
    menu.addItem(.separator())
    add("paragraph.paragraph", "Paragraph", "paragraph", "0")
    add("paragraph.horizontal-line", "Horizontal Line", "hr", "-", [.command, .option])
    add("paragraph.front-matter", "Front Matter", "front-matter", "y", [.command, .option])
    return menu
  }

  private static var formatMenu: NSMenu {
    let menu = NSMenu(localized: "Format")
    func add(_ id: String, _ title: String.LocalizationValue, _ type: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) {
      menu.add(id, title, #selector(WorkspaceWindowController.applyFormat(_:)), key, modifiers, value: type)
    }
    add("format.strong", "Bold", "strong", "b")
    add("format.emphasis", "Italic", "em", "i")
    add("format.underline", "Underline", "u", "u")
    menu.addItem(.separator())
    add("format.superscript", "Superscript", "sup")
    add("format.subscript", "Subscript", "sub")
    add("format.highlight", "Highlight", "mark", "h", [.command, .shift])
    menu.addItem(.separator())
    add("format.inline-code", "Inline Code", "inline_code", "c", [.command, .control])
    add("format.inline-math", "Inline Math", "inline_math", "m", [.command, .shift])
    menu.addItem(.separator())
    add("format.strike", "Strikethrough", "del", "d")
    add("format.hyperlink", "Link", "link", "l")
    add("format.image", "Image", "image", "i", [.command, .shift])
    menu.addItem(.separator())
    add("format.clear-format", "Clear Formatting", "clear", "r", [.command, .shift])
    return menu
  }

  private static var viewMenu: NSMenu {
    let menu = NSMenu(localized: "View")
    menu.add("view.command-palette", "Command Palette…", #selector(WorkspaceWindowController.showCommandPalette(_:)), "p", [.command, .shift])
    menu.addItem(.separator())
    menu.add("view.read-only-mode", "Reading Mode", #selector(WorkspaceWindowController.toggleReadingMode(_:)), "r", [.command, .control])
    menu.add("view.source-code-mode", "Source Code Mode", #selector(WorkspaceWindowController.toggleSourceMode(_:)), "s", [.command, .option])
    menu.add("view.focus-mode", "Focus Mode", #selector(WorkspaceWindowController.toggleFocusMode(_:)), "j", [.command, .shift])
    menu.add("view.typewriter-mode", "Typewriter Mode", #selector(WorkspaceWindowController.toggleTypewriterMode(_:)), "t", [.command, .option])
    menu.addItem(.separator())
    menu.add("view.toggle-sidebar", "Show Sidebar", #selector(WorkspaceWindowController.toggleSidebarPane(_:)), "j")
    menu.add("view.toggle-toc", "Show Outline", #selector(WorkspaceWindowController.toggleOutline(_:)), "k")
    menu.add("view.outline-expand-all", "Expand Outline", #selector(WorkspaceWindowController.expandOutline(_:)))
    menu.add("view.outline-collapse-all", "Collapse Outline", #selector(WorkspaceWindowController.collapseOutline(_:)))
    menu.add("view.toggle-tabbar", "Hide Tab Bar", #selector(WorkspaceWindowController.toggleTabBar(_:)), "b", [.command, .option])
    menu.addItem(.separator())
    // Without shortcuts, because the usual ones change the heading level.
    menu.add("window.zoomIn", "Zoom In", #selector(AppDelegate.zoomIn(_:)))
    menu.add("window.zoomOut", "Zoom Out", #selector(AppDelegate.zoomOut(_:)))
    menu.add("window.resetZoom", "Actual Size", #selector(AppDelegate.resetZoom(_:)))
    menu.addItem(.separator())
    menu.add("view.reload-images", "Reload Images", #selector(WorkspaceWindowController.reloadImages(_:)), "r")
    menu.addItem(.separator())
    menu.add("window.toggle-full-screen", "Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
    return menu
  }

  private static var windowMenu: NSMenu {
    let menu = NSMenu(localized: "Window")
    menu.add("window.minimize", "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
    menu.add("window.zoom", "Zoom", #selector(NSWindow.performZoom(_:)))
    menu.add("window.toggle-always-on-top", "Always on Top", #selector(WorkspaceWindowController.toggleAlwaysOnTop(_:)))
    menu.add("", "Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))
    menu.addItem(.separator())
    let next = #selector(WorkspaceWindowController.selectNextTab(_:))
    let previous = #selector(WorkspaceWindowController.selectPreviousTab(_:))
    menu.add("tabs.cycleForward", "Show Next Tab", next, "\t", .control)
    menu.add("tabs.cycleBackward", "Show Previous Tab", previous, "\u{19}", [.control, .shift])
    // MarkText has a second pair of shortcuts, and a menu item can only have one.
    menu.add("tabs.switchToRight", "Show Next Tab", next, "\u{F72D}", hidden: true)
    menu.add("tabs.switchToLeft", "Show Previous Tab", previous, "\u{F72C}", hidden: true)
    let tabs = NSMenu(localized: "Show Tab")
    let ordinals = ["First", "Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh", "Eighth", "Ninth", "Tenth"]
    for (number, ordinal) in zip(1..., ordinals) {
      tabs.add("tabs.switchTo\(ordinal)", "Tab \(number)", #selector(WorkspaceWindowController.selectTab(_:)), "\(number % 10)", .control)
      tabs.items.last?.tag = number - 1
    }
    menu.add(tabs)
    return menu
  }
}

extension MainMenu {
  private static var helpMenu: NSMenu {
    let menu = NSMenu(localized: "Help")
    let open = #selector(AppDelegate.openWebsite(_:))
    menu.add("", "Markdown Reference", open, value: "https://marktext.me/docs/markdown-syntax")
    menu.addItem(.separator())
    menu.add("", "Changelog", open, value: "https://github.com/marktext/marktext/releases")
    menu.add("", "Ask a Question", open, value: "https://github.com/marktext/marktext/discussions")
    menu.add("", "Report a Bug", open, value: "https://github.com/marktext/marktext/issues")
    menu.add("", "Follow Us", open, value: "https://twitter.com/marktextapp")
    menu.add("", "Support MarkText", open, value: "https://github.com/sponsors/marktext")
    menu.addItem(.separator())
    menu.add("", "View Source", open, value: "https://github.com/marktext/marktext")
    menu.add("", "License", open, value: "https://github.com/marktext/marktext/blob/develop/LICENSE")
    return menu
  }
}

extension NSMenu {
  fileprivate func add(_ submenu: NSMenu) {
    let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
    item.submenu = submenu
    addItem(item)
  }

  fileprivate func add(
    _ id: String, _ title: String.LocalizationValue, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, value: String? = nil,
    hidden: Bool = false
  ) {
    let item = addItem(withTitle: String(localized: title), action: action, keyEquivalent: key)
    item.keyEquivalentModifierMask = modifiers
    item.representedObject = value
    // An empty name leaves the command out of the palette and the shortcut settings.
    item.identifier = id.isEmpty ? nil : NSUserInterfaceItemIdentifier(id)
    item.isHidden = hidden
    item.allowsKeyEquivalentWhenHidden = hidden
  }
}
