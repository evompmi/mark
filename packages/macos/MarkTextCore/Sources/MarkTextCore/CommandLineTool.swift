import Foundation

public struct ToolError: LocalizedError, Equatable {
  public var message: String
  public var errorDescription: String? { message }

  public init(message: String) { self.message = message }
}

/// Finds and runs programs that the user installed, such as Pandoc.
public enum CommandLineTool {
  public struct Output: Sendable {
    public var status: Int32
    public var output: String
    public var errors: String
  }

  /// Where package managers put programs. Apps don't get the `PATH` from the user's shell.
  static let commonFolders: [String] =
    ["/opt/homebrew/bin", "/usr/local/bin", "/usr/local/lib/node_modules/.bin", "/usr/bin", "/bin", "/Library/TeX/texbin"]
    + ["Library/pnpm", ".local/bin", ".volta/bin", ".bun/bin", ".yarn/bin", ".npm-global/bin", ".npm/bin"].map { NSHomeDirectory() + "/" + $0 }

  /// The folders from the user's login shell, which is asked once.
  private static let shellFolders = Task { await readShellFolders() }

  public static func find(_ name: String) async -> URL? {
    if let found = locate(name, in: commonFolders) { return found }
    return locate(name, in: await shellFolders.value)
  }

  static func locate(_ name: String, in folders: [String]) -> URL? {
    guard !name.isEmpty, !name.contains("/") else { return nil }
    return folders.map { URL(filePath: $0).appending(path: name) }.first(where: isExecutable)
  }

  public static func isExecutable(_ url: URL) -> Bool {
    var isFolder: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && !isFolder.boolValue
      && FileManager.default.isExecutableFile(atPath: url.path)
  }

  private static func readShellFolders() async -> [String] {
    let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    // Startup files can print anything, so the answer is between two marks.
    let script = "echo __MARKTEXT_BEGIN__; printenv PATH; echo __MARKTEXT_END__"
    guard shell.hasPrefix("/"), let result = try? await run(URL(filePath: shell), ["-ilc", script], timeout: .seconds(5), searchPath: []),
      let begin = result.output.range(of: "__MARKTEXT_BEGIN__", options: .backwards),
      let end = result.output.range(of: "__MARKTEXT_END__", range: begin.upperBound..<result.output.endIndex)
    else { return [] }
    return result.output[begin.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":").map(String.init)
      .filter { $0.hasPrefix("/") }
  }

  public static func run(
    _ program: URL, _ arguments: [String], input: String = "", in folder: URL? = nil, timeout: Duration = .seconds(120)
  ) async throws -> Output {
    try await run(program, arguments, input: input, in: folder, timeout: timeout, searchPath: commonFolders + shellFolders.value)
  }

  private static func run(
    _ program: URL, _ arguments: [String], input: String = "", in folder: URL? = nil, timeout: Duration, searchPath: [String]
  ) async throws -> Output {
    // Files instead of pipes: a pipe stays open as long as any program that was started in the
    // background holds it.
    let files = FileManager.default.temporaryDirectory.appending(path: "marktext-tool-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: files) }
    let (inputFile, outputFile, errorFile) = (files.appending(path: "in"), files.appending(path: "out"), files.appending(path: "err"))
    try Data(input.utf8).write(to: inputFile)
    try Data().write(to: outputFile)
    try Data().write(to: errorFile)

    let process = Process()
    process.executableURL = program
    process.arguments = arguments
    process.currentDirectoryURL = folder
    process.standardInput = try FileHandle(forReadingFrom: inputFile)
    process.standardOutput = try FileHandle(forWritingTo: outputFile)
    process.standardError = try FileHandle(forWritingTo: errorFile)
    if !searchPath.isEmpty {
      var environment = ProcessInfo.processInfo.environment
      // A program can need others from the same place, such as Node.
      environment["PATH"] = ([program.deletingLastPathComponent().path] + searchPath).joined(separator: ":")
      process.environment = environment
    }
    let (ended, continuation) = AsyncStream<Void>.makeStream()
    process.terminationHandler = { _ in continuation.finish() }
    try process.run()
    let watchdog = Task {
      try await Task.sleep(for: timeout)
      process.terminate()
      try await Task.sleep(for: .seconds(1))
      kill(process.processIdentifier, SIGKILL)
    }
    for await _ in ended {}
    let wasTerminated = process.terminationReason == .uncaughtSignal
    watchdog.cancel()
    func text(_ file: URL) -> String { (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    if wasTerminated { throw ToolError(message: String(localized: "“\(program.lastPathComponent)” stopped before it was done.")) }
    return Output(status: process.terminationStatus, output: text(outputFile), errors: text(errorFile))
  }
}
