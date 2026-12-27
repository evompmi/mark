import MarkTextCore
import SwiftUI

struct DocumentView: View {
  @Bindable var document: DocumentModel

  var body: some View {
    VStack(spacing: 0) {
      if let notice = document.notice { NoticeBar(text: notice, dismiss: document.dismissNotice) }
      EditorSurface(webView: document.bridge.webView)
      Divider()
      StatusBar(document: document)
    }
  }
}

private struct EditorSurface: NSViewRepresentable {
  let webView: EditorWebView

  func makeNSView(context: Context) -> EditorWebView { webView }
  func updateNSView(_ view: EditorWebView, context: Context) {}
}

private struct NoticeBar: View {
  let text: String
  let dismiss: () -> Void

  var body: some View {
    HStack {
      Label(text, systemImage: "info.circle")
      Spacer()
      Button("Dismiss", systemImage: "xmark", action: dismiss).labelStyle(.iconOnly).buttonStyle(.borderless)
    }
    .font(.callout)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(.yellow.opacity(0.15))
  }
}

private struct StatusBar: View {
  @Bindable var document: DocumentModel

  private var encodingNames: [String] {
    TextEncoding.displayNames.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }.map(\.key)
  }

  var body: some View {
    HStack(spacing: 16) {
      Text("^[\(document.words) word](inflect: true)")
      Spacer()
      Menu(document.format.lineEnding.displayName) {
        Picker("Line Endings", selection: $document.format.lineEnding) {
          Text("LF (macOS and Linux)").tag(LineEnding.lf)
          Text("CRLF (Windows)").tag(LineEnding.crlf)
        }
        .pickerStyle(.inline)
      }
      .accessibilityLabel("Line endings")
      Menu(document.format.encoding.displayName) {
        Picker("Save With Encoding", selection: $document.format.encoding.name) {
          ForEach(encodingNames, id: \.self) { Text(TextEncoding($0).displayName).tag($0) }
        }
        .pickerStyle(.inline)
      }
      .accessibilityLabel("Text encoding")
    }
    .menuStyle(.borderlessButton)
    .fixedSize(horizontal: false, vertical: true)
    .font(.caption)
    .foregroundStyle(.secondary)
    .padding(.horizontal, 12)
    .padding(.vertical, 5)
  }
}
