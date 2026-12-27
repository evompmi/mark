import Foundation
import Testing

@testable import MarkTextCore

@Suite struct CommandLineRequestTests {
  private let root = URL(filePath: "/usr", directoryHint: .isDirectory)
  private func parse(_ arguments: String...) throws -> CommandLineRequest { try .parse(arguments, in: root) }

  @Test func readsOptionsAndPaths() throws {
    #expect(try parse() == .open([], newWindow: false, readOnly: false))
    #expect(try parse("-n", "bin", "--read-only") == .open([URL(filePath: "/usr/bin").standardizedFileURL], newWindow: true, readOnly: true))
    #expect(try parse("file:///usr/bin/../lib") == .open([URL(filePath: "/usr/lib").standardizedFileURL], newWindow: false, readOnly: false))
    #expect(try parse("--help", "x") == .help && parse("--version") == .version)
  }

  @Test func reportsMistakes() {
    #expect(throws: ToolError.self) { try parse("--nonsense") }
    #expect(throws: ToolError.self) { try parse("not there.md") }
    #expect(throws: ToolError.self) { try parse("--", "--help") }
  }
}
