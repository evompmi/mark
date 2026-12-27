import AppKit

/// The menu bar. Shortcuts follow MarkText's macOS defaults (`keybindingsDarwin.ts`).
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
    return bar
  }

  private static var applicationMenu: NSMenu {
    let name = ProcessInfo.processInfo.processName
    let menu = NSMenu(title: name)
    menu.add("About \(name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
    menu.addItem(.separator())
    menu.add("Settings…", #selector(AppDelegate.showSettings(_:)), ",")
    menu.addItem(.separator())
    let services = NSMenu(title: "Services")
    menu.add(services)
    NSApp.servicesMenu = services
    menu.addItem(.separator())
    menu.add("Hide \(name)", #selector(NSApplication.hide(_:)), "h")
    menu.add("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
    menu.add("Show All", #selector(NSApplication.unhideAllApplications(_:)))
    menu.addItem(.separator())
    menu.add("Quit \(name)", #selector(NSApplication.terminate(_:)), "q")
    return menu
  }

  private static func fileMenu(_ recentDocuments: NSMenu) -> NSMenu {
    let menu = NSMenu(title: "File")
    menu.add("New Tab", #selector(WorkspaceWindowController.newTab(_:)), "t")
    menu.add("New Window", #selector(AppDelegate.newWindow(_:)), "n")
    menu.addItem(.separator())
    menu.add("Open…", #selector(AppDelegate.openDocument(_:)), "o")
    menu.add("Open Folder…", #selector(WorkspaceWindowController.openFolder(_:)), "o", [.command, .shift])
    menu.add("Quick Open…", #selector(WorkspaceWindowController.quickOpen(_:)), "p")
    menu.add("Quick Open Recent…", #selector(WorkspaceWindowController.quickOpenRecent(_:)), "r", .control)
    menu.add(recentDocuments)
    menu.addItem(.separator())
    menu.add("Close Tab", #selector(WorkspaceWindowController.closeTab(_:)), "w")
    menu.add("Close Window", #selector(NSWindow.performClose(_:)), "w", [.command, .shift])
    menu.addItem(.separator())
    menu.add("Save", #selector(WorkspaceWindowController.saveDocument(_:)), "s")
    menu.add("Save As…", #selector(WorkspaceWindowController.saveDocumentAs(_:)), "s", [.command, .shift])
    menu.add("Auto Save", #selector(AppDelegate.toggleAutosave(_:)))
    menu.add("Rename…", #selector(WorkspaceWindowController.renameDocument(_:)))
    return menu
  }

  private static var editMenu: NSMenu {
    let menu = NSMenu(title: "Edit")
    let command = #selector(WorkspaceWindowController.runEditorCommand(_:))
    menu.add("Undo", #selector(WorkspaceWindowController.undo(_:)), "z")
    menu.add("Redo", #selector(WorkspaceWindowController.redo(_:)), "z", [.command, .shift])
    menu.addItem(.separator())
    menu.add("Cut", #selector(NSText.cut(_:)), "x")
    menu.add("Copy", #selector(NSText.copy(_:)), "c")
    menu.add("Paste", #selector(NSText.paste(_:)), "v")
    menu.addItem(.separator())
    menu.add("Copy as Rich Text", command, "c", [.command, .shift], value: "copyAsRich")
    menu.add("Copy as HTML", command, value: "copyAsHtml")
    menu.add("Paste as Plain Text", command, "v", [.command, .shift], value: "pasteAsPlainText")
    menu.addItem(.separator())
    menu.add("Select All", #selector(WorkspaceWindowController.selectWholeDocument(_:)), "a")
    menu.addItem(.separator())
    menu.add("Duplicate Paragraph", command, "e", [.command, .shift], value: "duplicate")
    menu.add("Insert Paragraph", command, "n", [.command, .shift], value: "insertParagraph")
    menu.add("Delete Paragraph", command, "d", [.command, .shift], value: "deleteParagraph")
    menu.addItem(.separator())
    let find = NSMenu(title: "Find")
    find.add("Find…", #selector(WorkspaceWindowController.showFind(_:)), "f")
    find.add("Find and Replace…", #selector(WorkspaceWindowController.showReplace(_:)), "f", [.command, .option])
    find.add("Find Next", #selector(WorkspaceWindowController.findNext(_:)), "g")
    find.add("Find Previous", #selector(WorkspaceWindowController.findPrevious(_:)), "g", [.command, .shift])
    find.addItem(.separator())
    find.add("Find in Folders…", #selector(WorkspaceWindowController.findInFolder(_:)), "f", [.command, .shift])
    menu.add(find)
    menu.add("Check Spelling While Typing", #selector(AppDelegate.toggleSpelling(_:)))
    return menu
  }

  private static var paragraphMenu: NSMenu {
    let menu = NSMenu(title: "Paragraph")
    func add(_ title: String, _ type: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) {
      menu.add(title, #selector(WorkspaceWindowController.applyParagraph(_:)), key, modifiers, value: type)
    }
    for level in 1...6 { add("Heading \(level)", "heading \(level)", "\(level)") }
    menu.addItem(.separator())
    add("Promote Heading", "upgrade heading", "=")
    add("Demote Heading", "degrade heading", "-")
    menu.addItem(.separator())
    add("Table", "table", "t", [.command, .shift])
    add("Code Block", "pre", "c", [.command, .option])
    add("Quote", "blockquote", "q", [.command, .option])
    add("Math Block", "mathblock", "m", [.command, .option])
    add("HTML Block", "html", "j", [.command, .option])
    menu.addItem(.separator())
    add("Ordered List", "ol-order", "o", [.command, .option])
    add("Bulleted List", "ul-bullet", "u", [.command, .option])
    add("Task List", "ul-task", "x", [.command, .option])
    add("Loose List Item", "loose-list-item", "l", [.command, .option])
    menu.addItem(.separator())
    add("Paragraph", "paragraph", "0")
    add("Horizontal Line", "hr", "-", [.command, .option])
    add("Front Matter", "front-matter", "y", [.command, .option])
    return menu
  }

  private static var formatMenu: NSMenu {
    let menu = NSMenu(title: "Format")
    func add(_ title: String, _ type: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) {
      menu.add(title, #selector(WorkspaceWindowController.applyFormat(_:)), key, modifiers, value: type)
    }
    add("Bold", "strong", "b")
    add("Italic", "em", "i")
    add("Underline", "u", "u")
    menu.addItem(.separator())
    add("Superscript", "sup")
    add("Subscript", "sub")
    add("Highlight", "mark", "h", [.command, .shift])
    menu.addItem(.separator())
    add("Inline Code", "inline_code", "c", [.command, .control])
    add("Inline Math", "inline_math", "m", [.command, .shift])
    menu.addItem(.separator())
    add("Strikethrough", "del", "d")
    add("Link", "link", "l")
    add("Image", "image", "i", [.command, .shift])
    menu.addItem(.separator())
    add("Clear Formatting", "clear", "r", [.command, .shift])
    return menu
  }

  private static var viewMenu: NSMenu {
    let menu = NSMenu(title: "View")
    menu.add("Reading Mode", #selector(WorkspaceWindowController.toggleReadingMode(_:)), "r", [.command, .control])
    menu.add("Focus Mode", #selector(WorkspaceWindowController.toggleFocusMode(_:)), "j", [.command, .shift])
    menu.add("Typewriter Mode", #selector(WorkspaceWindowController.toggleTypewriterMode(_:)), "t", [.command, .option])
    menu.addItem(.separator())
    menu.add("Show Sidebar", #selector(WorkspaceWindowController.toggleSidebarPane(_:)), "j")
    menu.add("Show Outline", #selector(WorkspaceWindowController.toggleOutline(_:)), "k")
    menu.add("Hide Tab Bar", #selector(WorkspaceWindowController.toggleTabBar(_:)), "b", [.command, .option])
    menu.addItem(.separator())
    // Without shortcuts, because the usual ones change the heading level.
    menu.add("Zoom In", #selector(AppDelegate.zoomIn(_:)))
    menu.add("Zoom Out", #selector(AppDelegate.zoomOut(_:)))
    menu.add("Actual Size", #selector(AppDelegate.resetZoom(_:)))
    menu.addItem(.separator())
    menu.add("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
    return menu
  }

  private static var windowMenu: NSMenu {
    let menu = NSMenu(title: "Window")
    menu.add("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
    menu.add("Zoom", #selector(NSWindow.performZoom(_:)))
    menu.addItem(.separator())
    let next = #selector(WorkspaceWindowController.selectNextTab(_:))
    let previous = #selector(WorkspaceWindowController.selectPreviousTab(_:))
    menu.add("Show Next Tab", next, "\t", .control)
    menu.add("Show Previous Tab", previous, "\u{19}", [.control, .shift])
    // MarkText has a second pair of shortcuts, and a menu item can only have one.
    menu.add("Show Next Tab", next, "\u{F72D}", hidden: true)
    menu.add("Show Previous Tab", previous, "\u{F72C}", hidden: true)
    let tabs = NSMenu(title: "Show Tab")
    for number in 1...10 {
      tabs.add("Tab \(number)", #selector(WorkspaceWindowController.selectTab(_:)), "\(number % 10)", .control)
      tabs.items.last?.tag = number - 1
    }
    menu.add(tabs)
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
    _ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, value: String? = nil,
    hidden: Bool = false
  ) {
    let item = addItem(withTitle: title, action: action, keyEquivalent: key)
    item.keyEquivalentModifierMask = modifiers
    item.representedObject = value
    item.isHidden = hidden
    item.allowsKeyEquivalentWhenHidden = hidden
  }
}
