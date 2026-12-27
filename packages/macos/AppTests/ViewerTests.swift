import AppKit
import MarkTextCore
import Testing

@testable import MarkTextNative

/// The image and diagram viewer, and other small features.
extension AppTests {
@MainActor @Suite(.serialized) final class ViewerTests: AppTestCase {
  private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==")!

  private func clickButton(_ label: String) async throws {
    _ = try await js("document.querySelector('.viewer-toolbar button[aria-label=\"\(label)\"]').click()")
  }

  private func zoomLevel() async throws -> String {
    try await js("return document.querySelectorAll('.viewer-toolbar button')[1].textContent") as? String ?? ""
  }

  private func openDiagram() async throws {
    _ = try await open("```mermaid\ngraph LR\nA[Start] --> B[End]\n```\n\ntext\n")
    try await waitUntil("the diagram is drawn") { try await self.js("return !!document.querySelector('.mu-diagram-preview svg')") as? Bool == true }
    model.setReadOnly(true)
    try await waitUntil("a click opens the viewer") {
      _ = try await self.js("if (!document.querySelector('.viewer')) document.querySelector('.mu-diagram-preview').click()")
      return self.model.isViewing
    }
    model.setReadOnly(false)
    try await waitUntil("the viewer is open") { self.model.isViewing }
  }

  // MARK: Viewer

  @Test func showsADiagramAndKeepsKeysFromTheDocument() async throws {
    try await openDiagram()
    let before = try await markdown()
    let bold = try #require(Shortcuts.entries.first { $0.id == "format.strong" }).item
    #expect(!controller.validateMenuItem(bold))
    press("x")
    press("\u{7F}", code: 51)
    press("1")
    try await waitUntil("actual size") { try await self.zoomLevel() == "100%" }
    press("+")
    try await waitUntil("zoomed in") { try await self.zoomLevel() == "125%" }
    #expect(try await markdown() == before)
    press("\u{1B}", code: 53)
    try await waitUntil("the viewer is closed") { !self.model.isViewing }
    #expect(try await js("return document.querySelector('.viewer') === null") as? Bool == true)
    #expect(try await markdown() == before)
  }

  @Test func exportsADiagram() async throws {
    try await openDiagram()
    // Catches what would be saved, because a save panel would wait for the user.
    _ = try await js("""
      const host = window.webkit.messageHandlers.host
      const real = host.postMessage.bind(host)
      window.saved = {}
      const postMessage = (message) => {
        if (message.name !== 'saveImage') return real(message)
        window.saved[message.args.name] = message.args.data
        return Promise.resolve(null)
      }
      Object.defineProperty(Object.getPrototypeOf(host), 'postMessage', { value: postMessage })
      """)
    try await clickButton("Save as SVG…")
    try await clickButton("Save as PNG…")
    try await waitUntil("both are exported") { try await self.js("return Object.keys(window.saved).length") as? Int == 2 }
    let saved = try #require(try await js("return window.saved") as? [String: String])
    let svg = String(decoding: Data(base64Encoded: saved["mermaid-diagram.svg"] ?? "")!, as: UTF8.self)
    let picture = try #require(saved["mermaid-diagram.png"])
    #expect(svg.contains("<svg") && svg.contains("Start") && !svg.contains("foreignObject"))
    let image = try #require(NSBitmapImageRep(data: Data(base64Encoded: picture)!))
    #expect(image.pixelsWide > 100 && image.pixelsHigh > 50)
  }

  @Test func showsAndFetchesALocalPicture() async throws {
    _ = try file("a b.png", png)
    let document = try file("p.md", "![x](a%20b.png)\n")
    controller.openFiles([document])
    try await waitUntil("the picture is drawn") {
      guard self.workspace.current?.url == document, self.model.bridge != nil else { return false }
      return try await self.js("return !!document.querySelector('#editor img, .mu-image-container img')?.naturalWidth") as? Bool == true
    }
    _ = try await js("""
      const image = document.querySelector('.mu-image-container img')
      image.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, metaKey: true }))
      """)
    try await waitUntil("the viewer shows it") {
      try await self.js("return document.querySelector('.viewer-stage img')?.naturalWidth ?? 0") as? Int == 1
    }
    let address = try #require(try await js("return document.querySelector('.viewer-stage img').src") as? String)
    #expect(try await ViewerImages.data(at: address) == png)
  }

  @Test func readsPicturesOnly() async throws {
    let picture = try file("a b.png", png), text = try file("a.txt", "secret")
    func address(_ url: URL) -> String { "marktext-file://local" + url.path(percentEncoded: true) }
    #expect(try await ViewerImages.data(at: address(picture)) == png)
    await #expect(throws: URLError.self) { try await ViewerImages.data(at: address(text)) }
    await #expect(throws: URLError.self) { try await ViewerImages.data(at: "file://\(picture.path(percentEncoded: true))") }
    #expect(throws: CocoaError.self) { try ViewerImages.copy(Data("no".utf8)) }
  }

  // MARK: Outline

  @Test func theOutlineHidesWhatIsCollapsed() async throws {
    _ = try await open("# A\n\n## B\n\n### C\n\n## D\n\n# E\n")
    try await waitUntil("headings") { self.model.headings.count == 5 }
    func shown() -> String { model.outline.map(\.heading.text).joined() }
    #expect(shown() == "ABCDE" && model.outline.map(\.hasChildren) == [true, true, false, false, false])
    model.collapsedHeadings = [model.headings[1].id]
    #expect(shown() == "ABDE")
    model.setOutlineExpanded(false)
    #expect(shown() == "AE")
    model.bridge?.select(from: TextPosition(line: 4, column: 0), to: TextPosition(line: 4, column: 0))
    try await waitUntil("C is active") { self.model.activeHeading == self.model.headings[2].id }
    #expect(model.activeOutlineRow == model.headings[0].id)
    model.setOutlineExpanded(true)
    #expect(shown() == "ABCDE" && model.activeOutlineRow == model.headings[2].id)
  }

  // MARK: Window and pictures

  @Test func staysOnTop() {
    controller.toggleAlwaysOnTop(nil)
    #expect(controller.window?.level == .floating)
    controller.toggleAlwaysOnTop(nil)
    #expect(controller.window?.level == .normal)
  }

  @Test func insertsAPictureAtTheCaret() async throws {
    let picture = try file("shot (1).png", png)
    _ = try await open("text\n")
    model.bridge?.select(from: TextPosition(line: 0, column: 4), to: TextPosition(line: 0, column: 4))
    model.bridge?.pasteImage(picture)
    try await waitUntil("the picture is there") { try await self.markdown().contains("shot") }
    #expect(try await markdown().hasPrefix("text!["))
    #expect(try await markdown().contains("%20"))
  }

  // MARK: Languages

  @Test func everyLanguageIsComplete() throws {
    #expect(Set(AppLanguage.all.map(\.system)).isSubset(of: Bundle.main.localizations))
    var french = 0
    for (_, language, _) in AppLanguage.all where language != "en" {
      let file = try #require(Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language))
      let texts = try #require(NSDictionary(contentsOf: file) as? [String: String])
      #expect(texts.count > 300 && texts["Save"] != nil && texts["Save"] != "Save", "\(language)")
      // A wrong placeholder would crash the app.
      let placeholder = /%(@|lld|d\b)/
      for (key, text) in texts {
        #expect(key.matches(of: placeholder).map(\.output.1) == text.matches(of: placeholder).map(\.output.1), "\(language): \(key)")
      }
      if language == "fr" { french = texts.count }
    }
    #expect(french > 480)
  }

  @Test func countsWords() {
    func words(_ count: Int, _ language: String) -> String? {
      guard let bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) else { return nil }
      return String(localized: "\(count) words", bundle: bundle, locale: Locale(identifier: language))
    }
    #expect(words(1, "en") == "1 word" && words(2, "en") == "2 words")
    #expect(words(1, "fr") == "1 mot" && words(3, "fr") == "3 mots" && words(3, "de") == "Wörter: 3")
  }

  @Test func theEditorPageKnowsTheLanguage() async throws {
    #expect(AppLanguage.current == "en")
    #expect(EditorOptions.appearance(ViewModes())["language"] as? String == "en")
  }

  // MARK: Command line

  @Test func passesARequestOn() throws {
    let files = [try file("ä b.md", "1"), try file("c.md", "2")]
    let request = CommandLineInterface.Request(files: files, readOnly: true)
    let sent = try CommandLineInterface.write(request)
    #expect(CommandLineInterface.isRequest(sent) && CommandLineInterface.take(sent) == request)
    #expect(!FileManager.default.fileExists(atPath: sent.path))
    let foreign = folder.appending(path: sent.lastPathComponent)
    try JSONEncoder().encode(request).write(to: foreign)
    #expect(CommandLineInterface.take(foreign) == nil && FileManager.default.fileExists(atPath: foreign.path))
  }

  @Test func opensFilesForReading() async throws {
    controller.openFiles([try file("r.md", "x\n")], readOnly: true)
    try await waitUntil("the file is open") { self.workspace.current?.isReadOnly == true }
  }

  @Test func installsTheCommandWithoutReplacingOthers() throws {
    let bin = folder.appending(path: "bin")
    let link = try CommandLineInterface.install(in: [folder.appending(path: "missing"), bin])
    #expect(FileManager.default.isExecutableFile(atPath: link.resolvingSymlinksInPath().path))
    #expect(try CommandLineInterface.install(in: [bin]) == link)
    try FileManager.default.removeItem(at: link)
    try Data("other".utf8).write(to: link)
    #expect(throws: ToolError.self) { try CommandLineInterface.install(in: [bin]) }
    #expect(try read(link) == "other")
  }
}
}
