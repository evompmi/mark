import MarkTextCore
import SwiftUI

struct SidebarView: View {
  @Bindable var workspace: Workspace
  let folderOutline: FolderOutlineController
  weak let actions: (any WorkspaceActions)?

  var body: some View {
    VStack(spacing: 0) {
      Picker("Sidebar", selection: $workspace.pane) {
        Label("Files", systemImage: "folder").tag(Workspace.Pane.files)
        Label("Search", systemImage: "magnifyingglass").tag(Workspace.Pane.search)
        if EditorOptions.showsOutlineInSidebar { Label("Outline", systemImage: "list.bullet.indent").tag(Workspace.Pane.outline) }
      }
      .pickerStyle(.segmented)
      .labelStyle(.iconOnly)
      .labelsHidden()
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      switch workspace.pane {
      case .files: FilesPane(workspace: workspace, folderOutline: folderOutline, actions: actions)
      case .search: SearchPane(search: workspace.folderSearch, hasFolders: !workspace.folders.roots.isEmpty, actions: actions)
      case .outline: OutlineView(workspace: workspace).frame(maxHeight: .infinity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .themeBackground(\.sidebar)
  }
}

private struct FilesPane: View {
  let workspace: Workspace
  let folderOutline: FolderOutlineController
  weak let actions: (any WorkspaceActions)?
  @AppStorage("showsOpenFiles") private var showsOpenFiles = true

  var body: some View {
    VStack(spacing: 0) {
      if !workspace.tabs.isEmpty, Preferences.shared.bool("openedFilesInSidebar") {
        DisclosureGroup("Open Files", isExpanded: $showsOpenFiles) {
          ScrollView {
            VStack(spacing: 0) {
              ForEach(workspace.tabs) { tab in OpenFileRow(tab: tab, isCurrent: tab === workspace.current, actions: actions) }
            }
          }
          .frame(maxHeight: min(CGFloat(workspace.tabs.count) * OpenFileRow.height, 180))
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
      }
      if workspace.folders.roots.isEmpty {
        ContentUnavailableView {
          Label("No Folder", systemImage: "folder")
        } description: {
          Text("Add a folder to see its Markdown files here.")
        } actions: {
          Button("Add Folder…") { actions?.addFolder(nil) }
        }
      } else {
        FolderOutline(controller: folderOutline, currentFile: workspace.current?.url)
        HStack {
          Button("Add Folder", systemImage: "plus") { actions?.addFolder(nil) }
            .labelStyle(.iconOnly).buttonStyle(.borderless).help("Add Folder")
          Spacer()
        }
        .padding(8)
      }
    }
  }
}

private struct OpenFileRow: View {
  static let height: CGFloat = 24
  let tab: DocumentModel
  let isCurrent: Bool
  weak let actions: (any WorkspaceActions)?
  @State private var isHovered = false

  var body: some View {
    HStack(spacing: 6) {
      Text(tab.title).italic(tab.isPreview).lineLimit(1).truncationMode(.middle)
      Spacer(minLength: 0)
      TabCloseButton(tab: tab, isVisible: isHovered, close: { actions?.close([tab]) })
    }
    .padding(.horizontal, 6)
    .frame(height: Self.height)
    .background(isCurrent ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 5))
    .contentShape(.rect)
    .onTapGesture { actions?.select(tab) }
    .onHover { isHovered = $0 }
    .contextMenu { TabMenu(tab: tab, actions: actions) }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
  }
}

struct SearchPane: View {
  @Bindable var search: FolderSearch
  let hasFolders: Bool
  weak let actions: (any WorkspaceActions)?
  @FocusState private var isFocused: Bool

  var body: some View {
    VStack(spacing: 6) {
      HStack(spacing: 4) {
        TextField("Search in folders", text: $search.query.text)
          .textFieldStyle(.roundedBorder)
          .focused($isFocused)
        if search.isRunning { ProgressView().controlSize(.small) }
      }
      SearchToggles(
        isCaseSensitive: $search.query.isCaseSensitive, isWholeWord: $search.query.isWholeWord,
        isRegularExpression: $search.query.isRegularExpression)
      if let message = search.message { Text(message).font(.callout).foregroundStyle(.secondary) }
      if !hasFolders {
        ContentUnavailableView("No Folder", systemImage: "folder", description: Text("Add a folder to search in it."))
      } else {
        List {
          ForEach(search.results, id: \.url) { file in FileResult(file: file, actions: actions) }
        }
        .listStyle(.sidebar)
      }
    }
    .padding(.horizontal, 10)
    .onChange(of: search.focusRequest, initial: true) { isFocused = true }
  }
}

private struct FileResult: View {
  let file: FileMatches
  weak let actions: (any WorkspaceActions)?
  @State private var isExpanded: Bool
  @State private var limit = 10

  init(file: FileMatches, actions: (any WorkspaceActions)?) {
    self.file = file
    self.actions = actions
    _isExpanded = State(initialValue: file.matches.count <= 20)
  }

  var body: some View {
    DisclosureGroup(isExpanded: $isExpanded) {
      ForEach(file.matches.prefix(limit), id: \.self) { match in
        Button { actions?.openFile(file.url, showing: match) } label: {
          Text(preview(of: match)).font(.callout).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
      }
      if file.matches.count > limit {
        Button("Show \(min(15, file.matches.count - limit)) More") { limit += 15 }.buttonStyle(.link).font(.callout)
      }
    } label: {
      HStack {
        Text(file.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
        Spacer()
        Text("\(file.matches.count)").font(.caption).foregroundStyle(.secondary)
      }
      .help(file.url.path)
    }
  }

  private func preview(of match: TextMatch) -> AttributedString {
    let units = Array(match.lineText.utf16)
    func text(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
    // Start close to the match, so it is visible in a narrow sidebar.
    let start = max(0, match.range.lowerBound - 20)
    var result = AttributedString((start > 0 ? "…" : "") + text(start..<match.range.lowerBound))
    var found = AttributedString(text(match.range))
    found.backgroundColor = .yellow.opacity(0.4)
    result += found
    result += AttributedString(text(match.range.upperBound..<min(units.count, match.range.upperBound + 120)))
    return result
  }
}

struct SearchToggles: View {
  @Binding var isCaseSensitive: Bool
  @Binding var isWholeWord: Bool
  @Binding var isRegularExpression: Bool

  var body: some View {
    HStack(spacing: 4) {
      Toggle("Match Case", systemImage: "textformat", isOn: $isCaseSensitive).help("Match Case")
      Toggle("Whole Words", systemImage: "textformat.abc.dottedunderline", isOn: $isWholeWord).help("Whole Words")
      Toggle("Regular Expression", systemImage: "asterisk", isOn: $isRegularExpression).help("Regular Expression")
    }
    .toggleStyle(.button)
    .labelStyle(.iconOnly)
    .controlSize(.small)
  }
}

/// Hides or shows the headings below one.
private struct OutlineArrow: View {
  let document: DocumentModel
  let row: DocumentModel.OutlineRow

  var body: some View {
    let isCollapsed = document.collapsedHeadings.contains(row.id)
    Button(isCollapsed ? "Expand" : "Collapse", systemImage: "chevron.right") {
      document.collapsedHeadings.formSymmetricDifference([row.id])
    }
    .labelStyle(.iconOnly)
    .buttonStyle(.plain)
    .font(.caption2)
    .foregroundStyle(.secondary)
    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
    .frame(width: 14)
    .opacity(row.hasChildren ? 1 : 0)
    .disabled(!row.hasChildren)
    .accessibilityHidden(!row.hasChildren)
  }
}

/// The document's headings.
struct OutlineView: View {
  let workspace: Workspace

  var body: some View {
    if let document = workspace.current, !document.headings.isEmpty {
      let top = document.headings.map(\.level).min() ?? 1
      let active = document.activeOutlineRow
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(document.outline) { row in
              let heading = row.heading
              let isActive = heading.id == active
              HStack(alignment: .firstTextBaseline, spacing: 2) {
              OutlineArrow(document: document, row: row)
              Button { document.bridge?.reveal(heading: heading.id) } label: {
                Text(heading.text.isEmpty ? String(localized: "Untitled") : heading.text)
                  .lineLimit(Preferences.shared.bool("wordWrapInToc") ? nil : 1)
                  .fontWeight(isActive ? .semibold : .regular)
                  .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                  .padding(.vertical, 4)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .contentShape(.rect)
              }
              .buttonStyle(.plain)
              }
              .padding(.leading, CGFloat(heading.level - top) * 14)
              .id(heading.id)
            }
          }
          .padding(12)
        }
        .onChange(of: active) { _, id in if let id { proxy.scrollTo(id) } }
      }
    } else {
      ContentUnavailableView("No Headings", systemImage: "list.bullet.indent", description: Text("Headings in the document appear here."))
    }
  }
}
