import AppKit
import WebKit
let root = URL(fileURLWithPath: CommandLine.arguments[1]); let mode = CommandLine.arguments[2]; let img = CommandLine.arguments[3]; let out = CommandLine.arguments[4]
final class Scheme: NSObject, WKURLSchemeHandler {
  func webView(_ w: WKWebView, start t: any WKURLSchemeTask) {
    let u = t.request.url!; let f = u.host == "local" ? URL(fileURLWithPath: u.path) : root.appendingPathComponent(u.path)
    let types = ["html":"text/html","js":"text/javascript","css":"text/css","png":"image/png","woff2":"font/woff2","svg":"image/svg+xml","json":"application/json"]
    guard let d = try? Data(contentsOf: f) else { t.didFailWithError(URLError(.fileDoesNotExist)); return }
    t.didReceive(HTTPURLResponse(url: u, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": types[f.pathExtension] ?? "application/octet-stream", "Access-Control-Allow-Origin":"*"])!); t.didReceive(d); t.didFinish()
  }
  func webView(_ w: WKWebView, stop t: any WKURLSchemeTask) {}
}
@MainActor final class Host: NSObject, WKScriptMessageHandlerWithReply { nonisolated override init() { super.init() }
  var ready: CheckedContinuation<Void, Never>?; var errors: [String] = []; var calls: [String] = []
  func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) async -> (Any?, String?) {
    let b = m.body as! [String: Any]; let n = b["name"] as! String; calls.append(n)
    if n == "error" { errors.append("\(b["args"] ?? "")") }
    if n == "ready" { ready?.resume(); ready = nil }
    if n == "clipboardText" { return ("from-native-host", nil) }
    return ("ok:\(n)", nil)
  }
}
setvbuf(stdout, nil, _IONBF, 0)
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let host = Host(); let cfg = WKWebViewConfiguration(); cfg.setURLSchemeHandler(Scheme(), forURLScheme: "marktext")
cfg.userContentController.addScriptMessageHandler(host, contentWorld: .page, name: "host")
cfg.preferences.inactiveSchedulingPolicy = .none
let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 700), configuration: cfg)
let win = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
win.contentView = web; win.orderBack(nil); win.makeFirstResponder(web)
@MainActor func js(_ s: String, _ a: [String: Any] = [:]) async -> Any? { do { return try await web.callAsyncJavaScript(s, arguments: a, in: nil, contentWorld: .page) } catch { return "JSERR \((error as NSError).userInfo["WKJavaScriptExceptionMessage"] ?? error)" } }
@MainActor func key(_ c: String, _ code: UInt16 = 0) async {
  for t in [NSEvent.EventType.keyDown, .keyUp] { let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!; t == .keyDown ? web.keyDown(with: e) : web.keyUp(with: e) }
  try? await Task.sleep(for: .milliseconds(25)) }
@MainActor func type(_ s: String) async { for ch in s { ch == "\n" ? await key("\r", 36) : await key(String(ch)) } }
let md = "await new Promise(r=>setTimeout(r,150)); muya.flush(); return muya.getMarkdown()"
Task { @MainActor in
  let t0 = Date()
  Task { try? await Task.sleep(for: .seconds(60)); print("TIMEOUT", host.errors); exit(2) }
  if mode == "file" { web.loadFileURL(root.appendingPathComponent("index.html"), allowingReadAccessTo: URL(fileURLWithPath: "/")) }
  else { web.load(URLRequest(url: URL(string: "marktext://app/index.html")!)) }
  let bail = Task { try await Task.sleep(for: .seconds(8)); print("NOT READY in 8s (mode \(mode))", host.errors, await js("return document.readyState + ' ' + typeof window.muya") ?? "nil"); exit(3) }
  await withCheckedContinuation { host.ready = $0 }; bail.cancel()
  print("mode", mode, "ready_ms", Int(Date().timeIntervalSince(t0)*1000), "UA", await js("return navigator.userAgent") ?? "")
  _ = await js("muya.focus()"); try? await Task.sleep(for: .milliseconds(200))
  print("hasFocus", await js("return document.hasFocus()+' '+muya.hasFocus()") ?? "")
  await type("# Hello native\nSome **bold** text\n- one\ntwo\n")
  print("TYPED:", (await js(md) as? String ?? "nil").debugDescription, "changes", await js("return window.changes") ?? "")
  _ = await js("muya.undo()"); print("UNDO:", (await js(md) as? String ?? "nil").debugDescription)
  // IME through NSTextInputClient
  _ = await js("muya.setContent('');muya.focus()"); try? await Task.sleep(for: .milliseconds(200))
  _ = await js("window.ev=[];for(const t of ['compositionstart','compositionend','beforeinput','input'])document.addEventListener(t,e=>ev.push(t+':'+(e.inputType||'')),true)")
  if let c = web as Any as? NSTextInputClient { let nr = NSRange(location: NSNotFound, length: 0)
    for s in ["n","に","にほ","にほん"] { c.setMarkedText(s, selectedRange: NSRange(location: s.utf16.count, length: 0), replacementRange: nr); try? await Task.sleep(for: .milliseconds(60)) }
    c.insertText("日本", replacementRange: nr); try? await Task.sleep(for: .milliseconds(200)) }
  print("IME:", (await js(md) as? String ?? "nil").debugDescription, await js("return ev.join(' ')") ?? "")
  print("copyEnabled(no gesture)", await js("muya.selectAll(); await new Promise(r=>setTimeout(r,100)); return String(document.queryCommandEnabled('copy'))+' clip='+(typeof navigator.clipboard)+' ClipboardItem='+(typeof ClipboardItem)+' secure='+isSecureContext") ?? "")
  print("hostHook", await js("return await hostCall('clipboardText')") ?? "")
  for (l, u) in [("file://", "file://" + img), ("scheme", "marktext://local" + img)] { print("image", l, await js("return await new Promise(r=>{const i=new Image();i.onload=()=>r('loaded '+i.naturalWidth);i.onerror=()=>r('BLOCKED');i.src=u})", ["u": u]) ?? "") }
  let doc = "# T\n\n$$\nE=mc^2\n$$\n\n```mermaid\ngraph TD;A-->B;\n```\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n> [!NOTE]\n> hi\n\n- [ ] task\n\nInline $x^2$ and :smile:\n\n```js\nconst a = 1\n```\n"
  print("RICH", await js("muya.setContent(d);await new Promise(r=>setTimeout(r,2500));return JSON.stringify({same:muya.getMarkdown()===d,katex:document.querySelectorAll('.katex').length,svg:document.querySelectorAll('.mu-diagram-preview svg, svg[id^=mermaid]').length,table:document.querySelectorAll('table').length,task:document.querySelectorAll('input[type=checkbox]').length,prism:document.querySelectorAll('.token').length})", ["d": doc]) ?? "")
  let snap = try? await web.takeSnapshot(configuration: nil); if let t = snap?.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out + "/snap-\(mode).png")) }
  for n in [1000, 5000] { print("PERF", n, await js("const d=Array.from({length:n},(_,i)=>'Paragraph '+i+' with **bold** and `code` and [link](https://e.com).').join('\\n\\n');let t=performance.now();muya.setContent(d);const a=performance.now()-t;document.body.offsetHeight;const b=performance.now()-t;t=performance.now();const m=muya.getMarkdown();const c=performance.now()-t;return `setContent ${a|0}ms +layout ${b|0}ms getMarkdown ${c|0}ms bytes ${m.length}`", ["n": n]) ?? "") }
  _ = await js("muya.setContent(d)", ["d": String(repeating: "Lorem ipsum dolor sit amet paragraph.\n\n", count: 200)])
  if let pdf = try? await web.pdf(), let p = CGPDFDocument(CGDataProvider(data: pdf as CFData)!) { print("createPDF pages", p.numberOfPages, "size", p.page(at: 1)!.getBoxRect(.mediaBox)) }
  print("errors", host.errors, "calls", Set(host.calls)); exit(0)
}
app.run()
