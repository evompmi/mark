import Darwin
import Foundation
import Testing

@testable import MarkTextCore

struct SaveSafetyTests {
  let store = DocumentFileStore()
  let folder: TemporaryFolder

  init() throws { folder = try TemporaryFolder() }

  @Test func refusesToLoseCharactersAndKeepsTheOriginal() async throws {
    let file = try folder.write("Original", to: "a.md")
    let error = await #expect(throws: DocumentFileError.self) {
      try await store.save("Café 😀😀 漢字", to: file, format: DocumentFormat(encoding: TextEncoding("cp1252")))
    }
    #expect(error == .encodingLoss(encoding: "Western (Windows 1252)", characters: ["😀", "漢", "字"]))
    #expect(try String(contentsOf: file, encoding: .utf8) == "Original")
    #expect(try folder.contents() == ["a.md"])
  }

  @Test func doesNotCreateFoldersForARefusedSave() async throws {
    let file = folder.url.appendingPathComponent("new/a.md")
    await #expect(throws: DocumentFileError.self) {
      try await store.save("😀", to: file, format: DocumentFormat(encoding: TextEncoding("cp1252")))
    }
    #expect(try folder.contents().isEmpty)
  }

  @Test func createsMissingFoldersAndLeavesNoTemporaryFiles() async throws {
    let file = folder.url.appendingPathComponent("new/deep/a.md")
    try await store.save("one", to: file, format: DocumentFormat())
    try await store.save("two", to: file, format: DocumentFormat())
    #expect(try String(contentsOf: file, encoding: .utf8) == "two")
    #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["a.md"])
  }

  @Test func refusesToOverwriteAnotherAppsChange() async throws {
    let file = try folder.write("mine", to: "a.md")
    let document = try await store.load(file)
    try Data("theirs".utf8).write(to: file)
    await #expect(throws: DocumentFileError.changedOnDisk) {
      try await store.save("mine, edited", to: file, format: document.format, replacing: document.fingerprint)
    }
    #expect(try String(contentsOf: file, encoding: .utf8) == "theirs")
  }

  @Test func consecutiveSavesDoNotLookLikeAConflict() async throws {
    let file = try folder.write("0", to: "a.md")
    let document = try await store.load(file)
    let first = try await store.save("1", to: file, format: document.format, replacing: document.fingerprint)
    try await store.save("2", to: file, format: document.format, replacing: first)
    #expect(try String(contentsOf: file, encoding: .utf8) == "2")
  }

  @Test func recreatesADeletedFile() async throws {
    let file = try folder.write("text", to: "a.md")
    let document = try await store.load(file)
    try FileManager.default.removeItem(at: file)
    try await store.save("text", to: file, format: document.format, replacing: document.fingerprint)
    #expect(try String(contentsOf: file, encoding: .utf8) == "text")
  }

  @Test func keepsPermissionsAndFinderTags() async throws {
    let file = try folder.write("a", to: "a.md")
    #expect(chmod(file.path, 0o640) == 0)
    #expect(setxattr(file.path, "com.example.tag", "blue", 4, 0, 0) == 0)
    try await store.save("b", to: file, format: DocumentFormat())
    var info = stat()
    #expect(stat(file.path, &info) == 0)
    #expect(info.st_mode & 0o777 == 0o640)
    #expect(getxattr(file.path, "com.example.tag", nil, 0, 0, 0) == 4)
  }

  @Test func writesThroughASymbolicLink() async throws {
    let file = try folder.write("a", to: "real.md")
    let link = folder.url.appendingPathComponent("link.md")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    try await store.save("b", to: link, format: DocumentFormat())
    #expect(try String(contentsOf: file, encoding: .utf8) == "b")
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == file.path)
  }

  @Test func refusesToReplaceAReadOnlyFile() async throws {
    let file = try folder.write("a", to: "a.md")
    #expect(chmod(file.path, 0o444) == 0)
    await #expect(throws: CocoaError.self) { try await store.save("b", to: file, format: DocumentFormat()) }
    #expect(try String(contentsOf: file, encoding: .utf8) == "a")
    #expect(try folder.contents() == ["a.md"])
  }

  @Test func opensAnyBytesWithoutLosingThem() async throws {
    let everyByte = Data((0...255).map(UInt8.init) + (0...255).reversed().map(UInt8.init))
    let file = try folder.write(everyByte, to: "a.md")
    var document = try await store.load(file)
    document.format.trailingNewline = .untouched
    try await store.save(document.text, to: file, format: document.format)
    #expect(try Data(contentsOf: file) == everyByte)
  }

  @Test(arguments: TextEncoding.displayNames.keys.sorted())
  func everyMenuEncodingIsAvailable(_ name: String) {
    #expect(TextEncoding(name).isSupported)
    #expect(TextEncoding(name).encode("plain ASCII").flatMap(TextEncoding(name).decode) == "plain ASCII")
  }

  @Test func encodesCharactersOutsideTheBasicPlaneInGB18030() {
    #expect(TextEncoding("gb18030").encode("😀").map { [UInt8]($0) } == [0x94, 0x39, 0xFC, 0x36])
    #expect(TextEncoding("gb18030").decode(Data([0x94, 0x39, 0xFC, 0x36])) == "😀")
  }
}
