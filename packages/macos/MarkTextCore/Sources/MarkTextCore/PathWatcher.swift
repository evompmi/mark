import CoreServices
import Foundation

/// Reports changes to a file, or to everything inside a folder, until it is released.
///
/// Watching a path rather than an open file keeps working when apps save by replacing the file.
@MainActor public final class PathWatcher {
  private let stream: FSEventStreamRef
  private let receiver: Unmanaged<Receiver>

  /// - Parameter onChange: Receives canonical paths (see `URL.canonicalPath`) that changed. A folder
  ///   in the list means that anything inside it may have changed.
  public init?(_ url: URL, onChange: @escaping @MainActor ([String]) -> Void) {
    receiver = Unmanaged.passRetained(Receiver(onChange))
    var context = FSEventStreamContext(version: 0, info: receiver.toOpaque(), retain: nil, release: nil, copyDescription: nil)
    let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
    guard
      let stream = FSEventStreamCreate(
        nil,
        { _, info, _, paths, _, _ in
          let receiver = Unmanaged<Receiver>.fromOpaque(info!).takeUnretainedValue()
          let paths = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
          MainActor.assumeIsolated { receiver.onChange(paths.map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 }) }
        },
        &context, [url.canonicalPath] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2,
        FSEventStreamCreateFlags(flags))
    else {
      receiver.release()
      return nil
    }
    self.stream = stream
    FSEventStreamSetDispatchQueue(stream, .main)
    FSEventStreamStart(stream)
  }

  isolated deinit {
    FSEventStreamStop(stream)
    FSEventStreamInvalidate(stream)
    FSEventStreamRelease(stream)
    receiver.release()
  }

  private final class Receiver {
    let onChange: @MainActor ([String]) -> Void
    init(_ onChange: @escaping @MainActor ([String]) -> Void) { self.onChange = onChange }
  }
}
