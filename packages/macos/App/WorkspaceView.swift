import MarkTextCore
import SwiftUI

/// What the interface asks the window to do with documents. Views hold it weakly: the window keeps its
/// views, so a strong reference back would keep every closed window and its editors alive.
@MainActor protocol WorkspaceActions: FolderActions {
  func select(_ tab: DocumentModel)
  func close(_ tabs: [DocumentModel])
  func newTab()
  func rename(_ tab: DocumentModel)
  func revealInSidebar(_ tab: DocumentModel)
  func revert(_ tab: DocumentModel)
  func saveCopy(_ tab: DocumentModel)
  func openFile(_ url: URL, showing match: TextMatch)
  var allTabs: [DocumentModel] { get }
}

/// Everything to the right of the sidebar.
struct WorkspaceView: View {
  let workspace: Workspace
  let editor: EditorContainer
  weak let actions: (any WorkspaceActions)?

  var body: some View {
    VStack(spacing: 0) {
      if workspace.showsTabBar, !workspace.tabs.isEmpty {
        TabStrip(workspace: workspace, actions: actions)
        Divider()
      }
      if let document = workspace.current {
        if workspace.find.isVisible {
          FindBar(find: workspace.find, document: document)
          Divider()
        }
        if let notice = document.notice {
          NoticeBar(notice: notice, document: document, actions: actions)
        }
      }
      // Always present, so that a new tab's editor can take the focus at once.
      EditorSurface(container: editor).overlay {
        if workspace.current == nil {
          ContentUnavailableView {
            Label("No Open Files", systemImage: "doc.text")
          } actions: {
            Button("New File") { actions?.newTab() }
          }
        }
      }
      if let document = workspace.current {
        Divider()
        StatusBar(document: document)
      }
    }
  }
}

private struct EditorSurface: NSViewRepresentable {
  let container: EditorContainer

  func makeNSView(context: Context) -> EditorContainer { container }
  func updateNSView(_ view: EditorContainer, context: Context) {}
}

// MARK: - Tabs

private struct TabStrip: View {
  let workspace: Workspace
  weak let actions: (any WorkspaceActions)?
  /// Left and right edge of each tab.
  @State private var positions: [UUID: ClosedRange<CGFloat>] = [:]

  var body: some View {
    HStack(spacing: 0) {
      ScrollViewReader { proxy in
        ScrollView(.horizontal) {
          HStack(spacing: 2) {
            ForEach(workspace.tabs) { tab in
              TabItem(tab: tab, isCurrent: tab === workspace.current, actions: actions)
                .onGeometryChange(for: ClosedRange<CGFloat>.self) { proxy in
                  let frame = proxy.frame(in: .named("tabs"))
                  return frame.minX...frame.maxX
                } action: { positions[tab.id] = $0 }
                // SwiftUI's `reorderable` never releases its items (macOS 27.3), which would leak
                // every closed document.
                .gesture(
                  DragGesture(minimumDistance: 6, coordinateSpace: .named("tabs")).onChanged { drag in
                    withAnimation(.snappy(duration: 0.15)) { workspace.drag(tab.id, to: drag.location.x, positions: positions) }
                  })
            }
          }
          .coordinateSpace(.named("tabs"))
          .padding(4)
        }
        .scrollIndicators(.never)
        .onChange(of: workspace.current?.id) { _, id in if let id { withAnimation { proxy.scrollTo(id) } } }
      }
      Button("New Tab", systemImage: "plus") { actions?.newTab() }
        .labelStyle(.iconOnly).buttonStyle(.borderless).help("New Tab").padding(.horizontal, 8)
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

private struct TabItem: View {
  let tab: DocumentModel
  let isCurrent: Bool
  weak let actions: (any WorkspaceActions)?
  @State private var isHovered = false

  var body: some View {
    HStack(spacing: 6) {
      Text(tab.title).italic(tab.isPreview).lineLimit(1).truncationMode(.middle).frame(maxWidth: 200)
      TabCloseButton(tab: tab, isVisible: isHovered || isCurrent, close: { actions?.close([tab]) })
    }
    .font(.callout)
    .padding(.leading, 10)
    .padding(.trailing, 6)
    .padding(.vertical, 5)
    .background(isCurrent ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
    .contentShape(.rect)
    .onTapGesture(count: 2) { tab.isPreview = false }
    .simultaneousGesture(TapGesture().onEnded { actions?.select(tab) })
    .onHover { isHovered = $0 }
    .help(tab.url?.path ?? String(localized: "Not saved yet"))
    .contextMenu { TabMenu(tab: tab, actions: actions) }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
  }
}

/// Shows a dot for unsaved changes until the pointer is over it.
struct TabCloseButton: View {
  let tab: DocumentModel
  let isVisible: Bool
  let close: () -> Void
  @State private var isHovered = false

  var body: some View {
    Button("Close", systemImage: tab.isEdited && !isHovered ? "circle.fill" : "xmark", action: close)
      .labelStyle(.iconOnly)
      .buttonStyle(.borderless)
      .imageScale(.small)
      .opacity(isVisible || tab.isEdited ? 1 : 0)
      .onHover { isHovered = $0 }
      .help(tab.isEdited ? String(localized: "Unsaved changes") : String(localized: "Close Tab"))
  }
}

struct TabMenu: View {
  let tab: DocumentModel
  weak let actions: (any WorkspaceActions)?

  var body: some View {
    Button("Close") { actions?.close([tab]) }
    Button("Close Others") { closeAll { $0 !== tab } }
    Button("Close Saved") { closeAll { !$0.isEdited } }
    Button("Close All") { closeAll { _ in true } }
    Divider()
    Group {
      Button("Rename…") { actions?.rename(tab) }
      Button("Copy Path") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(tab.url?.path ?? "", forType: .string)
      }
      Button("Show in Finder") { if let url = tab.url { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
      Button("Show in Sidebar") { actions?.revealInSidebar(tab) }
    }
    .disabled(tab.url == nil)
  }

  private func closeAll(_ isIncluded: (DocumentModel) -> Bool) {
    if let actions { actions.close(actions.allTabs.filter(isIncluded)) }
  }
}

// MARK: - Find

private struct FindBar: View {
  private enum Field { case text, replacement }

  @Bindable var find: FindModel
  let document: DocumentModel
  @FocusState private var focus: Field?

  private var status: String {
    if find.text.isEmpty { return "" }
    let search = document.search
    return search.count == 0 ? String(localized: "No results") : String(localized: "\((search.index ?? -1) + 1) of \(search.count)")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        Button("Replace", systemImage: find.isReplacing ? "chevron.down" : "chevron.right") { find.isReplacing.toggle() }
          .labelStyle(.iconOnly).buttonStyle(.borderless).help(find.isReplacing ? "Hide Replace" : "Show Replace")
        TextField("Find", text: $find.text)
          .textFieldStyle(.roundedBorder)
          .focused($focus, equals: .text)
          .onKeyPress(.return, phases: .down) { press in
            Task { await find.find(next: !press.modifiers.contains(.shift)) }
            return .handled
          }
        Text(status).font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
        SearchToggles(
          isCaseSensitive: $find.options.isCaseSensitive, isWholeWord: $find.options.isWholeWord,
          isRegularExpression: $find.options.isRegularExpression)
        ControlGroup {
          Button("Previous", systemImage: "chevron.left") { Task { await find.find(next: false) } }
          Button("Next", systemImage: "chevron.right") { Task { await find.find(next: true) } }
        }
        .labelStyle(.iconOnly)
        .fixedSize()
        .disabled(document.search.count == 0)
        Button("Done") { find.hide() }
      }
      if let error = document.search.error { Text(error).font(.callout).foregroundStyle(.red).padding(.leading, 24) }
      if find.isReplacing {
        HStack(spacing: 8) {
          TextField("Replace", text: $find.replacement)
            .textFieldStyle(.roundedBorder)
            .focused($focus, equals: .replacement)
            .onSubmit { Task { await find.replace(all: false) } }
          Group {
            Button("Replace") { Task { await find.replace(all: false) } }
            Button("Replace All") { Task { await find.replace(all: true) } }
          }
          .disabled(document.isReadOnly)
        }
        .disabled(document.search.count == 0 && focus != .replacement)
        .padding(.leading, 24)
      }
    }
    .controlSize(.regular)
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .onExitCommand { find.hide() }
    .onChange(of: find.focusRequest, initial: true) {
      focus = .text
      // The field selects its text when it gets the focus, but not if it already had it.
      Task { NSApp.sendAction(#selector(NSText.selectAll), to: nil, from: nil) }
    }
  }
}

// MARK: - Bars

private struct NoticeBar: View {
  let notice: Notice
  let document: DocumentModel
  weak let actions: (any WorkspaceActions)?

  var body: some View {
    HStack {
      Label(notice.text, systemImage: "info.circle")
      Spacer()
      if notice.action == .resolveConflict {
        Group {
          Button("Use Version on Disk") { actions?.revert(document) }.help("Undo brings your changes back.")
          Button("Keep Mine", action: document.keepOwnVersion).help("Saving replaces the version on disk.")
          Button("Save Mine As…") { actions?.saveCopy(document) }
        }
        .controlSize(.small)
      }
      if case .reveal(let file) = notice.action {
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }.controlSize(.small)
      }
      Button("Dismiss", systemImage: "xmark", action: document.dismissNotice).labelStyle(.iconOnly).buttonStyle(.borderless)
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
      Text("\(document.words) words")
      Spacer()
      if document.isReadOnly {
        Button("Reading Mode", systemImage: "lock.fill") { document.setReadOnly(false) }
          .buttonStyle(.borderless)
          .help("Switch to Edit Mode")
      }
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
