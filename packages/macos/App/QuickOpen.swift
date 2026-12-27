import Foundation
import MarkTextCore
import Observation

/// Finds a file by name among recent files, open tabs and the window's folders.
@Observable final class QuickOpenModel: PaletteModel {
  struct Item: Identifiable, Equatable {
    var url: URL
    var isRecent: Bool
    var id: String { url.path }
  }

  var text = "" { didSet { update() } }
  private(set) var items: [Item] = []
  private(set) var isLoading = false
  var selection = 0
  let prompt = String(localized: "Open a file by name")
  var emptyTitle: String { text.isEmpty ? String(localized: "No Recent Files") : String(localized: "No Results") }
  private let recent: [URL]
  private let open: (URL) -> Void
  private var files: [URL] = []

  static let resultLimit = 50

  init(recent: [URL], folders: [URL], open: @escaping (URL) -> Void = { _ in }) {
    self.open = open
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

  var rows: [PaletteRow] {
    items.map {
      PaletteRow(
        id: $0.id, symbol: $0.isRecent ? "clock" : "doc.text", title: $0.url.lastPathComponent,
        detail: ($0.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
    }
  }

  func choose(_ index: Int) -> PaletteChoice {
    guard let url = items[safe: index]?.url else { return .stay }
    return .close { [open] in open(url) }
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
}
