import AppKit
import SwiftUI

final class SettingsWindow {
  private static var window: NSWindow?

  static func show() {
    if window == nil {
      let new = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
      new.title = String(localized: "Settings")
      new.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
      new.setContentSize(NSSize(width: 780, height: 600))
      new.isReleasedWhenClosed = false
      new.isRestorable = false
      new.center()
      window = new
    }
    window?.makeKeyAndOrderFront(nil)
  }
}

struct SettingsView: View {
  @State var page: SettingsPage? = .general
  @State private var query = ""

  var body: some View {
    NavigationSplitView {
      List(SettingsPage.allCases, selection: $page) { page in Label(page.title, systemImage: page.symbol).tag(page) }
        .navigationSplitViewColumnWidth(215)
        .searchable(text: $query, placement: .sidebar, prompt: "Search")
    } detail: {
      let sections = query.isEmpty ? (page ?? .general).sections : Self.sections(matching: query)
      let showsShortcuts = query.isEmpty ? page == .shortcuts : !ShortcutsView.entries(matching: query).isEmpty
      if sections.isEmpty, !showsShortcuts {
        ContentUnavailableView.search(text: query)
      } else {
        Form {
          ForEach(sections) { section in
            Section(section.title) { ForEach(section.settings) { SettingRow(setting: $0) } }
          }
          if showsShortcuts {
            ShortcutsView(query: query)
          } else if query.isEmpty {
            Button("Restore Defaults") { sections.flatMap(\.settings).forEach { Preferences.shared[$0.id] = nil } }
          }
        }
        .formStyle(.grouped)
        .navigationTitle(query.isEmpty ? (page ?? .general).title : String(localized: "Results"))
      }
    }
    .frame(minWidth: 640, minHeight: 400)
  }

  /// Settings whose text contains every word.
  static func sections(matching query: String) -> [SettingsSection] {
    let words = query.split(separator: " ")
    return SettingsPage.allCases.flatMap { page in
      page.sections.compactMap { section in
        let found = section.settings.filter { setting in
          let text = [page.title, section.title, setting.title, setting.note ?? "", setting.id].joined(separator: " ")
          return words.allSatisfy { text.localizedStandardContains($0) }
        }
        return found.isEmpty ? nil : SettingsSection(name: "\(page.title): \(section.title)", settings: found)
      }
    }
  }
}

private struct SettingRow: View {
  let setting: Setting
  private var preferences: Preferences { .shared }

  var body: some View {
    if setting.condition.map({ preferences[$0.key] as? AnyHashable == $0.value }) ?? true {
      control
    }
  }

  @ViewBuilder private var control: some View {
    switch setting.kind {
    case .toggle:
      Toggle(isOn: Binding { preferences.bool(setting.id) } set: { preferences[setting.id] = $0 }) { label }
    case .choice(let options):
      // Values can be numbers or text, so the picker works with positions.
      let selected = options.firstIndex { $0.value == preferences[setting.id] as? AnyHashable } ?? -1
      Picker(selection: Binding { selected } set: { preferences[setting.id] = options[$0].value.base }) {
        ForEach(options.indices, id: \.self) { Text(options[$0].title).tag($0) }
      } label: { label }
    case .number(let range, let step, let unit):
      let value = preferences.double(setting.id)
      LabeledContent {
        HStack {
          Slider(value: Binding { value } set: { preferences[setting.id] = ($0 / step).rounded() * step }, in: range)
            .frame(width: 160)
          Text("\(value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)").monospacedDigit().frame(width: 70, alignment: .trailing)
        }
      } label: { label }
    case .text(let prompt):
      TextField(text: text, prompt: Text(prompt)) { label }
    case .code: editor(text)
    case .lines:
      editor(
        Binding { (preferences[setting.id] as? [String] ?? []).joined(separator: "\n") } set: {
          preferences[setting.id] = $0.isEmpty ? [] : $0.components(separatedBy: "\n")
        })
    case .font: FontRow(name: text) { label }
    case .folder:
      LabeledContent {
        HStack {
          Text(preferences.string(setting.id).isEmpty ? String(localized: "None") : preferences.string(setting.id)).lineLimit(1).truncationMode(.middle)
          Button("Choose…") { choose(isFolder: true) }
        }
      } label: { label }
    case .path(let isFolder, let prompt):
      LabeledContent {
        HStack {
          TextField(setting.title, text: text, prompt: Text(prompt)).labelsHidden()
          Button("Choose…") { choose(isFolder: isFolder) }
        }
      } label: { label }
    case .theme(let isDark): ThemePicker(title: setting.title, isDark: isDark, selection: text)
    }
  }

  private var text: Binding<String> { Binding { preferences.string(setting.id) } set: { preferences[setting.id] = $0 } }

  @ViewBuilder private var label: some View {
    Text(setting.title)
    if let note = setting.note { Text(note) }
  }

  private func editor(_ text: Binding<String>) -> some View {
    VStack(alignment: .leading) {
      Text(setting.title)
      if let note = setting.note { Text(note).font(.callout).foregroundStyle(.secondary) }
      TextEditor(text: text).font(.body.monospaced()).frame(height: 90).accessibilityLabel(setting.title)
    }
  }

  private func choose(isFolder: Bool) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = isFolder
    panel.canChooseFiles = !isFolder
    panel.canCreateDirectories = isFolder
    Task { if await panel.begin() == .OK, let url = panel.url { preferences[setting.id] = url.path } }
  }
}

private struct FontRow<Label: View>: View {
  @Binding var name: String
  @ViewBuilder let label: Label

  var body: some View {
    LabeledContent {
      HStack {
        TextField("Font", text: $name).labelsHidden()
        Menu("Choose") {
          ForEach(NSFontManager.shared.availableFontFamilies, id: \.self) { family in Button(family) { name = family } }
        }
        .fixedSize()
      }
    } label: { label }
  }
}

private struct ThemePicker: View {
  let title: String
  /// `nil` shows light and dark themes.
  let isDark: Bool?
  @Binding var selection: String

  var body: some View {
    VStack(alignment: .leading) {
      Text(title)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
        ForEach(Theme.all.filter { isDark == nil || $0.isDark == isDark }) { theme in
          Button { selection = theme.id } label: { ThemePreview(theme: theme, isSelected: theme.id == selection) }
            .buttonStyle(.plain)
            .accessibilityLabel(theme.title)
            .accessibilityAddTraits(theme.id == selection ? .isSelected : [])
        }
      }
    }
  }
}

private struct ThemePreview: View {
  let theme: Theme
  let isSelected: Bool

  var body: some View {
    VStack(spacing: 4) {
      HStack(spacing: 0) {
        Color(nsColor: theme.sidebar).frame(width: 22)
        VStack(alignment: .leading, spacing: 5) {
          Capsule().fill(Color(nsColor: theme.accent)).frame(width: 34, height: 5)
          Capsule().fill(Color(nsColor: theme.text)).frame(width: 56, height: 3)
          Capsule().fill(Color(nsColor: theme.text)).frame(width: 46, height: 3)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color(nsColor: theme.background))
      }
      .frame(height: 46)
      .clipShape(.rect(cornerRadius: 6))
      .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isSelected ? 3 : 1) }
      Text(theme.title).font(.caption).lineLimit(1)
    }
    .contentShape(.rect)
  }
}
