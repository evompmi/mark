import AppKit
import MarkTextCore
import Observation
import SwiftUI

final class DocumentWindowController: NSWindowController {
  let model: DocumentModel
  private var isClosing = false
  private static var cascadePoint = NSPoint.zero

  init(files: DocumentFileStore) {
    model = DocumentModel(files: files)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 760),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.contentViewController = NSHostingController(rootView: DocumentView(document: model))
    window.setContentSize(NSSize(width: 900, height: 760))
    window.contentMinSize = NSSize(width: 480, height: 320)
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.tabbingMode = .disallowed
    super.init(window: window)
    window.delegate = self
    window.center()
    Self.cascadePoint = window.cascadeTopLeft(from: Self.cascadePoint)
    model.bridge.webView.openDocuments = { AppDelegate.shared.open($0) }
    model.onOpenLink = { [weak self] in self?.open(link: $0) }
    trackTitle()
  }

  required init?(coder: NSCoder) { fatalError("Windows are created in code") }

  func focusEditor() { window?.makeFirstResponder(model.bridge.webView) }

  private func trackTitle() {
    withObservationTracking {
      window?.title = model.title
      window?.representedURL = model.url
      window?.isDocumentEdited = model.isEdited
    } onChange: { [weak self] in
      Task { @MainActor in self?.trackTitle() }
    }
  }

  // MARK: Saving

  /// Returns whether the document is now safely on disk.
  @discardableResult
  func save() async -> Bool { model.url == nil ? await saveAs() : await write(to: nil) }

  @discardableResult
  func saveAs() async -> Bool {
    guard let window else { return false }
    let panel = NSSavePanel()
    panel.allowedContentTypes = DocumentType.openable
    panel.allowsOtherFileTypes = true
    panel.isExtensionHidden = false
    panel.nameFieldStringValue = model.url?.lastPathComponent ?? "Untitled.md"
    panel.directoryURL = model.url?.deletingLastPathComponent()
    guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return false }
    // The save panel has already asked about replacing an existing file.
    guard await write(to: url, overwriting: true) else { return false }
    NSDocumentController.shared.noteNewRecentDocumentURL(url)
    return true
  }

  private func write(to url: URL?, overwriting: Bool = false) async -> Bool {
    do {
      try await model.save(to: url, overwriting: overwriting)
      return true
    } catch DocumentFileError.changedOnDisk {
      switch await ask(
        "“\(model.title)” was changed by another app.",
        "Saving replaces those changes with your version.", ["Save As…", "Replace", "Cancel"], destructive: 1)
      {
      case 0: return await saveAs()
      case 1: return await write(to: url, overwriting: true)
      default: return false
      }
    } catch let error as DocumentFileError {
      guard case .encodingLoss = error else { return await report(error) }
      guard await ask("This text can’t be saved as \(model.format.encoding.displayName).", error.localizedDescription, ["Save as UTF-8", "Cancel"]) == 0
      else { return false }
      model.format.encoding = .utf8
      return await write(to: url, overwriting: overwriting)
    } catch {
      return await report(error)
    }
  }

  private func report(_ error: any Error) async -> Bool {
    _ = await ask("“\(model.title)” couldn’t be saved.", error.localizedDescription, ["OK"])
    return false
  }

  /// Index of the chosen button.
  private func ask(_ title: String, _ detail: String, _ buttons: [String], destructive: Int? = nil) async -> Int {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = detail
    for (index, name) in buttons.enumerated() {
      let button = alert.addButton(withTitle: name)
      button.hasDestructiveAction = index == destructive
      if name == "Cancel" { button.keyEquivalent = "\u{1b}" }
    }
    guard let window else { return buttons.count - 1 }
    let response = await alert.beginSheetModal(for: window)
    return response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
  }

  /// Returns `false` when the user wants to keep the window open.
  func confirmClose() async -> Bool {
    // The last keystrokes may not have been reported yet.
    await model.refreshEditedState()
    guard model.isEdited else { return true }
    window?.makeKeyAndOrderFront(nil)
    switch await ask(
      "Do you want to save the changes you made to “\(model.title)”?",
      "Your changes will be lost if you don’t save them.", ["Save", "Cancel", "Don’t Save"], destructive: 2)
    {
    case 0: return await save()
    case 2: return true
    default: return false
    }
  }

  // MARK: Links

  private func open(link: String) {
    if let url = URL(string: link), let scheme = url.scheme?.lowercased(), scheme != "file" {
      if ["http", "https", "mailto"].contains(scheme) { NSWorkspace.shared.open(url) }
      return
    }
    let path = link.replacing(/^file:\/\//, with: "").prefix { $0 != "#" }
    guard !path.isEmpty, path.hasPrefix("/") || model.url != nil else { return }
    let file = URL(fileURLWithPath: path.removingPercentEncoding ?? String(path), relativeTo: model.url?.deletingLastPathComponent()).standardizedFileURL
    if DocumentType.isMarkdown(file) {
      AppDelegate.shared.open([file])
    } else {
      // Opening could run a program that a document points to, so only show it.
      NSWorkspace.shared.activateFileViewerSelecting([file])
    }
  }
}

extension DocumentWindowController: NSWindowDelegate {
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard !isClosing else { return false }
    isClosing = true
    Task {
      if await confirmClose() { sender.close() }
      isClosing = false
    }
    return false
  }

  func windowWillClose(_ notification: Notification) { AppDelegate.shared.windowDidClose(self) }
}

// MARK: - Menu actions

extension DocumentWindowController: NSMenuItemValidation {
  @objc func saveDocument(_ sender: Any?) { Task { await save() } }
  @objc func saveDocumentAs(_ sender: Any?) { Task { await saveAs() } }
  @objc func undo(_ sender: Any?) { model.bridge.undo() }
  @objc func redo(_ sender: Any?) { model.bridge.redo() }
  @objc func selectWholeDocument(_ sender: Any?) { model.bridge.selectAll() }
  @objc func applyFormat(_ sender: NSMenuItem) { model.bridge.format(sender.representedObject as! String) }
  @objc func applyParagraph(_ sender: NSMenuItem) { model.bridge.paragraph(sender.representedObject as! String) }
  @objc func runEditorCommand(_ sender: NSMenuItem) { model.bridge.run(sender.representedObject as! String) }

  // Commands would act on the document behind an open sheet.
  func validateMenuItem(_ item: NSMenuItem) -> Bool { window?.attachedSheet == nil }
}
