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
  private let recent: [Candidate]
  private let open: (URL) -> Void
  private var files: [Candidate] = []

  static let resultLimit = 50

  init(recent: [URL], folders: [URL], open: @escaping (URL) -> Void = { _ in }) {
    self.open = open
    var seen: Set<String> = []
    self.recent = recent.filter { seen.insert($0.path).inserted }.map(Candidate.init)
    update()
    guard !folders.isEmpty else { return }
    isLoading = true
    Task {
      var found: [Candidate] = []
      // Two folders can contain the same file.
      var paths: Set<String> = []
      for folder in folders {
        do {
          for try await url in Ripgrep.bundled.files(in: folder, scope: EditorOptions.searchScope) {
            if paths.insert(url.path).inserted { found.append(Candidate(url)) }
          }
        } catch {}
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
      items = recent.map { Item(url: $0.url, isRecent: true) }
      return
    }
    let ranked = Self.rank(recent, for: text).map { Item(url: $0, isRecent: true) }
    let known = Set(ranked.map(\.id))
    let others = Self.rank(files, for: text).lazy.map { Item(url: $0, isRecent: false) }.filter { !known.contains($0.id) }
    items = Array((ranked + others.prefix(Self.resultLimit)).prefix(Self.resultLimit))
  }

  /// A file with everything that ranking compares, prepared once instead of for every key.
  struct Candidate {
    let url: URL
    let nameLength: Int
    fileprivate let name: String
    fileprivate let path: String

    init(_ url: URL) {
      self.url = url
      nameLength = url.lastPathComponent.count
      name = QuickOpenModel.folded(url.lastPathComponent)
      path = QuickOpenModel.folded(url.path)
    }
  }

  /// Compared byte by byte, so differently composed characters have to be made equal first.
  private static func folded(_ text: String) -> String {
    var folded = text.lowercased().precomposedStringWithCanonicalMapping
    folded.makeContiguousUTF8()
    return folded
  }

  /// Best matches first: names that start with the text, then names that contain it, then paths,
  /// then names with the same letters in order. `*` stands for anything.
  static func rank(_ files: [Candidate], for text: String) -> [URL] {
    let query = folded(text)
    let parts = query.split(separator: "*").map { Array($0.utf8) }
    let hasWildcard = query.contains("*")
    let searchesPath = query.contains("/")
    func score(_ file: Candidate) -> Int? {
      if hasWildcard { return (searchesPath ? file.path : file.name).contains(inOrder: parts) ? 1 : nil }
      if file.name.contains(inOrder: parts) { return file.name.utf8.starts(with: query.utf8) ? 0 : 1 }
      if file.path.contains(inOrder: parts) { return 2 }
      var rest = query.unicodeScalars[...]
      for scalar in file.name.unicodeScalars where scalar == rest.first { rest.removeFirst() }
      return rest.isEmpty ? 3 : nil
    }
    // Sorting plain numbers is much faster than moving the files around.
    return files.indices.compactMap { index in score(files[index]).map { ($0, files[index].nameLength, index) } }
      .sorted { $0 < $1 }
      .map { files[$0.2].url }
  }
}

extension String {
  /// Whether all parts occur, one after the other. Much faster than `contains` and `Regex`, which go
  /// character by character.
  fileprivate func contains(inOrder parts: [[UInt8]]) -> Bool {
    var text = self
    return text.withUTF8 { bytes in
      var rest = UnsafeRawBufferPointer(bytes)
      for part in parts {
        guard let start = rest.baseAddress, let found = memmem(start, rest.count, part, part.count) else { return false }
        rest = UnsafeRawBufferPointer(rebasing: rest[(UnsafeRawPointer(found) - start + part.count)...])
      }
      return true
    }
  }
}
