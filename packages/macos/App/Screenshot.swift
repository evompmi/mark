import AppKit
import MarkTextCore

enum Screenshot {
  static var folder: URL { URL.applicationSupportDirectory.appending(path: "MarkText Native/screenshot", directoryHint: .isDirectory) }

  /// Lets the user select a part of the screen. Returns `nil` if they cancel.
  static func take() async throws -> URL? {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let time = Date.now.formatted(Date.VerbatimFormatStyle(
      format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\(minute: .twoDigits)-\(second: .twoDigits)",
      timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    let file = folder.appending(path: "\(time)-screenshot.png")
    _ = try await CommandLineTool.run(URL(filePath: "/usr/sbin/screencapture"), ["-i", file.path], timeout: .seconds(3600))
    return FileManager.default.fileExists(atPath: file.path) ? file : nil
  }
}
