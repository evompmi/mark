import Foundation
import MarkTextCore
import Observation

/// What one window shows: its tabs, folders and panels.
@Observable final class Workspace {
  enum Pane: String, CaseIterable { case files, search, outline }

  private(set) var tabs: [DocumentModel] = []
  private(set) var current: DocumentModel? { didSet { if current !== oldValue { onSelect(current) } } }
  /// Shows the document's editor. Runs before `select` returns, so that no key press gets lost.
  @ObservationIgnored var onSelect: (DocumentModel?) -> Void = { _ in }
  var pane = Pane.files
  var showsTabBar = true
  var modes = ViewModes() {
    didSet {
      tabs.forEach { $0.modes = modes }
      if modes.isSource != oldValue.isSource, let current {
        // The matches are in other places now.
        Task {
          await current.finishSaving()
          if current === self.current { find.documentDidChange(to: current) }
        }
      }
    }
  }
  let folders = FolderTree(rules: EditorOptions.folderRules)
  let find = FindModel()
  let folderSearch = FolderSearch()

  @ObservationIgnored private let files: DocumentFileStore
  @ObservationIgnored private var opening: [String: Task<DocumentModel, any Error>] = [:]
  /// Only the last of several quick clicks in the sidebar may open a preview.
  @ObservationIgnored private var lastPreview = 0

  init(files: DocumentFileStore) { self.files = files }

  func tab(for url: URL) -> DocumentModel? {
    let path = url.canonicalPath
    return tabs.first { $0.url?.canonicalPath == path }
  }

  func select(_ tab: DocumentModel) {
    guard tab !== current else { return }
    if find.isVisible { current?.bridge?.endSearch() }
    current?.lastShown = .now
    tab.wake()
    current = tab
    find.documentDidChange(to: tab)
  }

  /// Fills a new window with tabs from the last session.
  func restore(_ saved: [SavedTab], current id: UUID?) {
    tabs = saved.map { DocumentModel(files: files, restoring: $0) }
    tabs.forEach { $0.modes = modes }
    if let tab = tabs.first(where: { $0.id == id }) ?? tabs.first { select(tab) }
  }

  func addEmptyTab() async throws {
    let tab = DocumentModel(files: files)
    tab.modes = modes
    try await tab.startEmpty()
    insert(tab)
  }

  /// Opens text that isn't in any Markdown file yet.
  func addTab(withUnsaved markdown: String) {
    var saved = SavedTab(id: UUID(), url: nil)
    let format = EditorOptions.newDocument
    saved.draft = SavedDraft(markdown: markdown, format: format, savedText: "", savedMarkdown: "", savedFormat: format, fingerprint: nil)
    insert(DocumentModel(files: files, restoring: saved))
  }

  /// Returns `nil` if a later preview took over while this one was loading.
  func open(_ url: URL, asPreview: Bool = false) async throws -> DocumentModel? {
    lastPreview += 1
    let request = lastPreview
    if let tab = tab(for: url) {
      if !asPreview { tab.isPreview = false }
      select(tab)
      return tab
    }
    let path = url.canonicalPath
    let load = opening[path] ?? Task {
      let tab = DocumentModel(files: files)
      tab.modes = modes
      try await tab.open(url)
      return tab
    }
    opening[path] = load
    defer { opening[path] = nil }
    let tab = try await load.value
    // Only an untouched tab may be replaced, and its last keystrokes may not have been reported yet.
    for tab in tabs where tab.isPreview || tab.isBlank { await tab.refreshEditedState() }
    if asPreview, request != lastPreview { return nil }
    if !tabs.contains(where: { $0 === tab }) {
      tab.isPreview = asPreview
      insert(tab)
    } else if !asPreview {
      tab.isPreview = false
    }
    select(tab)
    return tab
  }

  private func insert(_ tab: DocumentModel) {
    tab.modes = modes
    // An unused empty tab, or the previous preview, makes way for the new one.
    let replaced = current?.isBlank == true && !tab.isBlank ? current : tab.isPreview ? tabs.first { $0.isPreview } : nil
    if let index = tabs.firstIndex(where: { $0 === replaced }) {
      tabs[index] = tab
    } else {
      let index = tabs.firstIndex { $0 === current }.map { $0 + 1 } ?? tabs.count
      tabs.insert(tab, at: index)
    }
    select(tab)
  }

  /// Closes the tab without asking about unsaved changes.
  func close(_ tab: DocumentModel) {
    guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
    tabs.remove(at: index)
    guard tab === current else { return }
    current = nil
    if let next = tabs[safe: index] ?? tabs.last { select(next) }
  }

  /// The current tab goes last. Closing it wakes its neighbour, which has to be one that stays open.
  func close(_ closing: [DocumentModel]) {
    let current = current
    for tab in closing where tab !== current { close(tab) }
    if let current, closing.contains(where: { $0 === current }) { close(current) }
  }

  func move(_ id: UUID, before target: UUID?) {
    guard id != target, let from = tabs.firstIndex(where: { $0.id == id }) else { return }
    let tab = tabs.remove(at: from)
    tabs.insert(tab, at: tabs.firstIndex { $0.id == target } ?? tabs.count)
  }

  /// Moves a tab past every tab whose middle the pointer has crossed.
  func drag(_ id: UUID, to x: CGFloat, positions: [UUID: ClosedRange<CGFloat>]) {
    guard let from = tabs.firstIndex(where: { $0.id == id }) else { return }
    func middle(_ tab: DocumentModel) -> CGFloat? { positions[tab.id].map { ($0.lowerBound + $0.upperBound) / 2 } }
    let left = tabs[..<from].firstIndex { middle($0).map { x < $0 } ?? false }
    let right = tabs[(from + 1)...].lastIndex { middle($0).map { x > $0 } ?? false }
    if let left { move(id, before: tabs[left].id) } else if let right { move(id, before: tabs[safe: right + 1]?.id) }
  }

  func selectNeighbor(offset: Int) {
    guard let index = tabs.firstIndex(where: { $0 === current }) else { return }
    select(tabs[(index + offset + tabs.count) % tabs.count])
  }
}

extension Array {
  subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// The find bar. One per window, applied to whichever tab is showing.
@Observable final class FindModel {
  private(set) var isVisible = false
  var isReplacing = false
  var text = "" { didSet { if text != oldValue { scheduleSearch() } } }
  var replacement = ""
  var options = SearchOptions() { didSet { if options != oldValue { search(selectingMatch: true) } } }
  /// Changes when the text field should take the focus and select its text.
  private(set) var focusRequest = 0

  @ObservationIgnored private weak var document: DocumentModel?
  @ObservationIgnored private var pending: Task<Void, Never>?

  func documentDidChange(to document: DocumentModel) {
    self.document = document
    if isVisible { search(selectingMatch: false) }
  }

  func show(replacing: Bool) async {
    let selected = await document?.bridge?.selectedText() ?? ""
    if !selected.isEmpty {
      text = options.isRegularExpression ? NSRegularExpression.escapedPattern(for: selected) : selected
    }
    isReplacing = replacing || (isVisible && isReplacing)
    isVisible = true
    focusRequest += 1
    search(selectingMatch: false)
  }

  func hide() {
    guard isVisible else { return }
    isVisible = false
    pending?.cancel()
    document?.bridge?.endSearch()
    document?.bridge?.webView.focus()
  }

  func find(next: Bool) async {
    guard isVisible, !text.isEmpty else { return await show(replacing: false) }
    // Going to the next match selects one anyway, so selecting here would skip the first.
    await finishPendingSearch(selectingMatch: false)
    guard let document, let bridge = document.bridge else { return }
    document.search = await bridge.find(next: next)
  }

  func replace(all: Bool) async {
    await finishPendingSearch(selectingMatch: true)
    guard let document, let bridge = document.bridge, document.search.count > 0, !document.isReadOnly else { return }
    document.search = await bridge.replace(with: replacement, options, all: all)
  }

  private func scheduleSearch() {
    pending?.cancel()
    pending = Task {
      do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
      await runSearch(selectingMatch: true)
    }
  }

  private func search(selectingMatch: Bool) {
    pending?.cancel()
    pending = Task { await runSearch(selectingMatch: selectingMatch) }
  }

  /// Typing and pressing Return at once must act on the new text.
  private func finishPendingSearch(selectingMatch: Bool) async {
    guard let task = pending else { return }
    task.cancel()
    await task.value
    await runSearch(selectingMatch: selectingMatch)
  }

  private func runSearch(selectingMatch: Bool) async {
    guard isVisible, let document, !Task.isCancelled else { return }
    try? await document.waitUntilAwake()
    guard !Task.isCancelled, let bridge = document.bridge else { return }
    let state = await bridge.search(text, options, selectingMatch: selectingMatch)
    guard !Task.isCancelled else { return }
    document.search = state
    pending = nil
  }
}

/// Searches every Markdown file in the window's folders.
@Observable final class FolderSearch {
  static let fileLimit = 100

  var query = SearchQuery("") { didSet { if query != oldValue { schedule() } } }
  private(set) var results: [FileMatches] = []
  private(set) var message: String?
  private(set) var isRunning = false
  private(set) var focusRequest = 0

  /// Set by the window, because the folders can change.
  @ObservationIgnored var folders: () -> [URL] = { [] }
  @ObservationIgnored private var task: Task<Void, Never>?

  func focus(on text: String) {
    if !text.isEmpty { query.text = text }
    focusRequest += 1
  }

  func foldersDidChange() { if !query.text.isEmpty { schedule() } }

  private func schedule() {
    task?.cancel()
    task = Task {
      do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
      await run()
    }
  }

  private func run() async {
    message = nil
    guard !query.text.isEmpty else {
      results = []
      isRunning = false
      return
    }
    isRunning = true
    var found: [String: FileMatches] = [:]
    // Two folders can contain the same file.
    func publish() { results = found.values.sorted { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending } }
    var problem: String?
    search: for folder in folders() {
      do {
        for try await file in Ripgrep.bundled.search(query, in: folder, scope: EditorOptions.searchScope) {
          found[file.url.canonicalPath] = file
          if found.count == 1 { publish() }
          if found.count == Self.fileLimit {
            problem = String(localized: "Only the first \(Self.fileLimit) files are shown.")
            break search
          }
        }
      } catch is CancellationError {
      } catch { problem = error.localizedDescription }
      if Task.isCancelled { return }
    }
    if Task.isCancelled { return }
    publish()
    isRunning = false
    message = problem ?? (found.isEmpty ? String(localized: "No results") : nil)
  }
}

extension Ripgrep {
  static let bundled = Ripgrep(executable: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/rg"))
}
