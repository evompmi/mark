import PDFKit
import WebKit

/// Page size and margins, in points.
struct PageLayout: Equatable {
  var size: CGSize
  var margins: NSEdgeInsets

  static func == (a: PageLayout, b: PageLayout) -> Bool { a.size == b.size && NSEdgeInsetsEqual(a.margins, b.margins) }

  /// As in Electron, and in CSS.
  static let pointsPerPixel = 0.75

  var contentSize: CGSize {
    CGSize(width: size.width - margins.left - margins.right, height: size.height - margins.top - margins.bottom)
  }
}

/// Turns an exported HTML document into a PDF with links, bookmarks, and a header and footer on
/// every page. WebKit prints the text; the rest it either lacks or loses.
final class PDFRenderer: NSObject {
  enum Failure: LocalizedError {
    case printing
    case noRoom

    var errorDescription: String? {
      switch self {
      case .printing: String(localized: "The pages couldn’t be created.")
      case .noRoom: String(localized: "The margins leave no room for the text.")
      }
    }
  }

  private let webView: WKWebView
  /// WebKit only prints from a window. This one is never shown.
  private let window: NSWindow
  private var loading: CheckedContinuation<Void, any Error>?
  private var printing: CheckedContinuation<Void, any Error>?
  private let layout: PageLayout
  private let title: String
  private static let loadingLimit = Duration.seconds(10)

  private init(title: String, layout: PageLayout) {
    self.title = title
    self.layout = layout
    let configuration = WKWebViewConfiguration()
    configuration.setURLSchemeHandler(LocalImageScheme(), forURLScheme: LocalImageScheme.name)
    configuration.websiteDataStore = .nonPersistent()
    configuration.defaultWebpagePreferences.allowsContentJavaScript = false
    configuration.preferences.shouldPrintBackgrounds = true
    let content = layout.contentSize
    let frame = NSRect(x: 0, y: 0, width: content.width / PageLayout.pointsPerPixel, height: content.height / PageLayout.pointsPerPixel)
    webView = WKWebView(frame: frame, configuration: configuration)
    window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    super.init()
    window.isReleasedWhenClosed = false
    window.contentView?.addSubview(webView)
    webView.appearance = NSAppearance(named: .aqua)
    webView.navigationDelegate = self
    // Some styles are only for print, and headers have to be measured with them.
    webView.mediaType = "print"
  }

  static func render(_ html: String, title: String, layout: PageLayout) async throws -> Data {
    let renderer = PDFRenderer(title: title, layout: layout)
    defer { renderer.window.close() }
    return try await renderer.render(html)
  }

  private func render(_ html: String) async throws -> Data {
    try await withCheckedThrowingContinuation {
      loading = $0
      webView.loadHTMLString(html, baseURL: nil)
      // The text is there by then. Only pictures from a slow server can take longer.
      Task { [weak self] in
        try? await Task.sleep(for: Self.loadingLimit)
        self?.loading?.resume()
        self?.loading = nil
      }
    }
    let reply = try await run(Self.prepare) as? [String: Any] ?? [:]
    let headings = (reply["headings"] as? [[String: Any]] ?? []).map { (level: $0["level"] as? Int ?? 1, title: $0["title"] as? String ?? "") }
    let header = (reply["header"] as? Double ?? 0) * PageLayout.pointsPerPixel
    let footer = (reply["footer"] as? Double ?? 0) * PageLayout.pointsPerPixel

    var body = layout
    body.margins.top += header
    body.margins.bottom += footer
    guard body.contentSize.width >= 72, body.contentSize.height >= 72 else { throw Failure.noRoom }
    let pages = try await printPages(body)
    var stamp: PDFDocument?
    if header > 0 || footer > 0 {
      _ = try await run(Self.showHeaderAndFooter, ["left": layout.margins.left, "right": layout.margins.right, "top": layout.margins.top,
        "bottom": layout.margins.bottom, "height": layout.size.height].mapValues { $0 / PageLayout.pointsPerPixel })
      stamp = try await printPages(PageLayout(size: layout.size, margins: NSEdgeInsets()))
    }
    return try Self.finish(pages, stamp: stamp, margins: body.margins, title: title, headings: headings)
  }

  private func run(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
    try await webView.callAsyncJavaScript(script, arguments: arguments, contentWorld: .defaultClient)
  }

  // MARK: Printing

  private func printPages(_ layout: PageLayout) async throws -> PDFDocument {
    // WebKit would lay the page out a little narrower, and so print it larger.
    let width = layout.contentSize.width / PageLayout.pointsPerPixel
    _ = try await run("document.documentElement.style.minWidth = `${width}px`", ["width": width])
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: file) }
    let info = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: file])
    info.orientation = layout.size.width > layout.size.height ? .landscape : .portrait
    info.paperSize = layout.size
    info.topMargin = layout.margins.top
    info.bottomMargin = layout.margins.bottom
    info.leftMargin = layout.margins.left
    info.rightMargin = layout.margins.right
    info.isHorizontallyCentered = false
    info.isVerticallyCentered = false
    let operation = webView.printOperation(with: info)
    operation.showsPrintPanel = false
    operation.showsProgressPanel = false
    operation.view?.frame = webView.bounds
    try await withCheckedThrowingContinuation {
      printing = $0
      operation.runModal(for: window, delegate: self, didRun: #selector(didPrint(_:success:context:)), contextInfo: nil)
    }
    // Read everything now, because the file goes away.
    guard let data = try? Data(contentsOf: file), let document = PDFDocument(data: data), document.pageCount > 0 else { throw Failure.printing }
    return document
  }

  // AppKit calls this on the thread that printed.
  @objc private nonisolated func didPrint(_ operation: NSPrintOperation, success: Bool, context: UnsafeMutableRawPointer?) {
    Task { @MainActor in
      if success { printing?.resume() } else { printing?.resume(throwing: Failure.printing) }
      printing = nil
    }
  }

  // MARK: Page content

  /// Takes header and footer out of the text, and marks headings and links to them with addresses
  /// that can be found again in the PDF.
  private static let prepare = """
    await document.fonts.ready
    const article = document.querySelector('article.markdown-body')
    const part = (name) => {
      const content = document.querySelector(`${name} .hf-container`)
      if (!content) return null
      const box = document.createElement('div')
      box.className = content.closest(name).className
      box.style.display = 'block'
      box.style.position = 'static'
      box.append(content)
      return box
    }
    window.header = part('.page-header')
    window.footer = part('.page-footer')
    const distance = 16
    const height = (box) => {
      if (!box) return 0
      document.body.replaceChildren(box)
      return Math.ceil(box.getBoundingClientRect().height) + distance
    }
    document.body.style.margin = '0'
    const heights = { header: height(window.header), footer: height(window.footer) }
    document.body.replaceChildren(article)
    const headings = [...article.querySelectorAll('h1, h2, h3, h4, h5, h6')]
    const targets = [...headings]
    for (const link of article.querySelectorAll('a[href^="#"]')) {
      let id = link.getAttribute('href').slice(1)
      try { id = decodeURIComponent(id) } catch {}
      const target = [...article.querySelectorAll('[id]')].find((element) => element.id === id)
      if (!(target instanceof HTMLElement)) {
        link.removeAttribute('href')
        continue
      }
      if (!targets.includes(target)) targets.push(target)
      link.setAttribute('href', `marktext-go:${targets.indexOf(target)}`)
    }
    targets.forEach((target, index) => {
      const marker = document.createElement('a')
      marker.href = `marktext-heading:${index}`
      marker.textContent = '\\u00a0'
      marker.style.cssText = 'position:absolute;display:block;width:4px;height:8px;overflow:hidden;color:transparent;text-decoration:none'
      const link = target.closest('a')
      if (link) link.before(marker)
      else target.prepend(marker)
    })
    // WebKit loses links in blocks that are partly transparent.
    for (const notes of article.querySelectorAll('.footnotes')) notes.style.opacity = 1
    // WebKit ignores `break-after: avoid`. An invisible block behind each heading and the lines below
    // it, which can't be divided, takes the heading with it to the next page.
    const linesBelow = 80
    const followers = headings.filter((heading) => heading.previousElementSibling)
    const gap = (heading, previous) => heading.getBoundingClientRect().top - previous.getBoundingClientRect().bottom
    const places = followers.map((heading) => ({
      heading,
      previous: heading.previousElementSibling,
      gap: gap(heading, heading.previousElementSibling),
      height: heading.offsetHeight + linesBelow
    }))
    for (const place of places) {
      place.block = document.createElement('div')
      place.block.style.cssText = `height:${place.height}px;margin-bottom:-${place.height}px;break-inside:avoid;visibility:hidden`
      place.heading.before(place.block)
    }
    // The margins above and below the block no longer collapse into one.
    const changes = places.map((place) => gap(place.heading, place.previous) - place.gap)
    places.forEach(({ block }, index) => { block.style.marginTop = `${-changes[index]}px` })
    return {
      ...heights,
      headings: headings.map((heading) => ({ level: Number(heading.tagName[1]), title: heading.textContent.replace(/^\\u00a0/, '').trim() }))
    }
    """

  private static let showHeaderAndFooter = """
    const page = document.createElement('div')
    page.style.cssText = `position:relative;height:${height - 2}px;overflow:hidden`
    for (const [box, edge, offset] of [[window.header, 'top', top], [window.footer, 'bottom', bottom]]) {
      if (!box) continue
      box.style.position = 'absolute'
      box.style.left = `${left}px`
      box.style.right = `${right}px`
      box.style[edge] = `${offset}px`
      if (edge === 'top') box.style.bottom = 'auto'
      page.append(box)
    }
    document.body.replaceChildren(page)
    """

  // MARK: PDF

  /// Draws the pages again, with the stamp's margins on top, and turns the marks from `prepare` into
  /// bookmarks and links within the document.
  private static func finish(
    _ pages: PDFDocument, stamp: PDFDocument?, margins: NSEdgeInsets, title: String, headings: [(level: Int, title: String)]
  ) throws -> Data {
    let data = NSMutableData()
    var box = pages.page(at: 0)!.bounds(for: .mediaBox)
    guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextTitle: title] as CFDictionary) else { throw Failure.printing }
    var places: [Int: (page: Int, y: CGFloat)] = [:]

    for index in 0..<pages.pageCount {
      guard let page = pages.page(at: index), let content = page.pageRef else { continue }
      context.beginPDFPage(nil)
      context.drawPDFPage(content)
      for annotation in page.annotations {
        guard let url = annotation.url else { continue }
        if let heading = number(in: url, after: "marktext-heading:") {
          guard places[heading] == nil else { continue }
          let y = min(annotation.bounds.maxY + 8, box.maxY)
          places[heading] = (index + 1, y)
          context.addDestination(name(heading), at: CGPoint(x: 0, y: y))
        } else if let heading = number(in: url, after: "marktext-go:") {
          context.setDestination(name(heading), for: annotation.bounds)
        } else {
          context.setURL(url as CFURL, for: annotation.bounds)
        }
      }
      if let overlay = stamp?.page(at: 0)?.pageRef {
        // The rest of the stamp is an opaque white.
        context.clip(to: [
          CGRect(x: 0, y: 0, width: box.width, height: margins.bottom),
          CGRect(x: 0, y: box.height - margins.top, width: box.width, height: margins.top),
        ])
        context.drawPDFPage(overlay)
      }
      context.endPDFPage()
    }
    let bookmarks = outline(headings.enumerated().compactMap { index, heading in
      places[index].map { (heading.level, heading.title, $0.page, CGRect(x: 0, y: $0.y, width: 0, height: 0)) }
    }[...])
    if !bookmarks.isEmpty { CGPDFContextSetOutline(context, [kCGPDFOutlineChildren: bookmarks] as CFDictionary) }
    context.closePDF()
    return data as Data
  }

  private static func name(_ heading: Int) -> CFString { "heading-\(heading)" as CFString }

  private static func number(in url: URL, after prefix: String) -> Int? {
    let text = url.absoluteString
    return text.hasPrefix(prefix) ? Int(text.dropFirst(prefix.count)) : nil
  }

  /// Nests every heading below the one before it with a higher level.
  private static func outline(_ headings: ArraySlice<(level: Int, title: String, page: Int, place: CGRect)>) -> [[CFString: Any]] {
    var items: [[CFString: Any]] = []
    var rest = headings
    while let heading = rest.popFirst() {
      let children = rest.prefix { $0.level > heading.level }
      rest = rest.dropFirst(children.count)
      var item: [CFString: Any] = [
        kCGPDFOutlineTitle: heading.title, kCGPDFOutlineDestination: heading.page, kCGPDFOutlineDestinationRect: heading.place.dictionaryRepresentation,
      ]
      if !children.isEmpty { item[kCGPDFOutlineChildren] = outline(children) }
      items.append(item)
    }
    return items
  }
}

extension PDFRenderer: WKNavigationDelegate {
  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
    loading != nil && action.targetFrame?.isMainFrame == true ? .allow : .cancel
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    loading?.resume()
    loading = nil
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { fail(error) }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { fail(error) }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { fail(Failure.printing) }

  private func fail(_ error: any Error) {
    loading?.resume(throwing: error)
    loading = nil
    printing?.resume(throwing: error)
    printing = nil
  }
}
