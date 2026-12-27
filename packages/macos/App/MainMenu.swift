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
    menu.add("New", #selector(AppDelegate.newDocument(_:)), "n")
    menu.add("Open…", #selector(AppDelegate.openDocument(_:)), "o")
    menu.add(recentDocuments)
    menu.addItem(.separator())
    menu.add("Close", #selector(NSWindow.performClose(_:)), "w")
    menu.add("Save", #selector(DocumentWindowController.saveDocument(_:)), "s")
    menu.add("Save As…", #selector(DocumentWindowController.saveDocumentAs(_:)), "s", [.command, .shift])
    return menu
  }

  private static var editMenu: NSMenu {
    let menu = NSMenu(title: "Edit")
    let command = #selector(DocumentWindowController.runEditorCommand(_:))
    menu.add("Undo", #selector(DocumentWindowController.undo(_:)), "z")
    menu.add("Redo", #selector(DocumentWindowController.redo(_:)), "z", [.command, .shift])
    menu.addItem(.separator())
    menu.add("Cut", #selector(NSText.cut(_:)), "x")
    menu.add("Copy", #selector(NSText.copy(_:)), "c")
    menu.add("Paste", #selector(NSText.paste(_:)), "v")
    menu.addItem(.separator())
    menu.add("Copy as Rich Text", command, "c", [.command, .shift], value: "copyAsRich")
    menu.add("Copy as HTML", command, value: "copyAsHtml")
    menu.add("Paste as Plain Text", command, "v", [.command, .shift], value: "pasteAsPlainText")
    menu.addItem(.separator())
    menu.add("Select All", #selector(DocumentWindowController.selectWholeDocument(_:)), "a")
    menu.addItem(.separator())
    menu.add("Duplicate Paragraph", command, "e", [.command, .shift], value: "duplicate")
    menu.add("Insert Paragraph", command, "n", [.command, .shift], value: "insertParagraph")
    menu.add("Delete Paragraph", command, "d", [.command, .shift], value: "deleteParagraph")
    menu.addItem(.separator())
    menu.add("Check Spelling While Typing", #selector(AppDelegate.toggleSpelling(_:)))
    return menu
  }

  private static var paragraphMenu: NSMenu {
    let menu = NSMenu(title: "Paragraph")
    func add(_ title: String, _ type: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) {
      menu.add(title, #selector(DocumentWindowController.applyParagraph(_:)), key, modifiers, value: type)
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
      menu.add(title, #selector(DocumentWindowController.applyFormat(_:)), key, modifiers, value: type)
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

  private static var windowMenu: NSMenu {
    let menu = NSMenu(title: "Window")
    menu.add("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
    menu.add("Zoom", #selector(NSWindow.performZoom(_:)))
    menu.addItem(.separator())
    menu.add("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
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
    _ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, value: String? = nil
  ) {
    let item = addItem(withTitle: title, action: action, keyEquivalent: key)
    item.keyEquivalentModifierMask = modifiers
    item.representedObject = value
  }
}
