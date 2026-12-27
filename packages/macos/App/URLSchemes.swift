import UniformTypeIdentifiers
import WebKit

/// Serves the bundled editor page. A page loaded from `file://` can't use JavaScript modules.
final class EditorAssetScheme: NSObject, WKURLSchemeHandler {
  static let name = "marktext"
  static let page = URL(string: "marktext://editor/index.html")!

  private let root = Bundle.main.resourceURL!.appendingPathComponent("Editor").standardizedFileURL

  func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
    guard let url = task.request.url else { return }
    let file = root.appendingPathComponent(url.path).standardizedFileURL
    guard file.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: file) else {
      task.didFailWithError(URLError(.fileDoesNotExist))
      return
    }
    let type = switch file.pathExtension {
    case "js": "text/javascript"
    default: UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    }
    task.respond(with: data, type: type)
  }

  func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

/// Serves local images that a document refers to. Documents are untrusted, so nothing but
/// image types is ever returned.
final class LocalImageScheme: NSObject, WKURLSchemeHandler {
  static let name = "marktext-file"

  private var running: [ObjectIdentifier: Task<Void, Never>] = [:]

  static func imageType(of url: URL) -> String? {
    guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) else { return nil }
    return type.preferredMIMEType
  }

  func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
    guard let url = task.request.url, let type = Self.imageType(of: url) else {
      task.didFailWithError(URLError(.unsupportedURL))
      return
    }
    let file = URL(fileURLWithPath: url.path(percentEncoded: false))
    let id = ObjectIdentifier(task)
    running[id] = Task {
      let data = await Self.read(file)
      // WebKit raises an exception when a stopped task receives a reply.
      guard running.removeValue(forKey: id) != nil else { return }
      if let data { task.respond(with: data, type: type) } else { task.didFailWithError(URLError(.fileDoesNotExist)) }
    }
  }

  func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
    running.removeValue(forKey: ObjectIdentifier(task))?.cancel()
  }

  @concurrent private static func read(_ file: URL) async -> Data? { try? Data(contentsOf: file) }
}

extension WKURLSchemeTask {
  fileprivate func respond(with data: Data, type: String) {
    let headers = ["Content-Type": type, "Content-Length": "\(data.count)", "X-Content-Type-Options": "nosniff"]
    didReceive(HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!)
    didReceive(data)
    didFinish()
  }
}
