import AppKit
import MarkTextCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct ExportError: LocalizedError {
  let errorDescription: String?
}

extension WorkspaceWindowController {
  @objc func exportHTML(_ sender: Any?) { showExportSheet(.html) }
  @objc func exportPDF(_ sender: Any?) { showExportSheet(.pdf) }
  @objc func printDocument(_ sender: Any?) { showExportSheet(.print) }

  private func showExportSheet(_ kind: ExportKind) {
    guard let tab = workspace.current, let content = window?.contentViewController else { return }
    var sheet: NSViewController?
    let view = ExportSheet(kind: kind) { [weak self] options in
      if let sheet { content.dismiss(sheet) }
      sheet = nil
      guard let self, let options else { return }
      Task { await self.finish(tab, kind, options) }
    }
    let controller = NSHostingController(rootView: view)
    sheet = controller
    content.presentAsSheet(controller)
  }

  private func finish(_ tab: DocumentModel, _ kind: ExportKind, _ options: ExportOptions) async {
    do {
      if kind == .print { return try await print(tab, options) }
      guard let file = await chooseExportFile(for: tab, kind == .pdf ? .pdf : .html) else { return }
      try await export(tab, kind, options, to: file)
    } catch {
      _ = await ask(kind == .print ? "“\(tab.title)” couldn’t be printed." : "“\(tab.title)” couldn’t be exported.", error.localizedDescription, ["OK"])
    }
  }

  func chooseExportFile(for tab: DocumentModel, _ type: UTType?) async -> URL? {
    guard let window else { return nil }
    let panel = NSSavePanel()
    if let type { panel.allowedContentTypes = [type] }
    panel.isExtensionHidden = false
    panel.nameFieldStringValue = tab.exportName
    panel.directoryURL = tab.url?.deletingLastPathComponent()
    return await panel.beginSheetModal(for: window) == .OK ? panel.url : nil
  }

  /// An export must never replace a document that is being edited.
  func checkExportFile(_ file: URL) throws {
    let path = file.canonicalPath
    guard !AppDelegate.shared.windows.flatMap(\.workspace.tabs).contains(where: { $0.url?.canonicalPath == path }) else {
      throw ExportError(errorDescription: String(localized: "“\(file.lastPathComponent)” is open as a document. Choose another name."))
    }
  }

  func export(_ tab: DocumentModel, _ kind: ExportKind, _ options: ExportOptions, to file: URL) async throws {
    try checkExportFile(file)
    let html = try await tab.exportedHTML(kind, options)
    let data = kind == .pdf ? try await PDFRenderer.render(html, title: tab.exportName, layout: options.layout()) : Data(html.utf8)
    try data.write(to: file, options: .atomic)
    tab.inform(Notice(text: String(localized: "Exported “\(file.lastPathComponent)”."), action: .reveal(file)))
  }

  // MARK: Printing

  private func print(_ tab: DocumentModel, _ options: ExportOptions) async throws {
    let operation = try await printOperation(for: tab, options, on: .shared)
    guard let window else { return }
    operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
  }

  func printOperation(for tab: DocumentModel, _ options: ExportOptions, on printer: NSPrintInfo) async throws -> NSPrintOperation {
    let info = printer.copy() as! NSPrintInfo
    let html = try await tab.exportedHTML(.print, options)
    let data = try await PDFRenderer.render(html, title: tab.exportName, layout: options.layout(paperSize: info.paperSize))
    // The pages have the margins already.
    (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (0, 0, 0, 0)
    guard let operation = PDFDocument(data: data)?.printOperation(for: info, scalingMode: .pageScaleDownToFit, autoRotate: true) else {
      throw PDFRenderer.Failure.printing
    }
    operation.jobTitle = tab.exportName
    return operation
  }

  // MARK: Pandoc

  @objc func importDocument(_ sender: Any?) {
    guard let window else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = Pandoc.importedExtensions.compactMap { UTType(filenameExtension: $0) }
    panel.allowsMultipleSelection = true
    panel.prompt = String(localized: "Import")
    Task { if await panel.beginSheetModal(for: window) == .OK { importFiles(panel.urls) } }
  }

  func importFiles(_ files: [URL]) {
    Task {
      guard let pandoc = await findPandoc() else { return }
      for file in files {
        do { try await importFile(file, with: pandoc) } catch {
          _ = await ask("“\(file.lastPathComponent)” couldn’t be imported.", error.localizedDescription, ["OK"])
        }
      }
    }
  }

  /// Opens the file's text as a new document, so the original can't be overwritten.
  func importFile(_ file: URL, with pandoc: Pandoc) async throws {
    let markdown = try await pandoc.markdown(from: file)
    workspace.addTab(withUnsaved: markdown)
    prepareTabs()
    focusEditor()
  }

  @objc func convertWithPandoc(_ sender: NSMenuItem) {
    guard let tab = workspace.current, let format = Pandoc.formats.first(where: { $0.id == sender.representedObject as? String }) else { return }
    Task {
      guard let pandoc = await findPandoc(), let file = await chooseExportFile(for: tab, UTType(filenameExtension: format.fileExtension))
      else { return }
      do { try await convert(tab, to: format, at: file, with: pandoc) } catch {
        _ = await ask("“\(tab.title)” couldn’t be converted to \(format.name).", error.localizedDescription, ["OK"])
      }
    }
  }

  func convert(_ tab: DocumentModel, to format: Pandoc.Format, at file: URL, with pandoc: Pandoc) async throws {
    try checkExportFile(file)
    try await tab.waitUntilAwake()
    await tab.refreshEditedState()
    let warnings = try await pandoc.convert(
      tab.latestMarkdown, to: format, at: file, title: tab.exportName, language: Locale.current.language.minimalIdentifier,
      from: tab.url?.deletingLastPathComponent(), syntax: EditorOptions.pandocSyntax)
    var text = String(localized: "Exported “\(file.lastPathComponent)”.")
    if format.linksPictures { text += " " + String(localized: "It links to its pictures, so share those too.") }
    if !warnings.isEmpty {
      text += "\n" + warnings.prefix(5).joined(separator: "\n")
      if warnings.count > 5 { text += "\n" + String(localized: "…and \(warnings.count - 5) more") }
    }
    tab.inform(Notice(text: text, action: .reveal(file)))
  }

  private func findPandoc() async -> Pandoc? {
    if let pandoc = await Pandoc.find() { return pandoc }
    let answer = await ask(
      "Pandoc isn’t installed.", String(localized: "This needs Pandoc, a free program that converts documents. With Homebrew, install it with “brew install pandoc”."),
      ["Open Website", "Cancel"])
    if answer == 0 { NSWorkspace.shared.open(URL(string: "https://pandoc.org/installing.html")!) }
    return nil
  }
}

extension DocumentModel {
  /// A file name without extension: the document's own, or its first heading.
  var exportName: String {
    let name = url?.deletingPathExtension().lastPathComponent ?? headings.first?.text ?? ""
    let safe = name.replacing(/[\/\\:*?"<>|\n]/, with: "-").trimmingCharacters(in: .whitespaces)
    return safe.isEmpty ? String(localized: "Untitled") : safe
  }

  func exportedHTML(_ kind: ExportKind, _ options: ExportOptions) async throws -> String {
    try await waitUntilAwake()
    // The editor could just be switching to or from the source.
    await finishSaving()
    guard let bridge else { throw EditorError.notResponding }
    return try await bridge.exportHTML(options.payload(kind, title: exportName))
  }
}
