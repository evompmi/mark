import Foundation
import MarkTextCore
import Observation

struct Notice: Equatable {
  enum Action { case reload }

  var text: String
  var action: Action?
}

/// One open document: its text lives in the editor engine, everything else lives here.
@Observable final class DocumentModel: Identifiable {
  @ObservationIgnored let id = UUID()
  @ObservationIgnored let bridge = EditorBridge.make()
  @ObservationIgnored var onOpenLink: (String) -> Void = { _ in }

  private(set) var url: URL?
  private(set) var words = 0
  private(set) var notice: Notice?
  private(set) var headings: [Heading] = []
  private(set) var activeHeading: String?
  /// Another app deleted or moved the file.
  private(set) var isMissing = false
  var search = SearchState()
  /// Opened by a single click in the sidebar. The next preview replaces it unless it is edited.
  var isPreview = false
  var format = DocumentFormat() { didSet { if format != oldValue, format != savedFormat { isPreview = false } } }

  private var savedFormat = DocumentFormat()
  private var hasTextChanges = false

  /// The text as read from or written to disk, and the same document as the engine writes it.
  /// Muya normalizes some Markdown, so an untouched document must be saved from the first.
  @ObservationIgnored private(set) var savedText = ""
  @ObservationIgnored private var savedMarkdown = ""
  /// Most recent engine text, used to recover when the web process crashes.
  @ObservationIgnored private(set) var latestMarkdown = ""
  @ObservationIgnored private var fingerprint: DiskFingerprint?
  @ObservationIgnored private var changeCount = 0
  @ObservationIgnored private var lastSave: Task<Void, any Error>?
  @ObservationIgnored private var refresh: Task<Void, Never>?
  @ObservationIgnored private var watcher: PathWatcher?
  @ObservationIgnored private var diskCheck: Task<Void, Never>?
  @ObservationIgnored private let files: DocumentFileStore

  init(files: DocumentFileStore) {
    self.files = files
    bridge.delegate = self
  }

  var isEdited: Bool { hasTextChanges || format != savedFormat || isMissing }
  var title: String { url?.lastPathComponent ?? "Untitled" }
  /// A new tab that nobody has used yet.
  var isBlank: Bool { url == nil && !isEdited && savedText.isEmpty }

  func startEmpty() async throws { try await show("", at: nil) }

  func open(_ url: URL) async throws {
    let document = try await files.load(url, options: EditorOptions.loading)
    try await show(document.text, at: url)
    accept(document)
    watchFile()
  }

  private func show(_ text: String, at url: URL?) async throws {
    let snapshot = try await bridge.load(text, id: id, directory: url?.deletingLastPathComponent(), options: EditorOptions.engine)
    self.url = url
    savedText = text
    didShowSaved(snapshot)
  }

  private func didShowSaved(_ snapshot: EditorSnapshot) {
    savedMarkdown = snapshot.markdown
    latestMarkdown = snapshot.markdown
    words = snapshot.words
    hasTextChanges = false
  }

  /// Takes over what isn't shown in the editor from a version read from disk.
  private func accept(_ document: LoadedDocument) {
    savedText = document.text
    savedFormat = document.format
    format = document.format
    fingerprint = document.fingerprint
    isMissing = false
    notice = nil
    if document.usedFallbackEncoding {
      notice = Notice(text: "The text encoding couldn’t be recognized, so some characters may look wrong. Saving won’t damage them.")
    } else if document.hadMixedLineEndings {
      notice = Notice(text: "This file mixes two kinds of line ending. Saving will make them all \(format.lineEnding.displayName).")
    }
  }

  // MARK: Saving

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
    isMissing = false
    isPreview = false
    hasTextChanges = changeCount != changesBefore
    if hasTextChanges { scheduleRefresh() }
    if !isSameFile { fileDidMove(to: target) }
  }

  /// Returns once no save is running.
  func finishSaving() async {
    while let save = lastSave {
      _ = await save.result
      if save == lastSave { return }
    }
  }

  /// The same document now lives somewhere else.
  func fileDidMove(to url: URL) {
    self.url = url
    bridge.setDirectory(url.deletingLastPathComponent())
    watchFile()
  }

  /// Compares the engine's text with the saved text, so undoing every change makes the document
  /// clean again.
  func refreshEditedState() async {
    let changesBefore = changeCount
    guard let snapshot = try? await bridge.snapshot(id: id) else { return }
    latestMarkdown = snapshot.markdown
    words = snapshot.words
    if changeCount == changesBefore { hasTextChanges = !snapshot.markdown.hasSameBytes(as: savedMarkdown) }
    if hasTextChanges { isPreview = false }
  }

  func dismissNotice() { notice = nil }

  private func scheduleRefresh() {
    refresh?.cancel()
    refresh = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
      await self?.refreshEditedState()
    }
  }

  // MARK: Changes by other apps

  private func watchFile() {
    watcher = url.flatMap { PathWatcher($0) { [weak self] _ in self?.scheduleDiskCheck() } }
    // The file could have changed between reading it and starting to watch it.
    scheduleDiskCheck()
  }

  private func scheduleDiskCheck() {
    diskCheck?.cancel()
    diskCheck = Task { [weak self] in
      // Give an app that writes in several steps time to finish.
      do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
      await self?.compareWithDisk()
    }
  }

  private func compareWithDisk() async {
    // This app's own save also counts as a change until its fingerprint is known.
    await finishSaving()
    guard let url else { return }
    guard let document = try? await files.load(url, options: EditorOptions.loading) else {
      if self.url == url, !FileManager.default.fileExists(atPath: url.path) {
        isMissing = true
        isPreview = false
        notice = Notice(text: "“\(title)” was deleted or moved. Save to keep this version.")
      }
      return
    }
    guard self.url == url else { return }
    if document.fingerprint == fingerprint {
      if isMissing || notice?.action == .reload { notice = nil }
      isMissing = false
      return
    }
    await refreshEditedState()
    guard self.url == url, document.fingerprint != fingerprint else { return }
    if hasTextChanges, document.text.hasSameBytes(as: latestMarkdown) {
      savedMarkdown = latestMarkdown
      hasTextChanges = false
      accept(document)
    } else if hasTextChanges || format != savedFormat {
      offerReload()
    } else {
      await show(document, expecting: latestMarkdown)
    }
  }

  private func offerReload() {
    notice = Notice(text: "Another app changed this file, and you have unsaved changes.", action: .reload)
  }

  private func show(_ document: LoadedDocument, expecting expected: String?) async {
    // Text typed in the meantime makes the engine refuse, so it can't be lost.
    guard let snapshot = try? await bridge.reload(document.text, id: id, expecting: expected) else { return offerReload() }
    didShowSaved(snapshot)
    accept(document)
  }

  /// Replaces the document with the version on disk, and discards unsaved changes.
  func revertToDisk() async throws {
    guard let url else { return }
    await show(try await files.load(url, options: EditorOptions.loading), expecting: nil)
  }
}

extension DocumentModel: EditorBridgeDelegate {
  var documentURL: URL? { url }

  func editorDidChange() {
    changeCount += 1
    hasTextChanges = true
    isPreview = false
    scheduleRefresh()
  }

  func editorDidCrash() {
    let text = latestMarkdown
    Task {
      _ = try? await bridge.load(text, id: id, directory: url?.deletingLastPathComponent(), options: EditorOptions.engine)
      await refreshEditedState()
      notice = Notice(text: "The editor restarted after a problem. Check your last few words.")
    }
  }

  func editorOpen(link: String) { onOpenLink(link) }
  func editorDidChange(headings: [Heading]) { self.headings = headings }
  func editorDidChange(activeHeading: String?) { self.activeHeading = activeHeading }
  func editorDidChange(search: SearchState) { self.search = search }
}

extension String {
  /// `==` treats differently composed characters as equal, which would hide a real change.
  func hasSameBytes(as other: String) -> Bool { utf8.elementsEqual(other.utf8) }
}

extension LineEnding {
  var displayName: String { self == .lf ? "LF" : "CRLF" }
}
