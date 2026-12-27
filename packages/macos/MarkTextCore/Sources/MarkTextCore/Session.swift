import CoreGraphics
import Foundation

/// Everything needed to bring the windows back after quitting or a crash.
public struct SavedSession: Codable, Equatable, Sendable {
  /// From back to front.
  public var windows: [SavedWindow]

  public init(windows: [SavedWindow]) { self.windows = windows }

  /// What to open at launch. Unsaved text always comes back, whatever the user prefers.
  public func applying(_ options: RestoreOptions) -> SavedSession {
    var windows = windows
    switch options.action {
    case .restoreAll: break
    case .restoreLastWindow:
      windows = windows.enumerated().compactMap { index, window in
        index == windows.count - 1 ? window : window.keeping { $0.draft != nil }
      }
    case .openLastFolder:
      let last = windows.lastIndex { !$0.folders.isEmpty }
      windows = windows.enumerated().compactMap { index, window in
        index == last ? window : window.keeping { $0.draft != nil }
      }
    case .blank, .folder: windows = windows.compactMap { $0.keeping { $0.draft != nil } }
    }
    for index in windows.indices {
      if !options.tabs { windows[index].tabs.removeAll { $0.draft == nil } }
      if !options.positions { for tab in windows[index].tabs.indices { windows[index].tabs[tab].view = nil } }
      if !options.layout {
        windows[index].frame = .zero
        windows[index].expandedFolders = windows[index].folders
        windows[index].outlineWidth = nil
        if windows[index].folders.isEmpty { windows[index].sidebarWidth = nil }
      }
    }
    return SavedSession(windows: windows.filter { !$0.tabs.isEmpty || !$0.folders.isEmpty })
  }
}

public struct RestoreOptions: Equatable, Sendable {
  public enum Action: String, Sendable { case restoreAll, restoreLastWindow, openLastFolder, folder, blank }

  public var action = Action.restoreAll
  public var layout = true
  public var tabs = true
  public var positions = true

  public init() {}
}

public struct SavedWindow: Codable, Equatable, Sendable {
  public var frame: CGRect
  public var tabs: [SavedTab] = []
  public var currentTab: UUID?
  public var folders: [URL] = []
  public var expandedFolders: [URL] = []
  /// `nil` while the panel is hidden.
  public var sidebarWidth: Double?
  public var outlineWidth: Double?
  public var showsTabBar = true
  // Added later: these must stay optional, or older session files can't be read.
  public var isTypewriter: Bool?
  public var isFocused: Bool?
  public var isSource: Bool?

  public init(frame: CGRect) { self.frame = frame }

  /// The window with only some of its tabs and no folders, or `nil` if no tab is left.
  fileprivate func keeping(_ isKept: (SavedTab) -> Bool) -> SavedWindow? {
    var window = self
    window.tabs = tabs.filter(isKept)
    window.folders = []
    return window.tabs.isEmpty ? nil : window
  }
}

public struct SavedTab: Codable, Equatable, Sendable {
  public var id: UUID
  public var url: URL?
  public var isPreview = false
  public var isReadOnly = false
  /// Caret, scroll position and folded headings, in the editor page's own format.
  public var view: String?
  /// `nil` when the file on disk has everything.
  public var draft: SavedDraft?

  public init(id: UUID, url: URL?) {
    self.id = id
    self.url = url
  }
}

/// A document with unsaved changes.
public struct SavedDraft: Codable, Equatable, Sendable {
  public var markdown: String
  public var format: DocumentFormat
  /// The last saved version: as it is in the file, and as the editor writes it.
  public var savedText: String
  public var savedMarkdown: String
  public var savedFormat: DocumentFormat
  public var fingerprint: DiskFingerprint?

  public init(
    markdown: String, format: DocumentFormat, savedText: String, savedMarkdown: String, savedFormat: DocumentFormat,
    fingerprint: DiskFingerprint?
  ) {
    self.markdown = markdown
    self.format = format
    self.savedText = savedText
    self.savedMarkdown = savedMarkdown
    self.savedFormat = savedFormat
    self.fingerprint = fingerprint
  }
}

/// Keeps the session in a single file that is replaced as a whole, so a crash while saving leaves
/// the previous version intact.
public struct SessionStore: Sendable {
  public let file: URL

  public init(file: URL) { self.file = file }

  /// Returns `nil` if nothing was saved. An unreadable file is moved aside, because it can contain
  /// unsaved text, and the error names its new place.
  public func load() throws -> SavedSession? {
    guard FileManager.default.fileExists(atPath: file.path) else { return nil }
    do { return try JSONDecoder().decode(SavedSession.self, from: Data(contentsOf: file)) } catch {
      let copy = file.deletingLastPathComponent().appendingPathComponent("Damaged session \(UUID().uuidString).json")
      try FileManager.default.moveItem(at: file, to: copy)
      throw SessionError.unreadable(copy)
    }
  }

  public func save(_ session: SavedSession) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(session).write(to: file, options: .atomic)
  }
}

public enum SessionError: LocalizedError {
  case unreadable(URL)

  public var errorDescription: String? {
    switch self {
    case .unreadable(let copy): String(localized: "Your windows and unsaved changes couldn’t be restored. The file was kept at \(copy.path).")
    }
  }
}
