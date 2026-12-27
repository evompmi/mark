import Darwin
import Foundation

enum AtomicFile {
  /// Writes a temporary file next to the target, forces it to disk, then renames it into place.
  /// Permissions, access control lists and extended attributes such as Finder tags are kept.
  /// Missing parent folders are created. `target` must not be a symbolic link, or the link
  /// itself would be replaced.
  static func write(_ data: Data, to target: URL) throws {
    let directory = target.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    var info = stat()
    let targetExists = lstat(target.path, &info) == 0
    if targetExists {
      guard info.st_mode & S_IFMT == S_IFREG else { throw DocumentFileError.notARegularFile }
      // A rename only needs a writable folder, so it would silently replace a protected file.
      guard access(target.path, W_OK) == 0 else { throw posixError(target) }
    }

    let temporary = directory.appendingPathComponent(".\(target.lastPathComponent.prefix(100)).\(UUID().uuidString).tmp")
    let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, 0o666)
    guard descriptor >= 0 else { throw posixError(temporary) }
    var isFinished = false
    defer {
      close(descriptor)
      if !isFinished { unlink(temporary.path) }
    }

    try FileHandle(fileDescriptor: descriptor, closeOnDealloc: false).write(contentsOf: data)
    if targetExists {
      let source = open(target.path, O_RDONLY)
      guard source >= 0 else { throw posixError(target) }
      defer { close(source) }
      // Volumes without extended attributes report an error here; the text still matters more.
      _ = fcopyfile(source, descriptor, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_XATTR))
      _ = fchown(descriptor, info.st_uid, info.st_gid)
      guard fchmod(descriptor, info.st_mode & 0o7777) == 0 else { throw posixError(target) }
    }
    // F_FULLFSYNC also flushes the drive's own cache. Network volumes don't support it.
    guard fcntl(descriptor, F_FULLFSYNC) == 0 || fsync(descriptor) == 0 else { throw posixError(temporary) }
    guard rename(temporary.path, target.path) == 0 else { throw posixError(target) }
    isFinished = true
  }

  private static func posixError(_ url: URL) -> CocoaError {
    let code = POSIXError.Code(rawValue: errno) ?? .EIO
    let kind: CocoaError.Code = switch code {
    case .EACCES, .EPERM: .fileWriteNoPermission
    case .ENOSPC: .fileWriteOutOfSpace
    case .EROFS: .fileWriteVolumeReadOnly
    default: .fileWriteUnknown
    }
    return CocoaError(kind, userInfo: [NSFilePathErrorKey: url.path, NSUnderlyingErrorKey: POSIXError(code)])
  }
}
