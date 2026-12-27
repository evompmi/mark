import Foundation
import MarkTextCore

/// Saves the windows and their unsaved text shortly after anything changes.
final class SessionKeeper {
  private let store: SessionStore
  private let capture: (_ discarded: Set<UUID>) async -> [SavedWindow]
  private var scheduled: Task<Void, Never>?
  private var lastSave: Task<Void, Never>?
  private var lastSaved: SavedSession?
  private var hasEnded = false

  init(store: SessionStore, capture: @escaping (_ discarded: Set<UUID>) async -> [SavedWindow]) {
    self.store = store
    self.capture = capture
  }

  /// Doesn't restart the wait, so steady typing can't postpone the save.
  func schedule() {
    guard scheduled == nil, !hasEnded else { return }
    scheduled = Task {
      do { try await Task.sleep(for: .seconds(1)) } catch { return }
      scheduled = nil
      await save()
    }
  }

  /// - Parameter discarded: Documents whose changes the user chose not to save.
  func save(discarding discarded: Set<UUID> = []) async {
    guard !hasEnded else { return }
    let previous = lastSave
    let save = Task {
      await previous?.value
      let windows = await capture(discarded)
      // The last window that was closed comes back at the next launch.
      guard !windows.isEmpty else { return }
      let session = SavedSession(windows: windows)
      guard session != lastSaved else { return }
      do {
        try await Task.detached { [store] in try store.save(session) }.value
        lastSaved = session
      } catch { NSLog("The session couldn’t be saved: \(error)") }
    }
    lastSave = save
    await save.value
  }

  /// Saves one last time. Closing the windows afterwards must not change the session.
  func end(discarding discarded: Set<UUID>) async {
    scheduled?.cancel()
    await save(discarding: discarded)
    hasEnded = true
  }
}
