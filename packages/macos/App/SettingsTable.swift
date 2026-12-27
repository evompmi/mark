import Foundation
import MarkTextCore

/// One line of the settings window.
struct Setting: Identifiable {
  struct Option {
    var title: String
    var value: AnyHashable
  }

  enum Kind {
    case toggle
    case choice([Option])
    case number(ClosedRange<Double>, step: Double, unit: String)
    case text(prompt: String)
    case code
    case lines(prompt: String)
    case font
    case folder
    /// A path that can also be typed.
    case path(isFolder: Bool, prompt: String)
    case theme(dark: Bool?)
  }

  let id: String
  let title: String
  var note: String?
  let kind: Kind
  /// Shown only while another setting has a certain value.
  var condition: (key: String, value: AnyHashable)?

  init(id: String, title: String.LocalizationValue, note: String.LocalizationValue? = nil, kind: Kind, condition: (key: String, value: AnyHashable)? = nil) {
    self.id = id
    self.title = String(localized: title)
    self.note = note.map { String(localized: $0) }
    self.kind = kind
    self.condition = condition
  }
}

struct SettingsSection: Identifiable {
  var id: String { title }
  let title: String
  let settings: [Setting]

  init(name: String, settings: [Setting]) {
    title = name
    self.settings = settings
  }

  init(title: String.LocalizationValue, settings: [Setting]) { self.init(name: String(localized: title), settings: settings) }
}

enum SettingsPage: String, CaseIterable, Identifiable {
  case general
  case appearance
  case editing
  case files
  case markdown
  case images
  case shortcuts

  var id: String { rawValue }

  var title: String {
    switch self {
    case .general: String(localized: "General")
    case .appearance: String(localized: "Appearance")
    case .editing: String(localized: "Editing")
    case .files: String(localized: "Files & Saving")
    case .markdown: String(localized: "Markdown")
    case .images: String(localized: "Images")
    case .shortcuts: String(localized: "Shortcuts")
    }
  }

  var symbol: String {
    switch self {
    case .general: "gearshape"
    case .appearance: "paintpalette"
    case .editing: "pencil"
    case .files: "doc"
    case .markdown: "number"
    case .images: "photo"
    case .shortcuts: "command"
    }
  }

  var sections: [SettingsSection] {
    switch self {
    case .general:
      [
        SettingsSection(
          title: "Language",
          settings: [
            .choice(
              AppLanguage.setting, "Interface language",
              names: [(String(localized: "Same as the system"), "")] + AppLanguage.all.map { ($0.title, $0.name) },
              note: "Changes when you open the app again.")
          ]),
        SettingsSection(
          title: "Opening",
          settings: [
            .choice("defaultOpenMode", "Open files in", [("Edit Mode", "edit"), ("Reading Mode", "read")], note: "New documents can always be edited."),
            .toggle("openFilesInNewWindow", "Open files in a new window", note: "Otherwise they open as tabs."),
            .toggle("openFolderInNewWindow", "Open folders in a new window", note: "Otherwise they are added to the sidebar."),
          ]),
        SettingsSection(
          title: "Sidebar",
          settings: [
            .toggle("openedFilesInSidebar", "Show open files"),
            .toggle("autoRevealInSidebar", "Select the current file"),
            .toggle("openFilesInPreviewMode", "Preview files with a single click", note: "The next preview replaces the tab, unless you edit it."),
            .toggle("showHiddenFiles", "Show hidden files"),
            .choice("fileSortBy", "Sort files by", [("Creation date", "created"), ("Modification date", "modified"), ("Name", "title")]),
            .choice("fileSortOrder", "Order", [("Ascending", "asc"), ("Descending", "desc")]),
            Setting(
              id: "treePathExcludePatterns", title: "Leave out", note: "One pattern per line, such as *.tmp or **/drafts/**.",
              kind: .lines(prompt: "*.tmp")),
          ]),
        SettingsSection(
          title: "Outline",
          settings: [
            .choice("tocPosition", "Show in", [("Left sidebar", "left"), ("Right sidebar", "right")]),
            .toggle("wordWrapInToc", "Wrap long headings"),
          ]),
      ]
    case .appearance:
      [
        SettingsSection(
          title: "Theme",
          settings: [
            .toggle("followSystemTheme", "Follow the system’s light or dark appearance"),
            Setting(id: "theme", title: "Theme", kind: .theme(dark: nil), condition: ("followSystemTheme", false)),
            Setting(id: "lightModeTheme", title: "Light theme", kind: .theme(dark: false), condition: ("followSystemTheme", true)),
            Setting(id: "darkModeTheme", title: "Dark theme", kind: .theme(dark: true), condition: ("followSystemTheme", true)),
          ]),
        SettingsSection(
          title: "Text",
          settings: [
            Setting(id: "editorFontFamily", title: "Font", kind: .font),
            .number("fontSize", "Size", 12...32, step: 1, unit: "px"),
            .number("lineHeight", "Line height", 1.2...2, step: 0.1),
            Setting(id: "codeFontFamily", title: "Code font", kind: .font),
            .number("codeFontSize", "Code block size", 12...28, step: 1, unit: "px"),
            Setting(
              id: "editorLineWidth", title: "Line width", note: "A number with px, ch (characters) or %. Leave empty for the theme’s width.",
              kind: .text(prompt: "80ch")),
          ]),
        SettingsSection(
          title: "Page",
          settings: [
            .choice("zoom", "Zoom", names: stride(from: 0.5, through: 2, by: 0.125).map { (Self.percent($0), $0) }),
            .toggle("hideScrollbar", "Hide scroll bars"),
            Setting(id: "customCss", title: "Custom CSS", note: "Applies to the document, not to the sidebar or tabs.", kind: .code),
          ]),
      ]
    case .editing:
      [
        SettingsSection(
          title: "Typing",
          settings: [
            .toggle("autoPairBracket", "Close brackets"),
            .toggle("autoPairQuote", "Close quotation marks"),
            .toggle("autoPairMarkdownSyntax", "Close Markdown markers", note: "Such as asterisks, underscores and backticks."),
            .choice("tabSize", "Tab key types", Self.spaces, note: "In lists and tables, Tab changes the level or moves between cells."),
            .toggle("autoCheck", "Link parent and child tasks", note: "Checking a task also checks its subtasks."),
            .choice("textDirection", "Text direction", [("Left to right", "ltr"), ("Right to left", "rtl")]),
          ]),
        SettingsSection(
          title: "Code Blocks",
          settings: [
            .toggle("codeBlockLineNumbers", "Show line numbers"),
            .toggle("wrapCodeBlocks", "Wrap long lines"),
            .toggle("trimUnnecessaryCodeBlockEmptyLines", "Remove empty lines at the start and end"),
          ]),
        SettingsSection(
          title: "Source Code",
          settings: [.toggle("sourceCodeLineNumbers", "Show line numbers", note: "In Source Code Mode.")]),
        SettingsSection(
          title: "Hints",
          settings: [
            .toggle("hideQuickInsertHint", "Hide the quick insert hint"),
            .toggle("hideLinkPopup", "Hide link popups"),
          ]),
        SettingsSection(
          title: "Spelling",
          settings: [
            .toggle("spellcheckerEnabled", "Check spelling while typing", note: "Uses the languages from System Settings."),
            .toggle("spellcheckerNoUnderline", "Don’t underline mistakes", when: ("spellcheckerEnabled", true)),
          ]),
      ]
    case .files:
      [
        SettingsSection(
          title: "Saving",
          settings: [
            .toggle("autoSave", "Save automatically"),
            .number("autoSaveDelay", "Wait after the last change", 1000...10000, step: 500, unit: "ms", when: ("autoSave", true)),
          ]),
        SettingsSection(
          title: "At Launch",
          settings: [
            .choice(
              "startUpAction", "Open",
              [
                ("All windows from last time", "restoreAll"), ("The last window", "restoreLastWindow"), ("The last folder", "openLastFolder"),
                ("A certain folder", "folder"), ("An empty document", "blank"),
              ], note: "Unsaved text always comes back."),
            Setting(id: "defaultDirectoryToOpen", title: "Folder", kind: .folder, condition: ("startUpAction", "folder")),
            .toggle("restoreEditors", "Restore tabs"),
            .toggle("restoreLayoutState", "Restore window size and sidebars"),
            .toggle("restoreViewState", "Restore scroll position and selection"),
          ]),
        SettingsSection(
          title: "File Format",
          settings: [
            .choice(
              "endOfLine", "Line endings of new files", [("Default", "default"), ("LF (macOS and Linux)", "lf"), ("CRLF (Windows)", "crlf")],
              note: "Existing files keep theirs."),
            .toggle("autoNormalizeLineEndings", "Change line endings to LF when opening files"),
            .choice("defaultEncoding", "Encoding of new files", names: TextEncoding.displayNames.sorted { $0.value < $1.value }.map { ($0.value, $0.key) }),
            .toggle("autoGuessEncoding", "Detect the encoding of files"),
            .choice("trimTrailingNewline", "Empty lines at the end", [("Remove", 0), ("Keep one", 1), ("As in the file", 2), ("Don’t change", 3)]),
          ]),
        SettingsSection(
          title: "Search in Folders",
          settings: [
            .toggle("searchIncludeHidden", "Include hidden files"),
            .toggle("searchNoIgnore", "Include files that Git ignores"),
            .toggle("searchFollowSymlinks", "Follow symbolic links"),
            Setting(
              id: "searchMaxFileSize", title: "Largest file", note: "Such as 500K or 10M. Leave empty for no limit.", kind: .text(prompt: "10M")),
            Setting(
              id: "searchExclusions", title: "Leave out", note: "One pattern per line, such as *.tmp or **/drafts/**.",
              kind: .lines(prompt: "*.tmp")),
          ]),
        SettingsSection(
          title: "Export",
          settings: [.toggle("showPandocConvert", "Show “Convert with Pandoc” in the File menu", note: "For Word, EPUB, LaTeX and other formats.")]),
      ]
    case .images:
      [
        SettingsSection(
          title: "Inserting",
          settings: [
            .choice(
              "imageInsertAction", "When a picture is pasted or dropped", [("Keep its path", "path"), ("Copy it to a folder", "folder"), ("Upload it", "upload")],
              note: "A picture without a file, such as a screenshot, is always copied or uploaded.")
          ]),
        SettingsSection(
          title: "Uploading",
          settings: [
            .choice(
              "currentUploader", "Upload with", [("PicGo-Core", "picgo"), ("A script", "cliScript")],
              note: "If an upload fails, the picture is copied to a folder.", when: ("imageInsertAction", "upload")),
            Setting(
              id: "cliScript", title: "Script", note: "It gets the picture’s path, and prints the address.",
              kind: .path(isFolder: false, prompt: "/path/to/script"), condition: ("currentUploader", "cliScript")),
          ]),
        SettingsSection(
          title: "Folders",
          settings: [
            Setting(
              id: "imageFolderPath", title: "Image folder", note: "${filename} stands for the document’s name.",
              kind: .path(isFolder: true, prompt: (ImageStore.defaultFolder.path as NSString).abbreviatingWithTildeInPath)),
            .toggle("imagePreferRelativeDirectory", "Prefer a folder near the document", note: "Once the document is saved."),
            .choice(
              "imageRelativeDirectoryBase", "Starting from", [("The document’s folder", "file"), ("The folder in the sidebar", "folder")],
              when: ("imagePreferRelativeDirectory", true)),
            Setting(
              id: "imageRelativeDirectoryName", title: "Folder name", note: "${filename} stands for the document’s name.",
              kind: .text(prompt: "assets"), condition: ("imagePreferRelativeDirectory", true)),
          ]),
      ]
    // These come from the menus.
    case .shortcuts: []
    case .markdown:
      [
        SettingsSection(
          title: "Lists",
          settings: [
            .toggle("preferLooseListItem", "Prefer loose lists", note: "Puts an empty line between items."),
            .choice("bulletListMarker", "Bullet", names: [("-", "-"), ("*", "*"), ("+", "+")]),
            .choice("orderListDelimiter", "After numbers", names: [(".", "."), (")", ")")]),
            .choice("listIndentation", "Indentation", [("DocFX style", "dfm")] + Self.spaces),
          ]),
        SettingsSection(
          title: "Extensions",
          settings: [
            .choice("frontmatterType", "Front matter", [("YAML", "-"), ("TOML", "+"), ("JSON with ;;;", ";"), ("JSON with { }", "{")]),
            .toggle("texMathDollars", "Math with $ and $$"),
            .toggle("texMathGfm", "GitHub math ($`…`$ and ```math)"),
            .toggle("texMathSingleBackslash", "Math with \\(…\\) and \\[…\\]"),
            .toggle("texMathDoubleBackslash", "Math with \\\\(…\\\\) and \\\\[…\\\\]"),
            .toggle("superSubScript", "Superscript and subscript"),
            .toggle("footnote", "Footnotes"),
            .toggle("highlightSyntax", "Highlight (==text==)"),
            .toggle("inlineDiff", "Changes ({+ added +} and {- removed -})"),
            .toggle("githubAlerts", "GitHub alerts"),
            .toggle("multilineBlockquote", "Quotes over several lines (>>>)"),
            .toggle("fancyLists", "Lists with letters and Roman numerals"),
          ]),
        SettingsSection(
          title: "Compatibility",
          settings: [
            .toggle("isHtmlEnabled", "Show HTML"),
            .toggle("softNewlineAsSpace", "Treat single line breaks as spaces"),
            .toggle("cjkEmphasis", "Relaxed emphasis for Chinese, Japanese and Korean"),
          ]),
        SettingsSection(
          title: "Diagrams",
          settings: [
            .choice("mermaidLightTheme", "Mermaid in light themes", names: Self.mermaid),
            .choice("mermaidDarkTheme", "Mermaid in dark themes", names: Self.mermaid),
            .choice("sequenceTheme", "Sequence diagrams", [("Hand drawn", "hand"), ("Simple", "simple")]),
            Setting(
              id: "plantumlServer", title: "PlantUML server", note: "PlantUML diagrams are sent to this server to be drawn.",
              kind: .text(prompt: "https://www.plantuml.com/plantuml")),
          ]),
      ]
    }
  }

  private static let spaces: [(String.LocalizationValue, AnyHashable)] = [("1 space", 1), ("2 spaces", 2), ("3 spaces", 3), ("4 spaces", 4), ("Tab", "tab")]
  private static let mermaid: [(String, AnyHashable)] = [
    "default", "forest", "neutral", "base", "dark", "neo", "neo-dark", "redux", "redux-dark", "redux-color", "redux-dark-color",
  ].map { ($0, $0) }

  private static func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0...1))) }
}

extension Setting {
  static func toggle(_ id: String, _ title: String.LocalizationValue, note: String.LocalizationValue? = nil, when condition: (String, AnyHashable)? = nil) -> Setting {
    Setting(id: id, title: title, note: note, kind: .toggle, condition: condition.map { (key: $0.0, value: $0.1) })
  }

  static func choice(
    _ id: String, _ title: String.LocalizationValue, _ options: [(String.LocalizationValue, AnyHashable)], note: String.LocalizationValue? = nil, when condition: (String, AnyHashable)? = nil
  ) -> Setting {
    choice(id, title, names: options.map { (String(localized: $0.0), $0.1) }, note: note, when: condition)
  }

  /// With options whose names are the same in every language.
  static func choice(
    _ id: String, _ title: String.LocalizationValue, names: [(String, AnyHashable)], note: String.LocalizationValue? = nil, when condition: (String, AnyHashable)? = nil
  ) -> Setting {
    Setting(
      id: id, title: title, note: note, kind: .choice(names.map { Option(title: $0.0, value: $0.1) }),
      condition: condition.map { (key: $0.0, value: $0.1) })
  }

  static func number(
    _ id: String, _ title: String.LocalizationValue, _ range: ClosedRange<Double>, step: Double, unit: String = "", when condition: (String, AnyHashable)? = nil
  ) -> Setting {
    Setting(id: id, title: title, kind: .number(range, step: step, unit: unit), condition: condition.map { (key: $0.0, value: $0.1) })
  }
}
