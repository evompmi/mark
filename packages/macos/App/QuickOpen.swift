import AppKit
import MarkTextCore
import SwiftUI

/// Finds a file by name among recent files, open tabs and the window's folders.
@Observable final class QuickOpenModel {
  struct Item: Identifiable, Equatable {
    var url: URL
    var isRecent: Bool
    var id: String { url.path }
  }

  var text = "" { didSet { update() } }
  private(set) var items: [Item] = []
  private(set) var isLoading = false
  var selection = 0
  private let recent: [URL]
  private var files: [URL] = []

  static let resultLimit = 50

  init(recent: [URL], folders: [URL]) {
    var seen: Set<String> = []
    self.recent = recent.filter { seen.insert($0.path).inserted }
    update()
    guard !folders.isEmpty else { return }
    isLoading = true
    Task {
      var found: [URL] = []
      for folder in folders {
        do { for try await url in Ripgrep.bundled.files(in: folder, scope: EditorOptions.searchScope) { found.append(url) } } catch {}
      }
      files = found
      isLoading = false
      update()
    }
  }

  private func update() {
    selection = 0
    guard !text.isEmpty else {
      items = recent.map { Item(url: $0, isRecent: true) }
      return
    }
    let ranked = Self.rank(recent, for: text).map { Item(url: $0, isRecent: true) }
    var seen = Set(ranked.map(\.id))
    items = Array((ranked + Self.rank(files, for: text).map { Item(url: $0, isRecent: false) }.filter { seen.insert($0.id).inserted }).prefix(Self.resultLimit))
  }

  /// Best matches first: names that start with the text, then names that contain it, then paths,
  /// then names with the same letters in order. `*` stands for anything.
  static func rank(_ urls: [URL], for text: String) -> [URL] {
    let query = text.lowercased()
    let pattern = query.contains("*") ? try? Regex(query.split(separator: "*", omittingEmptySubsequences: false).map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: ".*")) : nil
    func score(_ url: URL) -> Int? {
      let name = url.lastPathComponent.lowercased()
      if let pattern { return (query.contains("/") ? url.path.lowercased() : name).firstMatch(of: pattern) == nil ? nil : 1 }
      if name.hasPrefix(query) { return 0 }
      if name.contains(query) { return 1 }
      if url.path.lowercased().contains(query) { return 2 }
      var rest = query[...]
      for character in name where character == rest.first { rest.removeFirst() }
      return rest.isEmpty ? 3 : nil
    }
    return urls.compactMap { url in score(url).map { (url, $0) } }
      .sorted { ($0.1, $0.0.lastPathComponent.count) < ($1.1, $1.0.lastPathComponent.count) }
      .map(\.0)
  }

  func moveSelection(by offset: Int) {
    if !items.isEmpty { selection = (selection + offset + items.count) % items.count }
  }
}

final class QuickOpenPanel: NSPanel {
  private static var current: QuickOpenPanel?

  static func show(over window: NSWindow, recent: [URL], folders: [URL], open: @escaping (URL) -> Void) {
    current?.close()
    let model = QuickOpenModel(recent: recent, folders: folders)
    let panel = QuickOpenPanel(
      contentRect: NSRect(x: 0, y: 0, width: 560, height: 380), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.isReleasedWhenClosed = false
    panel.contentViewController = NSHostingController(
      rootView: QuickOpenView(model: model) { url in
        panel.close()
        if let url { open(url) }
      })
    panel.setContentSize(NSSize(width: 560, height: 380))
    let frame = window.frame
    panel.setFrameOrigin(NSPoint(x: frame.midX - 280, y: max(frame.minY, frame.maxY - 480)))
    window.addChildWindow(panel, ordered: .above)
    panel.makeKeyAndOrderFront(nil)
    current = panel
  }

  override var canBecomeKey: Bool { true }

  override func resignKey() {
    super.resignKey()
    close()
  }

  override func close() {
    if Self.current === self { Self.current = nil }
    parent?.removeChildWindow(self)
    super.close()
  }
}

private struct QuickOpenView: View {
  @Bindable var model: QuickOpenModel
  /// Receives `nil` when the user cancels.
  let finish: (URL?) -> Void
  @FocusState private var isFocused: Bool

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        TextField("Open a file by name", text: $model.text)
          .textFieldStyle(.plain)
          .font(.title3)
          .focused($isFocused)
          .onSubmit { if let item = model.items[safe: model.selection] { finish(item.url) } }
          .onKeyPress(.downArrow) { model.moveSelection(by: 1); return .handled }
          .onKeyPress(.upArrow) { model.moveSelection(by: -1); return .handled }
        if model.isLoading { ProgressView().controlSize(.small) }
      }
      .padding(14)
      Divider()
      if model.items.isEmpty {
        ContentUnavailableView(model.text.isEmpty ? "No Recent Files" : "No Results", systemImage: "doc.text.magnifyingglass")
      } else {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                row(item, isSelected: index == model.selection).id(index).onTapGesture { finish(item.url) }
              }
            }
            .padding(6)
          }
          .onChange(of: model.selection) { _, index in proxy.scrollTo(index) }
        }
      }
    }
    .ignoresSafeArea()
    .onExitCommand { finish(nil) }
    .onAppear { isFocused = true }
  }

  private func row(_ item: QuickOpenModel.Item, isSelected: Bool) -> some View {
    HStack {
      Image(systemName: item.isRecent ? "clock" : "doc.text").foregroundStyle(.secondary)
      Text(item.url.lastPathComponent).lineLimit(1)
      Text((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
        .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 5)
    .background(isSelected ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
  }
}
