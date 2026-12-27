import Foundation
import MarkTextCore
import Observation

struct Notice: Equatable {
  enum Action: Equatable {
    case resolveConflict
    case reveal(URL)
  }

  var text: String
  var action: Action?
}

/// One open document: its text lives in the editor engine, everything else lives here.
@Observable final class DocumentModel: Identifiable {
  @ObservationIgnored let id: UUID
  /// `nil` while the document sleeps. Each editor needs a web process, so only recently used
  /// documents keep one.
  @ObservationIgnored private(set) var bridge: EditorBridge?
  @ObservationIgnored var onOpenLink: (String) -> Void = { _ in }
  @ObservationIgnored var onOpenDocuments: ([URL]) -> Void = { _ in }
  /// The folders in the window's sidebar.
  @ObservationIgnored var folderRoots: () -> [URL] = { [] }
  @ObservationIgnored var onWakeFailure: (any Error) -> Void = { _ in }
  /// Used to decide which documents may sleep.
  @ObservationIgnored var lastShown = ContinuousClock.now

  private(set) var url: URL?
  private(set) var words = 0
  private(set) var notice: Notice?
  private(set) var headings: [Heading] = []
  private(set) var activeHeading: String?
  /// Headings whose subheadings the outline hides.
  var collapsedHeadings: Set<String> = []
  /// The image or diagram viewer covers the text.
  private(set) var isViewing = false
  /// Another app deleted or moved the file.
  private(set) var isMissing = false
  private(set) var isReadOnly = false
  /// Increases when `latestMarkdown` changes.
  private(set) var textVersion = 0
  @ObservationIgnored var modes = ViewModes() {
    didSet {
      guard modes != oldValue else { return }
      applyAppearance()
      followSourceMode()
    }
  }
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
  /// Most recent engine text. While the document sleeps, this is the document.
  @ObservationIgnored private(set) var latestMarkdown = "" {
    didSet { if !latestMarkdown.hasSameBytes(as: oldValue) { textVersion += 1 } }
  }
  @ObservationIgnored private var fingerprint: DiskFingerprint?
  @ObservationIgnored private(set) var changeCount = 0
  /// Changes when the text may have changed: by a reported change, or a key that is still on its way.
  private var revision: [Int] { [changeCount, bridge?.webView.keysSent ?? 0] }
  /// The `revision` that `latestMarkdown` belongs to.
  @ObservationIgnored private var refreshedRevision: [Int]?
  @ObservationIgnored private var lastSave: Task<Void, any Error>?
  @ObservationIgnored private var refresh: Task<Void, Never>?
  @ObservationIgnored private var refreshDeadline: ContinuousClock.Instant?
  @ObservationIgnored private var autosave: Task<Void, Never>?
  /// The version on disk that competes with the unsaved changes.
  @ObservationIgnored private var conflict: DiskFingerprint?
  @ObservationIgnored private var sleep: Sleep?
  @ObservationIgnored private var waking: Task<Void, any Error>?
  @ObservationIgnored private var watcher: PathWatcher?
  @ObservationIgnored private var diskCheck: Task<Void, Never>?
  @ObservationIgnored private let files: DocumentFileStore
  @ObservationIgnored private var isLoading = false
  /// Whether the editor shows the Markdown source, and so keeps the text exactly as it is.
  @ObservationIgnored private(set) var showsSource = false
  @ObservationIgnored private var isSwitchingSource = false
  /// The saved version when the source was opened: as in the file, and as the visual editor writes it.
  @ObservationIgnored private var savedBeforeSource: (text: String, markdown: String)?
  /// Stands for a saved version that no text is equal to.
  private static let unknownMarkdown = "\0"

  /// What `wake` needs.
  private enum Sleep {
    /// Restored from the last session, and not read from disk yet.
    case unread(view: String?)
    /// The text is in `latestMarkdown`.
    case text(view: String?, full: String?)
  }

  init(files: DocumentFileStore, id: UUID = UUID()) {
    self.files = files
    self.id = id
  }

  /// A document from the last session. It sleeps until it is first shown.
  convenience init(files: DocumentFileStore, restoring tab: SavedTab) {
    self.init(files: files, id: tab.id)
    url = tab.url
    isPreview = tab.isPreview
    isReadOnly = tab.isReadOnly
    guard let draft = tab.draft else {
      sleep = .unread(view: tab.view)
      return
    }
    sleep = .text(view: tab.view, full: nil)
    latestMarkdown = draft.markdown
    savedText = draft.savedText
    savedMarkdown = draft.savedMarkdown
    savedFormat = draft.savedFormat
    format = draft.format
    fingerprint = draft.fingerprint
    hasTextChanges = !draft.markdown.hasSameBytes(as: draft.savedMarkdown)
    watchFile()
  }

  var isEdited: Bool { hasTextChanges || format != savedFormat || isMissing }
  var title: String { url?.lastPathComponent ?? String(localized: "Untitled") }
  /// A new tab that nobody has used yet.
  var isBlank: Bool { url == nil && !isEdited && savedText.isEmpty }

  func startEmpty() async throws {
    savedFormat = EditorOptions.newDocument
    format = savedFormat
    try await show("", at: nil)
  }

  // MARK: Settings

  func applyAppearance() { bridge?.appearance = EditorOptions.appearance(modes) }

  /// Some options change how the engine writes Markdown. That alone isn't an edit.
  func apply(_ options: [String: Any]) async {
    _ = try? await waking?.value
    guard isAwake, let (before, after) = try? await bridge?.setOptions(options, id: id) else { return }
    if before.hasSameBytes(as: savedMarkdown) { savedMarkdown = after.markdown }
    await refreshEditedState()
  }

  // MARK: Source code

  /// Brings the editor in line with `modes.isSource`.
  private func followSourceMode() {
    guard modes.isSource != showsSource, isAwake, !isLoading, !isSwitchingSource else { return }
    isSwitchingSource = true
    // The two editors write the text differently, so a save must not see half of each.
    let previous = lastSave
    lastSave = Task {
      _ = await previous?.result
      defer { isSwitchingSource = false }
      while modes.isSource != showsSource, isAwake, !isLoading { try await switchSource() }
      await refreshEditedState()
    }
  }

  private func switchSource() async throws {
    guard let bridge else { return }
    let isSource = modes.isSource
    let (before, after) = try await bridge.setSource(isSource, savedText: savedText, savedMarkdown: savedMarkdown, id: id)
    showsSource = isSource
    if isSource {
      savedBeforeSource = (savedText, savedMarkdown)
      if savedMarkdown != Self.unknownMarkdown { savedMarkdown = savedText }
    } else {
      if before.hasSameBytes(as: savedMarkdown) {
        savedMarkdown = after.markdown
      } else if let saved = savedBeforeSource, saved.text.hasSameBytes(as: savedMarkdown) {
        savedMarkdown = saved.markdown
      }
      savedBeforeSource = nil
    }
  }

  // MARK: Sleeping

  var isAwake: Bool { sleep == nil && waking == nil && bridge != nil }

  private func startEditor() -> EditorBridge {
    if let bridge { return bridge }
    let new = EditorBridge.make()
    new.delegate = self
    new.appearance = EditorOptions.appearance(modes)
    new.webView.openDocuments = { [weak self] in self?.onOpenDocuments($0) }
    bridge = new
    return new
  }

  private func load(_ text: String, at url: URL?, state: String?) async throws -> EditorSnapshot {
    var options = EditorOptions.engine
    options["readOnly"] = isReadOnly
    isLoading = true
    isViewing = false
    defer { isLoading = false }
    return try await startEditor().load(
      text, id: id, directory: url?.deletingLastPathComponent(), options: options, isSource: showsSource, state: state)
  }

  /// Gives a sleeping document an editor at once. The text follows, and typed keys wait for it.
  func wake() {
    guard let sleep, waking == nil else { return }
    let bridge = startEditor()
    bridge.webView.holdsKeys = true
    waking = Task {
      defer {
        waking = nil
        bridge.webView.holdsKeys = false
      }
      do {
        switch sleep {
        case .unread(let view):
          guard let url else { throw CocoaError(.fileNoSuchFile) }
          let document = try await files.load(url, options: EditorOptions.loading)
          try await show(document.text, at: url, state: view)
          accept(document)
        case .text(let view, let full):
          var text = latestMarkdown
          if full == nil {
            showsSource = modes.isSource
            if showsSource, !hasTextChanges { text = savedText }
          }
          let snapshot = try await load(text, at: url, state: full ?? view)
          latestMarkdown = snapshot.markdown
          words = snapshot.words
          // The engine's options can have changed since the document fell asleep.
          if hasTextChanges { hasTextChanges = !snapshot.markdown.hasSameBytes(as: savedMarkdown) } else { savedMarkdown = snapshot.markdown }
        }
        self.sleep = nil
        watchFile()
        // `waking` must be over first.
        Task { followSourceMode() }
      } catch {
        self.bridge = nil
        onWakeFailure(error)
        throw error
      }
    }
  }

  /// Wakes the document if needed, and returns once its text is in the editor.
  func waitUntilAwake() async throws {
    wake()
    try await waking?.value
  }

  /// Whether there is nothing to show if the document can't wake.
  var isUnread: Bool { if case .unread = sleep { true } else { false } }

  /// Ends the document's editor, and keeps what is needed to continue later.
  /// - Parameter isNeeded: Checked last, because the user can return to the document meanwhile.
  func fallAsleep(unless isNeeded: () -> Bool) async {
    await finishSaving()
    guard isAwake, !isSwitchingSource, let bridge else { return }
    let changesBefore = changeCount
    guard let (snapshot, state) = try? await bridge.state(id: id) else { return }
    guard isAwake, !isSwitchingSource, changeCount == changesBefore, !isNeeded() else { return }
    latestMarkdown = snapshot.markdown
    words = snapshot.words
    hasTextChanges = !snapshot.markdown.hasSameBytes(as: savedMarkdown)
    refresh?.cancel()
    sleep = .text(view: state.view, full: state.full)
    self.bridge = nil
  }

  /// The document as the last session needs it.
  /// - Parameter isHidden: Nobody can type in it, so its text is only read again if it may have changed.
  func saved(discardingChanges: Bool, isHidden: Bool = false) async -> SavedTab? {
    if !discardingChanges, !isHidden || refreshedRevision != revision { await refreshEditedState() }
    var tab = SavedTab(id: id, url: url)
    tab.isPreview = isPreview
    tab.isReadOnly = isReadOnly
    switch sleep {
    case .unread(let view), .text(let view, _): tab.view = view
    case nil: tab.view = await bridge?.viewState()
    }
    if isEdited, !discardingChanges {
      tab.draft = SavedDraft(
        markdown: latestMarkdown, format: format, savedText: savedText, savedMarkdown: savedMarkdown, savedFormat: savedFormat,
        fingerprint: fingerprint)
    }
    return tab.url == nil && tab.draft == nil ? nil : tab
  }

  // MARK: Reading

  func open(_ url: URL) async throws {
    let document = try await files.load(url, options: EditorOptions.loading)
    isReadOnly = EditorOptions.opensReadOnly && !document.text.isEmpty
    try await show(document.text, at: url)
    accept(document)
    watchFile()
  }

  private func show(_ text: String, at url: URL?, state: String? = nil) async throws {
    showsSource = modes.isSource
    let snapshot = try await load(text, at: url, state: state)
    self.url = url
    savedText = text
    didShowSaved(snapshot)
    followSourceMode()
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
    conflict = nil
    notice = nil
    if document.usedFallbackEncoding {
      notice = Notice(text: String(localized: "The text encoding couldn’t be recognized, so some characters may look wrong. Saving won’t damage them."))
    } else if document.hadMixedLineEndings {
      notice = Notice(text: String(localized: "This file mixes two kinds of line ending. Saving will make them all \(format.lineEnding.displayName)."))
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
    if waking != nil || isUnread { try await waitUntilAwake() }
    let format = format
    let changesBefore = changeCount
    let snapshot = try await bridge?.snapshot(id: id) ?? EditorSnapshot(markdown: latestMarkdown, words: words)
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
    conflict = nil
    isMissing = false
    isPreview = false
    hasTextChanges = changeCount != changesBefore
    if hasTextChanges {
      scheduleRefresh()
      scheduleAutosave()
    }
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
    bridge?.setDirectory(url.deletingLastPathComponent())
    watchFile()
  }

  /// Compares the engine's text with the saved text, so undoing every change makes the document
  /// clean again.
  func refreshEditedState() async {
    let changesBefore = changeCount
    let revisionBefore = revision
    guard isAwake, let snapshot = try? await bridge?.snapshot(id: id) else { return }
    latestMarkdown = snapshot.markdown
    words = snapshot.words
    if changeCount == changesBefore {
      hasTextChanges = !snapshot.markdown.hasSameBytes(as: savedMarkdown)
      refreshedRevision = revisionBefore
    }
    if hasTextChanges { isPreview = false }
  }

  func dismissNotice() { notice = nil }

  /// Shows a message, unless the user still has to answer a question.
  func inform(_ message: Notice) { if notice?.action != .resolveConflict { notice = message } }

  /// Waits for a pause in the typing, but not for long: this text is what a crash leaves.
  private func scheduleRefresh() {
    let deadline = refreshDeadline ?? .now + .seconds(2)
    refreshDeadline = deadline
    refresh?.cancel()
    refresh = Task { [weak self] in
      do { try await Task.sleep(until: min(.now + .milliseconds(400), deadline)) } catch { return }
      self?.refreshDeadline = nil
      await self?.refreshEditedState()
    }
  }

  // MARK: Saving automatically

  func scheduleAutosave() {
    autosave?.cancel()
    guard EditorOptions.autosaves, isEdited, url != nil else { return }
    autosave = Task { [weak self] in
      do { try await Task.sleep(for: EditorOptions.autosaveDelay) } catch { return }
      await self?.autosaveNow()
    }
  }

  /// Saves if nothing needs a decision by the user first.
  func autosaveNow() async {
    guard EditorOptions.autosaves, url != nil, !isReadOnly, !isMissing, conflict == nil else { return }
    await refreshEditedState()
    guard isEdited else { return }
    do { try await save() } catch DocumentFileError.changedOnDisk { scheduleDiskCheck() } catch {
      notice = Notice(text: String(localized: "“\(title)” couldn’t be saved automatically. \(error.localizedDescription)"))
    }
  }

  // MARK: Reading mode

  func setReadOnly(_ isOn: Bool) {
    guard isOn != isReadOnly else { return }
    isReadOnly = isOn
    bridge?.setReadOnly(isOn)
    if !isOn { scheduleAutosave() }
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
        notice = Notice(text: String(localized: "“\(title)” was deleted or moved. Save to keep this version."))
      }
      return
    }
    guard self.url == url else { return }
    if document.fingerprint == fingerprint {
      if isMissing || conflict != nil { notice = nil }
      isMissing = false
      conflict = nil
      return
    }
    _ = try? await waking?.value
    await refreshEditedState()
    guard self.url == url, document.fingerprint != fingerprint else { return }
    if hasTextChanges, document.text.hasSameBytes(as: latestMarkdown) {
      savedMarkdown = latestMarkdown
      hasTextChanges = false
      accept(document)
    } else if hasTextChanges || format != savedFormat {
      offerChoice(document)
    } else if isAwake {
      await show(document, expecting: latestMarkdown)
    }
    // A sleeping document without changes compares again when it wakes.
  }

  private func offerChoice(_ document: LoadedDocument) {
    guard conflict != document.fingerprint else { return }
    conflict = document.fingerprint
    notice = Notice(text: String(localized: "Another app changed this file, and you have unsaved changes."), action: .resolveConflict)
  }

  /// The next save replaces the version on disk.
  func keepOwnVersion() {
    guard let conflict else { return }
    fingerprint = conflict
    self.conflict = nil
    notice = nil
    hasTextChanges = true
    // Text equal to the old saved version is still different from what is on disk now.
    savedMarkdown = Self.unknownMarkdown
    scheduleAutosave()
  }

  private func show(_ document: LoadedDocument, expecting expected: String?) async {
    // Text typed in the meantime makes the engine refuse, so it can't be lost.
    guard let snapshot = try? await bridge?.reload(document.text, id: id, expecting: expected) else { return offerChoice(document) }
    didShowSaved(snapshot)
    accept(document)
  }

  /// Replaces the document with the version on disk. Undo brings the unsaved changes back.
  func revertToDisk() async throws {
    guard let url else { return }
    try await waitUntilAwake()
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
    scheduleAutosave()
  }

  func editorDidCrash() {
    // Waking reports its own failure.
    guard isAwake else { return }
    Task {
      _ = try? await load(latestMarkdown, at: url, state: nil)
      followSourceMode()
      await refreshEditedState()
      notice = Notice(text: String(localized: "The editor restarted after a problem. Check your last few words."))
    }
  }

  func editorOpen(link: String) { onOpenLink(link) }
  func editorDidChange(headings: [Heading]) {
    if !collapsedHeadings.isEmpty { collapsedHeadings = collapsedHeadings(in: headings) }
    self.headings = headings
  }
  func editorDidChange(activeHeading: String?) { self.activeHeading = activeHeading }
  func editorDidChange(search: SearchState) { self.search = search }

  func editorViewer(isOpen: Bool) { isViewing = isOpen }
  func editorInform(_ notice: Notice) { inform(notice) }

  func editorStore(image: String) async throws -> String {
    try await ImageStore.store(image, in: ImageStore.Place(document: url, roots: folderRoots())) { reason in
      inform(Notice(text: String(localized: "The picture couldn’t be uploaded, so it was copied to a folder. \(reason)")))
    }
  }
}

extension DocumentModel {
  struct OutlineRow: Identifiable {
    var heading: Heading
    var hasChildren: Bool
    var id: String { heading.id }
  }

  /// The headings that the outline shows.
  var outline: [OutlineRow] {
    var rows: [OutlineRow] = []
    /// Everything deeper than this is hidden.
    var limit = Int.max
    for (index, heading) in headings.enumerated() {
      if heading.level > limit { continue }
      let hasChildren = headings[safe: index + 1].map { $0.level > heading.level } ?? false
      limit = hasChildren && collapsedHeadings.contains(heading.id) ? heading.level : .max
      rows.append(OutlineRow(heading: heading, hasChildren: hasChildren))
    }
    return rows
  }

  /// The active heading, or the visible one that contains it.
  var activeOutlineRow: String? {
    guard let active = headings.firstIndex(where: { $0.id == activeHeading }) else { return nil }
    let visible = Set(outline.map(\.id))
    return headings[...active].last { visible.contains($0.id) }?.id
  }

  /// The engine gives a heading a new ID when it draws the document again, so those are recognized by
  /// their level and text.
  private func collapsedHeadings(in new: [Heading]) -> Set<String> {
    func grouped(_ headings: [Heading]) -> [String: [String]] {
      Dictionary(grouping: headings) { "\($0.level) \($0.text)" }.mapValues { $0.map(\.id) }
    }
    let ids = Set(new.map(\.id)), old = grouped(headings)
    var result = collapsedHeadings.intersection(ids)
    for (name, newIDs) in grouped(new) {
      for (oldID, newID) in zip(old[name] ?? [], newIDs) where !ids.contains(oldID) && collapsedHeadings.contains(oldID) { result.insert(newID) }
    }
    return result
  }

  func setOutlineExpanded(_ isExpanded: Bool) { collapsedHeadings = isExpanded ? [] : Set(headings.map(\.id)) }
}

extension String {
  /// `==` treats differently composed characters as equal, which would hide a real change.
  func hasSameBytes(as other: String) -> Bool {
    var (a, b) = (self, other)
    return a.withUTF8 { a in b.withUTF8 { b in a.count == b.count && (a.isEmpty || memcmp(a.baseAddress!, b.baseAddress!, a.count) == 0) } }
  }
}

extension LineEnding {
  var displayName: String { self == .lf ? "LF" : "CRLF" }
}
