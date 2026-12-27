import AppKit
import WebKit

let resources = Bundle.main.resourceURL!.appendingPathComponent("web")

final class AssetScheme: NSObject, WKURLSchemeHandler {
    private let types = ["html": "text/html", "js": "text/javascript", "css": "text/css", "png": "image/png", "woff2": "font/woff2", "svg": "image/svg+xml"]
    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let url = task.request.url!
        let file = resources.appendingPathComponent(url.path).standardizedFileURL
        guard file.path.hasPrefix(resources.standardizedFileURL.path + "/"), let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": types[file.pathExtension] ?? "application/octet-stream"])!)
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

@MainActor final class Controller: NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    var window: NSWindow!
    var web: WKWebView!
    let source = NSTextView()
    var loaded = false
    var readOnly = false
    nonisolated override init() { super.init() }

    func applicationDidFinishLaunching(_ note: Notification) {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AssetScheme(), forURLScheme: "marktext")
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "host")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.isInspectable = true

        source.isEditable = false
        source.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        source.autoresizingMask = [.width]
        let scroll = NSScrollView()
        scroll.documentView = source
        scroll.hasVerticalScroller = true
        let split = NSSplitView()
        split.isVertical = true
        split.addArrangedSubview(web)
        split.addArrangedSubview(scroll)

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 760), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Muya hand test: editor (left), Markdown (right)"
        window.contentView = split
        window.center()
        window.makeKeyAndOrderFront(nil)
        split.setPosition(800, ofDividerAt: 0)
        buildMenu()
        web.load(URLRequest(url: URL(string: "marktext://app/index.html")!))
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    // WebKit goes back on Backspace outside editable text, which would unload the editor.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy { loaded ? .cancel : .allow }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { window.title = "Web process crashed: please note what you did" }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard let body = message.body as? [String: Any], let name = body["name"] as? String else { return (nil, "bad message") }
        switch name {
        case "ready":
            loaded = true
            window.makeFirstResponder(web)
            let sample = try? String(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("sample.md"), encoding: .utf8)
            run("muya.setContent(text); muya.focus()", ["text": sample ?? ""])
            if let flag = CommandLine.arguments.firstIndex(of: "--snapshot") { snapshot(to: CommandLine.arguments[flag + 1]) }
        case "markdown": source.string = body["args"] as? String ?? ""
        case "clipboardText": return (NSPasteboard.general.string(forType: .string) ?? "", nil)
        case "clipboardWriteText":
            NSPasteboard.general.clearContents()
            return (NSPasteboard.general.setString(body["args"] as? String ?? "", forType: .string), nil)
        case "error": window.title = "JavaScript error: \(body["args"] ?? "")"
        default: break
        }
        return (nil, nil)
    }

    /// Self-check: types a character, writes a picture of the window, prints the Markdown and quits.
    func snapshot(to path: String) {
        Task {
            try? await Task.sleep(for: .seconds(1))
            run("document.execCommand('insertText', false, 'Z')")
            try? await Task.sleep(for: .seconds(1))
            let image = try? await web.takeSnapshot(configuration: nil)
            if let tiff = image?.tiffRepresentation { try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)) }
            print(window.title, "|", source.string.prefix(40).debugDescription)
            NSApp.terminate(nil)
        }
    }

    func run(_ script: String, _ arguments: [String: Any] = [:]) {
        Task { _ = try? await web.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .page) }
    }

    @objc func undoEdit() { run("muya.undo()") }
    @objc func redoEdit() { run("muya.redo()") }
    @objc func bold() { run("muya.format('strong')") }
    @objc func pastePlain() { run("await muya.pasteAsPlainText()") }
    @objc func copyRich() { run("muya.copyAsRich()") }
    @objc func toggleReadOnly() { readOnly.toggle(); run("muya.setReadOnly(value)", ["value": readOnly]) }

    func buildMenu() {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String, NSEvent.ModifierFlags, AnyObject?)]) {
            let menu = NSMenu(title: title)
            for (name, action, key, flags, target) in items {
                let item = menu.addItem(withTitle: name, action: action, keyEquivalent: key)
                item.keyEquivalentModifierMask = flags
                item.target = target
            }
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        add("Hand Test", [("Quit", #selector(NSApplication.terminate(_:)), "q", .command, nil)])
        add("Edit", [
            ("Undo", #selector(undoEdit), "z", .command, self), ("Redo", #selector(redoEdit), "z", [.command, .shift], self),
            ("Cut", #selector(NSText.cut(_:)), "x", .command, nil), ("Copy", #selector(NSText.copy(_:)), "c", .command, nil),
            ("Paste", #selector(NSText.paste(_:)), "v", .command, nil), ("Select All", #selector(NSText.selectAll(_:)), "a", .command, nil),
            ("Paste as Plain Text", #selector(pastePlain), "v", [.command, .shift], self), ("Copy as Rich Text", #selector(copyRich), "c", [.command, .shift], self)])
        add("Format", [("Bold", #selector(bold), "b", .command, self), ("Toggle Read-Only", #selector(toggleReadOnly), "r", [.command, .control], self)])
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let controller = Controller()
app.delegate = controller
app.run()
