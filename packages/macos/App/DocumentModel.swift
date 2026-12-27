import Foundation
import MarkTextCore
import Observation

/// One open document: its text lives in the editor engine, everything else lives here.
@Observable final class DocumentModel {
  @ObservationIgnored let id = UUID()
  @ObservationIgnored let bridge = EditorBridge()
  @ObservationIgnored var onOpenLink: (String) -> Void = { _ in }

  private(set) var url: URL?
  private(set) var words = 0
  private(set) var notice: String?
  var format = DocumentFormat()

  private var savedFormat = DocumentFormat()
  private var hasTextChanges = false

  /// The text as read from or written to disk, and the same document as the engine writes it.
  /// Muya normalizes some Markdown, so an untouched document must be saved from the first.
  @ObservationIgnored private var savedText = ""
  @ObservationIgnored private var savedMarkdown = ""
  /// Most recent engine text, used to recover when the web process crashes.
  @ObservationIgnored private var latestMarkdown = ""
  @ObservationIgnored private var fingerprint: DiskFingerprint?
  @ObservationIgnored private var changeCount = 0
  @ObservationIgnored private var lastSave: Task<Void, any Error>?
  @ObservationIgnored private var refresh: Task<Void, Never>?
  @ObservationIgnored private let files: DocumentFileStore

  init(files: DocumentFileStore) {
    self.files = files
    bridge.delegate = self
  }

  var isEdited: Bool { hasTextChanges || format != savedFormat }
  var title: String { url?.lastPathComponent ?? "Untitled" }
  /// A new window that nobody has used yet.
  var isBlank: Bool { url == nil && !isEdited && savedText.isEmpty }

  func startEmpty() async throws { try await show("", at: nil) }

  func open(_ url: URL) async throws {
    let document = try await files.load(url, options: EditorOptions.loading)
    format = document.format
    savedFormat = document.format
    fingerprint = document.fingerprint
    try await show(document.text, at: url)
    if document.usedFallbackEncoding {
      notice = "The text encoding couldn’t be recognized, so some characters may look wrong. Saving won’t damage them."
    } else if document.hadMixedLineEndings {
      notice = "This file mixes two kinds of line ending. Saving will make them all \(format.lineEnding.displayName)."
    }
  }

  private func show(_ text: String, at url: URL?) async throws {
    let snapshot = try await bridge.load(text, id: id, directory: url?.deletingLastPathComponent(), options: EditorOptions.engine)
    self.url = url
    savedText = text
    savedMarkdown = snapshot.markdown
    latestMarkdown = snapshot.markdown
    words = snapshot.words
    hasTextChanges = false
    notice = nil
  }

  /// - Parameter overwriting: Replace the file even if another app changed it.
  func save(to destination: URL? = nil, overwriting: Bool = false) async throws {
    // Each save builds on the result of the previous one.
    let previous = lastSave
    let save = Task {
      _ = await previous?.result
      try await write(to: destination, overwriting: overwriting)
    }
    lastSave = save
    try await save.value
  }

  private func write(to destination: URL?, overwriting: Bool) async throws {
    guard let target = destination ?? url else { throw CocoaError(.fileNoSuchFile) }
    let isSameFile = target == url
    let format = format
    let changesBefore = changeCount
    let snapshot = try await bridge.snapshot(id: id)
    let text = snapshot.markdown.hasSameBytes(as: savedMarkdown) ? savedText : snapshot.markdown
    let written = try await files.save(
      format.trailingNewline.apply(to: text), to: target, format: format,
      replacing: isSameFile && !overwriting ? fingerprint : nil)

    fingerprint = written
    savedText = text
    savedMarkdown = snapshot.markdown
    latestMarkdown = snapshot.markdown
    savedFormat = format
    words = snapshot.words
    notice = nil
    hasTextChanges = changeCount != changesBefore
    if hasTextChanges { scheduleRefresh() }
    if !isSameFile {
      url = target
      bridge.setDirectory(target.deletingLastPathComponent())
    }
  }

  /// Compares the engine's text with the saved text, so undoing every change makes the document
  /// clean again.
  func refreshEditedState() async {
    let changesBefore = changeCount
    guard let snapshot = try? await bridge.snapshot(id: id) else { return }
    latestMarkdown = snapshot.markdown
    words = snapshot.words
    if changeCount == changesBefore { hasTextChanges = !snapshot.markdown.hasSameBytes(as: savedMarkdown) }
  }

  func dismissNotice() { notice = nil }

  private func scheduleRefresh() {
    refresh?.cancel()
    refresh = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
      await self?.refreshEditedState()
    }
  }
}

extension DocumentModel: EditorBridgeDelegate {
  var documentURL: URL? { url }

  func editorDidChange() {
    changeCount += 1
    hasTextChanges = true
    scheduleRefresh()
  }

  func editorDidCrash() {
    let text = latestMarkdown
    Task {
      _ = try? await bridge.load(text, id: id, directory: url?.deletingLastPathComponent(), options: EditorOptions.engine)
      await refreshEditedState()
      notice = "The editor restarted after a problem. Check your last few words."
    }
  }

  func editorOpen(link: String) { onOpenLink(link) }
}

extension String {
  /// `==` treats differently composed characters as equal, which would hide a real change.
  func hasSameBytes(as other: String) -> Bool { utf8.elementsEqual(other.utf8) }
}

extension LineEnding {
  var displayName: String { self == .lf ? "LF" : "CRLF" }
}
