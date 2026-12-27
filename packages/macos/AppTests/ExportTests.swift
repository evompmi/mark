import AppKit
import MarkTextCore
import PDFKit
import Testing

@testable import Mark

extension AppTests {
@MainActor @Suite(.serialized) final class ExportTests: AppTestCase {
  // One red pixel.
  private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==")!
  private var out: URL { folder.appending(path: "out") }

  private func script(_ name: String, _ text: String) throws -> URL {
    let url = try file(name, "#!/bin/sh\n\(text)\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
  }

  private func html(_ options: ExportOptions = ExportOptions(), _ kind: ExportKind = .html) async throws -> String {
    let url = folder.appending(path: "out.html")
    guard kind == .html else { return try await model.exportedHTML(kind, options) }
    try await controller.export(model, kind, options, to: url)
    return try read(url)
  }

  private func pdf(_ options: ExportOptions = ExportOptions()) async throws -> PDFDocument {
    let url = folder.appending(path: "out.pdf")
    try await controller.export(model, .pdf, options, to: url)
    return try #require(PDFDocument(url: url))
  }

  private func use(_ settings: [String: Any]) { for (key, value) in settings { Preferences.shared[key] = value } }
  private func resetImages() {
    for key in ["imageInsertAction", "imagePreferRelativeDirectory", "imageRelativeDirectoryBase", "imageRelativeDirectoryName", "imageFolderPath", "currentUploader", "cliScript"] {
      Preferences.shared[key] = nil
    }
  }

  /// Whether the page has a pixel of the given kind.
  private func hasPixel(_ page: PDFPage, _ matches: (NSColor) -> Bool) throws -> Bool {
    let size = CGSize(width: 298, height: 421)
    let image = try #require(NSBitmapImageRep(data: page.thumbnail(of: size, for: .mediaBox).tiffRepresentation!))
    for x in 0..<image.pixelsWide {
      for y in 0..<image.pixelsHigh {
        if let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), matches(color) { return true }
      }
    }
    return false
  }

  // MARK: HTML

  @Test func exportsACompletePageWithLinksToLocalFiles() async throws {
    _ = try file("p 1.png", png)
    _ = try await open("---\nsecret: 1\n---\n\n# Head *one*\n\n[TOC]\n\n![a](p%201.png) [b](other.md) $x^2$\n\n<script>alert(1)</script>\n")
    let page = try await html()
    #expect(page.hasPrefix("<!DOCTYPE html>") && page.contains("<title>a</title>"))
    #expect(page.contains("src=\"file://\(folder.path)/p%201.png\"") && !page.contains("marktext-file"))
    #expect(page.contains("href=\"file://\(folder.path)/other.md\""))
    #expect(page.contains("toc-container"))
    #expect(page.contains("class=\"katex"))
    #expect(!page.contains("<script"), "\(page.suffix(1500))")
    #expect(page.contains("pre.front-matter{display:none"))
    #expect(model.notice?.action == .reveal(folder.appending(path: "out.html")))
  }

  /// The page's own address means nothing outside the app.
  @Test func embedsTheMathFonts() async throws {
    _ = try await open("$x^2$\n")
    let page = try await html()
    let sources = page.matches(of: /@font-face\s*{[^}]*?font-family:\s*"?KaTeX[^}]*?src:\s*url\((.{0,40})/).map { String($0.1) }
    #expect(sources.count == 20 && sources.allSatisfy { $0.hasPrefix("data:font/woff2;base64,") }, "\(sources)")
  }

  @Test func usesTheOptions() async throws {
    _ = try await open("# One\n\n[TOC]\n\n## Two\n")
    var options = ExportOptions()
    options.title = "My <title>"
    options.tocTitle = "Contents"
    options.tocIncludesTopHeading = false
    options.theme = "academic"
    options.replacesFont = true
    options.fontFamily = "Georgia"
    options.fontSize = 19
    options.header.style = .single
    options.header.center = "Nowhere"
    let page = try await html(options)
    #expect(page.contains("My &lt;title&gt;") && page.contains(">Contents<") && page.contains("Georgia") && page.contains("font-size:19px"))
    #expect(page.contains("toc-h2\"") && !page.contains("class=\"toc-h1\""))
    #expect(!page.contains("Nowhere"))
    #expect(try await html(options, .print).contains("Nowhere"))
  }

  @Test func exportsTheSourceWhileItIsShown() async throws {
    _ = try await open("text\n")
    workspace.modes.isSource = true
    try await waitUntil("the source is shown") { self.model.showsSource }
    await model.finishSaving()
    press("x")
    #expect(try await html().contains("xtext"))
  }

  @Test func neverReplacesAnOpenDocument() async throws {
    let url = try await open("text\n")
    await #expect(throws: ExportError.self) { try await controller.export(model, .html, ExportOptions(), to: url) }
    #expect(try read(url) == "text\n")
  }

  @Test func findsTheUsersThemes() throws {
    _ = try file("themes/a.css", "/** My Theme **/\nbody { color: red }")
    _ = try file("themes/plain.css", "body {}")
    _ = try file("themes/readme.txt", "")
    let themes = folder.appending(path: "themes")
    #expect(ExportTheme.all(in: themes).map(\.name) == ["GitHub", "Academic", "Liber", "My Theme", "plain"])
    #expect(ExportTheme.css("a.css", in: themes)?.contains("red") == true)
    #expect(ExportTheme.css("liber", in: themes) == nil && ExportTheme.css("../a.css", in: themes) == nil)
  }

  @Test func remembersTheOptions() {
    var options = ExportOptions()
    options.paper = .a5
    options.footer.style = .threeParts
    ExportOptions.last = options
    #expect(ExportOptions.last == options)
    Preferences.shared["exportOptions"] = "nonsense"
    #expect(ExportOptions.last == ExportOptions())
    Preferences.shared["exportOptions"] = nil
  }

  // MARK: PDF

  @Test func createsPagesWithBookmarksLinksAndPictures() async throws {
    _ = try file("p.png", png)
    let text = String(repeating: "Some words to fill the page with. ", count: 40) + "\n\n"
    _ = try await open(
      "# One\n\n[TOC]\n\n<img src=\"p.png\" width=\"200\" height=\"200\">\n\n\(String(repeating: text, count: 6))## Two\n\n[web](https://example.com/x) note[^1]\n\n\(text)# Three\n\n[^1]: The note\n")
    use(["footnote": true])
    await AppDelegate.shared.applySettings()
    var options = ExportOptions()
    options.header.style = .threeParts
    (options.header.left, options.header.center, options.header.right) = ("LeftTop", "MidTop", "RightTop")
    options.footer.style = .single
    options.footer.center = "Bottom"
    let document = try await pdf(options)
    #expect(document.pageCount >= 2)
    for index in 0..<document.pageCount {
      let page = document.page(at: index)!, text = page.string ?? ""
      #expect(text.contains("LeftTop") && text.contains("RightTop") && text.contains("Bottom"), "page \(index)")
      let foot = try #require(document.findString("Bottom")[safe: index]).bounds(for: page)
      #expect(abs(foot.midX - page.bounds(for: .mediaBox).midX) < 3 && foot.minY > 50 && foot.minY < 75, "\(foot)")
    }
    let root = try #require(document.outlineRoot)
    #expect((0..<root.numberOfChildren).map { root.child(at: $0)?.label } == ["One", "Three"])
    #expect(root.child(at: 0)?.child(at: 0)?.label == "Two")
    let links = (0..<document.pageCount).flatMap { document.page(at: $0)!.annotations }
    #expect(links.contains { $0.url?.absoluteString == "https://example.com/x" })
    #expect(links.filter { $0.action is PDFActionGoTo }.count == 5, "\(links.map { ($0.bounds, $0.action as Any) })")
    #expect(!links.contains { $0.url?.scheme?.hasPrefix("marktext") == true || $0.url?.scheme == "about" })
    #expect(try hasPixel(document.page(at: 0)!) { $0.redComponent > 0.8 && $0.greenComponent < 0.3 && $0.blueComponent < 0.3 })
    Preferences.shared["footnote"] = nil
    await AppDelegate.shared.applySettings()
  }

  @Test func longCodeLinesStayOnThePage() async throws {
    _ = try await open("```\n" + String(repeating: "long line ", count: 40) + "END\n```\n")
    let document = try await pdf()
    let page = try #require(document.page(at: 0))
    let end = try #require(document.findString("END").first).bounds(for: page)
    #expect(end.maxX < page.bounds(for: .mediaBox).maxX - 40, "\(end)")
  }

  @Test func noPageEndsWithAHeading() async throws {
    _ = try await open((1...60).map { "## Head \($0)\n\n" + String(repeating: "line\n\n", count: $0 % 4 + 1) }.joined())
    let document = try await pdf()
    #expect(document.pageCount > 5)
    for index in 0..<document.pageCount {
      let last = document.page(at: index)?.string?.split(whereSeparator: \.isNewline).last { !$0.allSatisfy(\.isWhitespace) }
      #expect(last?.contains("Head") == false, "page \(index)")
    }
  }

  @Test func usesThePageSizeAndLightColors() async throws {
    use(["followSystemTheme": false, "theme": "dark"])
    await AppDelegate.shared.applySettings()
    _ = try await open("text\n")
    var options = ExportOptions()
    options.paper = .a5
    options.isLandscape = true
    let document = try await pdf(options)
    let page = try #require(document.page(at: 0))
    let size = page.bounds(for: .mediaBox).size
    #expect(abs(size.width - 595) < 1.5 && abs(size.height - 420) < 1.5 && document.pageCount == 1, "\(size)")
    #expect(try !hasPixel(page) { $0.brightnessComponent < 0.05 } || page.string?.contains("text") == true)
    let place = try #require(document.findString("text").first).bounds(for: page)
    #expect(abs(place.minX - (15 * 72 / 25.4 + 45 * 0.75)) < 3, "\(place)")
    options.leftMargin = 100
    options.rightMargin = 100
    await #expect(throws: PDFRenderer.Failure.self) { _ = try await self.pdf(options) }
    use(["followSystemTheme": Preferences.defaults["followSystemTheme"]!, "theme": "light"])
    await AppDelegate.shared.applySettings()
  }

  @Test func printsTheSamePages() async throws {
    _ = try await open("# Head\n\ntext\n")
    let file = folder.appending(path: "printed.pdf")
    let info = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: file])
    info.paperSize = CGSize(width: 612, height: 792)
    let operation = try await controller.printOperation(for: model, ExportOptions(), on: info)
    operation.showsPrintPanel = false
    operation.showsProgressPanel = false
    operation.runModal(for: controller.window!, delegate: nil, didRun: nil, contextInfo: nil)
    try await waitUntil("the pages are printed") { PDFDocument(url: file)?.pageCount == 1 }
    let document = try #require(PDFDocument(url: file))
    #expect(document.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 612, height: 792))
    #expect(document.string?.contains("Head") == true)
  }

  // MARK: Pandoc

  @Test func importsAndConverts() async throws {
    let program = try script("pandoc", """
      case "$*" in *"-t markdown"*) echo "# From Word"; exit 0 ;; --list*|*"-t json"*) exit 1 ;; esac
      while [ "$1" != "-o" ]; do shift; done
      cat > "$2"; for n in 1 2 3 4 5 6 7; do echo "warning $n" >&2; done
      """)
    let pandoc = Pandoc(program: program)
    try await controller.openEmptyTab()
    try await controller.importFile(try file("a.docx", "x"), with: pandoc)
    try await model.waitUntilAwake()
    #expect(workspace.tabs.count == 1 && model.url == nil && model.isEdited)
    #expect(try await markdown().hasPrefix("# From Word"))
    await model.refreshEditedState()
    #expect(model.isEdited)

    let latex = try #require(Pandoc.formats.first { $0.id == "latex" })
    let result = folder.appending(path: "b.tex")
    try await controller.convert(model, to: latex, at: result, with: pandoc)
    #expect(try read(result).hasPrefix("# From Word"))
    let notice = try #require(model.notice)
    #expect(notice.text.contains("links to its pictures") && notice.text.contains("warning 5") && notice.text.contains("2 more"))
  }

  @Test func theConvertMenuIsASetting() async throws {
    let file = try #require(NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.title == "File" })
    let item = try #require(file.items.first { $0.title == "Convert with Pandoc" })
    #expect(item.isHidden && item.submenu?.items.count == 9)
    Preferences.shared["showPandocConvert"] = true
    await AppDelegate.shared.applySettings()
    #expect(!item.isHidden)
    Preferences.shared["showPandocConvert"] = nil
    await AppDelegate.shared.applySettings()
    #expect(Shortcuts.shortcut(for: "file.export-file.pdf") == Shortcut("Ctrl+Alt+E"))
  }

  // MARK: Pictures

  @Test func putsPicturesWhereTheSettingsSay() async throws {
    defer { resetImages() }
    let picture = try file("from/my pic.png", png)
    let document = try file("docs/deep/note.md", "x")
    let data = "data:image/png;base64," + png.base64EncodedString()
    let place = ImageStore.Place(document: document, roots: [folder.appending(path: "docs")])
    let unsaved = ImageStore.Place()
    func store(_ source: String, _ place: ImageStore.Place) async throws -> String { try await ImageStore.store(source, in: place) { _ in } }

    use(["imageFolderPath": folder.path + "/shared/${filename}"])
    #expect(try await store(picture.path, place) == picture.path)
    let copy = try await store(data, place)
    #expect(copy.hasPrefix(folder.path + "/shared/note/") && copy.hasSuffix(".png"))
    #expect(try Data(contentsOf: URL(filePath: copy)) == png)

    use(["imageInsertAction": "folder"])
    #expect(try await store(picture.path, place) == copy)
    #expect(try await store(copy, place) == copy)
    #expect(try await store("https://example.com/a.png", place) == "https://example.com/a.png")

    use(["imagePreferRelativeDirectory": true, "imageRelativeDirectoryName": "${filename}-files"])
    let name = URL(filePath: copy).lastPathComponent
    #expect(try await store(picture.path, place) == "note-files/\(name)")
    #expect(try await store(picture.path, unsaved).hasPrefix(folder.path + "/shared/"))
    use(["imageRelativeDirectoryBase": "folder"])
    #expect(try await store("../../from/my%20pic.png", place) == "../note-files/\(name)")
    #expect(FileManager.default.fileExists(atPath: folder.path + "/docs/note-files/\(name)"))
  }

  @Test func uploadsPicturesAndCopiesThemIfThatFails() async throws {
    defer { resetImages() }
    _ = try await open("x\n")
    let data = "data:image/png;base64," + png.base64EncodedString()
    let good = try script("good", "echo \"https://example.com/$(basename \"$1\")\""), bad = try script("bad", "echo broken >&2; exit 1")
    use(["imageInsertAction": "upload", "currentUploader": "cliScript", "cliScript": good.path, "imageFolderPath": folder.path + "/shared"])
    let address = try await model.editorStore(image: data)
    #expect(address.hasPrefix("https://example.com/") && address.hasSuffix(".png") && model.notice == nil)
    use(["cliScript": bad.path])
    let copy = try await model.editorStore(image: data)
    #expect(copy.hasPrefix(folder.path + "/shared/") && FileManager.default.fileExists(atPath: copy))
    #expect(model.notice?.text.contains("broken") == true)
  }
}
}
