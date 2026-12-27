import Foundation
import Testing

@testable import MarkTextCore

@Suite struct ToolTests {
  let folder = FileManager.default.temporaryDirectory.appending(path: "tool-\(UUID().uuidString)")
  init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

  private func script(_ name: String, _ text: String) throws -> URL {
    let url = folder.appending(path: name)
    try Data("#!/bin/sh\n\(text)\n".utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
  }

  @Test func runsWithInputAndReportsErrors() async throws {
    let result = try await CommandLineTool.run(try script("a", "cat; echo \"$1\" >&2; pwd; exit 3"), ["a \"b\" $c"], input: "hi\n", in: folder)
    #expect(result.status == 3 && result.errors == "a \"b\" $c\n")
    #expect(result.output.hasPrefix("hi\n") && result.output.contains(folder.lastPathComponent))
  }

  @Test func stopsAProgramThatHangs() async throws {
    let program = try script("a", "exec sleep 30")
    let start = ContinuousClock.now
    await #expect(throws: ToolError.self) { try await CommandLineTool.run(program, [], timeout: .milliseconds(200)) }
    #expect(ContinuousClock.now - start < .seconds(5))
  }

  @Test func doesNotWaitForBackgroundPrograms() async throws {
    let start = ContinuousClock.now
    #expect(try await CommandLineTool.run(try script("a", "sleep 5 & echo done"), []).output == "done\n")
    #expect(ContinuousClock.now - start < .seconds(4))
  }

  @Test func findsOnlyPlainNames() async {
    #expect(await CommandLineTool.find("ls")?.path == "/bin/ls")
    #expect(CommandLineTool.locate("../bin/ls", in: ["/usr"]) == nil && CommandLineTool.locate("", in: ["/bin"]) == nil)
    #expect(CommandLineTool.locate("bin", in: ["/usr"]) == nil)
  }

  // MARK: Pandoc

  @Test func choosesTheReaderAsMarkTextDoes() {
    var syntax = Pandoc.Syntax()
    let gfm = ["alerts": true, "tex_math_gfm": true, "pipe_tables": true], markdown = ["fancy_lists": true, "pipe_tables": false, "smart": true, "startnum": true]
    #expect(Pandoc.reader(syntax, gfm: gfm, markdown: markdown) == "gfm-alerts-tex_math_gfm")
    #expect(Pandoc.reader(syntax, gfm: nil, markdown: nil) == "gfm")
    syntax.superSubScript = true
    syntax.footnotes = false
    syntax.mathDollars = false
    #expect(Pandoc.reader(syntax, gfm: nil, markdown: nil) == "gfm+superscript+subscript-footnotes-tex_math_dollars")
    syntax.mathSingleBackslash = true
    #expect(Pandoc.reader(syntax, gfm: gfm, markdown: markdown) == "markdown-fancy_lists+pipe_tables-smart")
    #expect(Pandoc.reader(syntax, gfm: nil, markdown: nil) == "markdown-tex_math_dollars+tex_math_single_backslash")
  }

  @Test func copiesPicturesOnlyIfAllCanBeFound() {
    let (a, b) = (URL(filePath: "/a"), URL(filePath: "/b"))
    #expect(Pandoc.shouldCopyPictures(["x.png"], from: a, to: b))
    #expect(!Pandoc.shouldCopyPictures(["x.png"], from: a, to: URL(filePath: "/a/")))
    #expect(!Pandoc.shouldCopyPictures(["x.png", "https://e.com/y.png"], from: a, to: b))
    #expect(Pandoc.shouldCopyPictures(["/x.png"], from: nil, to: b) && !Pandoc.shouldCopyPictures(["x.png"], from: nil, to: b))
  }

  @Test func callsPandoc() async throws {
    // Stands in for Pandoc: writes its arguments and input to the file after `-o`.
    let program = try script("pandoc", """
      case "$*" in
        --list*) echo "+alerts"; exit 0 ;;
        *"-t json"*) echo '{"blocks":[{"t":"Para","c":[{"t":"Image","c":[["",[],[]],[],["x.png",""]]}]}]}'; exit 0 ;;
        *"-t markdown"*) echo "from $2"; exit 0 ;;
      esac
      all="$*"; while [ "$1" != "-o" ]; do shift; done
      { echo "$all"; pwd; cat; } > "$2"; echo "a warning" >&2
      """)
    let pandoc = Pandoc(program: program)
    let source = folder.appending(path: "source"), target = folder.appending(path: "target")
    for folder in [source, target] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    func convert(_ id: String) async throws -> String {
      let format = Pandoc.formats.first { $0.id == id }!, file = target.appending(path: "o.\(format.fileExtension)")
      let warnings = try await pandoc.convert("# hi\n", to: format, at: file, title: "T: x", language: "en", from: source, syntax: .init())
      #expect(warnings == ["a warning"])
      return try String(contentsOf: file, encoding: .utf8)
    }
    let word = try await convert("docx")
    #expect(word.hasPrefix("-f gfm-alerts -t docx -s --metadata=lang:en -o /") && word.contains("/source\n# hi\n"))
    #expect(try await convert("epub").contains("--metadata=title:T: x"))
    let latex = try await convert("latex")
    #expect(latex.contains("--extract-media=. --resource-path=") && latex.contains("/target\n"))
    #expect(try await pandoc.markdown(from: source.appending(path: "a.docx")).hasSuffix("/source/a.docx\n"))
  }

  // MARK: Uploading

  @Test(arguments: [
    ("[PicGo INFO]: x\n[PicGo SUCCESS]: \nhttps://a.b/c.png", "https://a.b/c.png"),
    ("\u{1B}[32m[PicGo SUCCESS]:\u{1B}[39m https://a.b/c.png\n", "https://a.b/c.png"),
    (#"{"success":true,"result":["https://a.b/1.png"]}"#, "https://a.b/1.png"),
    (#"{"success":true,"imgUrl":"https://a.b/2.png"}"#, "https://a.b/2.png"), ("Uploaded: https://a.b/3.png", "https://a.b/3.png"),
    ("[PicGo ERROR]: no", nil), (#"{"success":false,"url":"https://a.b"}"#, nil),
  ])
  func readsPicGosAnswer(_ output: String, _ address: String?) { #expect(ImageUploader.address(inPicGo: output) == address) }

  @Test func uploadsWithAScript() async throws {
    let image = folder.appending(path: "a $b.png")
    #expect(try await ImageUploader.upload(image, script: script("up", "echo \"https://e.com/$(basename \"$1\")\"")) == "https://e.com/a $b.png")
    await #expect(throws: ToolError.self) { try await ImageUploader.upload(image, script: script("bad", "echo no >&2; exit 1")) }
    await #expect(throws: ToolError.self) { try await ImageUploader.upload(image, script: script("silent", "true")) }
    await #expect(throws: ToolError.self) { try await ImageUploader.upload(image, script: folder.appending(path: "missing")) }
  }
}
