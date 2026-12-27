import Foundation
import Testing

@testable import MarkTextCore

/// One file opened and saved by MarkText's own code. The script that made
/// them needs MarkText's Electron code; the Git history has both (`Tools/generate-file-fixtures.ts`).
struct MarkTextCase: Decodable, CustomTestStringConvertible, Sendable {
  let name, eol, text, encoding: String
  let normalize, bom, mixed: Bool
  let trim: Int
  let input, savedUnchanged, savedEdited: Data

  var testDescription: String { "\(name), eol \(eol), normalize \(normalize), trim \(trim)" }

  static let all: [MarkTextCase] = {
    let url = Bundle.module.url(forResource: "marktext-files", withExtension: "json", subdirectory: "Fixtures")!
    return try! JSONDecoder().decode([MarkTextCase].self, from: Data(contentsOf: url))
  }()
}

@Test(arguments: MarkTextCase.all)
func savesTheSameBytesAsMarkText(_ sample: MarkTextCase) async throws {
  let folder = try TemporaryFolder()
  let file = try folder.write(sample.input, to: "a.md")
  var options = LoadOptions()
  options.preferredLineEnding = try #require(LineEnding(rawValue: sample.eol))
  options.normalizeLineEndings = sample.normalize
  options.trailingNewline = try #require(TrailingNewline(rawValue: sample.trim))

  let store = DocumentFileStore()
  let document = try await store.load(file, options: options)
  // Swift's == ignores Unicode normalization, so compare bytes.
  #expect(Data(document.text.utf8) == Data(sample.text.utf8))
  #expect(document.format.encoding == TextEncoding(sample.encoding, hasBOM: sample.bom))
  #expect(document.hadMixedLineEndings == sample.mixed)

  let newline = document.format.trailingNewline
  try await store.save(newline.apply(to: document.text), to: file, format: document.format)
  #expect(try Data(contentsOf: file) == sample.savedUnchanged)
  try await store.save(newline.apply(to: document.text + "x\n\n"), to: file, format: document.format)
  #expect(try Data(contentsOf: file) == sample.savedEdited)
}
