import CoreGraphics
import Foundation

/// Everything needed to bring the windows back after quitting or a crash.
public struct SavedSession: Codable, Equatable, Sendable {
  /// From back to front.
  public var windows: [SavedWindow]

  public init(windows: [SavedWindow]) { self.windows = windows }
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

  public init(frame: CGRect) { self.frame = frame }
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
    case .unreadable(let copy): "Your windows and unsaved changes couldn’t be restored. The file was kept at \(copy.path)."
    }
  }
}
