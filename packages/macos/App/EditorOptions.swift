import Foundation
import MarkTextCore

/// View modes that belong to a window rather than to the settings.
struct ViewModes: Equatable {
  var isFocused = false
  var isTypewriter = false
  /// Shows the Markdown source, where the other two don't apply.
  var isSource = false
}

/// The settings, translated for the engine, the page and for reading files.
enum EditorOptions {
  private static var preferences: Preferences { .shared }

  private static let sharedNames = [
    "preferLooseListItem", "autoPairBracket", "autoPairMarkdownSyntax", "autoPairQuote",
    "trimUnnecessaryCodeBlockEmptyLines", "bulletListMarker", "orderListDelimiter", "tabSize",
    "fontSize", "lineHeight", "codeFontSize", "wrapCodeBlocks",
    "codeBlockLineNumbers", "listIndentation", "frontmatterType", "cjkEmphasis", "superSubScript", "footnote",
    "texMathDollars", "texMathGfm", "texMathSingleBackslash", "texMathDoubleBackslash", "fancyLists",
    "highlightSyntax", "inlineDiff", "multilineBlockquote", "githubAlerts", "softNewlineAsSpace",
    "hideQuickInsertHint", "hideLinkPopup", "autoCheck", "sequenceTheme", "plantumlServer",
  ]

  static var engine: [String: Any] {
    var options = Dictionary(uniqueKeysWithValues: sharedNames.compactMap { name in preferences[name].map { (name, $0) } })
    options["editorFontFamily"] = fontFamily("editorFontFamily", fallback: "-apple-system, sans-serif")
    options["codeFontFamily"] = fontFamily("codeFontFamily", fallback: "Menlo, monospace")
    options["disableHtml"] = !preferences.bool("isHtmlEnabled")
    options["spellcheckEnabled"] = preferences.bool("spellcheckerEnabled")
    options["spellcheckHideMarks"] = preferences.bool("spellcheckerNoUnderline")
    return options
  }

  private static func fontFamily(_ key: String, fallback: String) -> String {
    let name = preferences.string(key).trimmingCharacters(in: .whitespaces)
    if name.isEmpty { return fallback }
    // A list, or a name that is already quoted, is the user's own CSS.
    return (name.contains(",") || name.contains("\"") ? name : "\"\(name)\"") + ", " + fallback
  }

  /// What the page needs besides the engine's options.
  static func appearance(_ modes: ViewModes) -> [String: Any] {
    var values: [String: Any] = [:]
    for name in ["mermaidLightTheme", "mermaidDarkTheme", "editorLineWidth", "customCss", "textDirection"] { values[name] = preferences.string(name) }
    values["hideScrollbar"] = preferences.bool("hideScrollbar")
    values["theme"] = ThemeModel.shared.current.id
    values["focusMode"] = modes.isFocused
    values["typewriter"] = modes.isTypewriter
    for name in ["texMathDollars", "texMathGfm", "texMathSingleBackslash", "texMathDoubleBackslash", "sourceCodeLineNumbers"] {
      values[name] = preferences.bool(name)
    }
    values["codeFontFamily"] = fontFamily("codeFontFamily", fallback: "Menlo, monospace")
    values["language"] = AppLanguage.current
    values["viewerLabels"] = [
      "title": String(localized: "Preview"), "close": String(localized: "Close"), "zoomIn": String(localized: "Zoom In"),
      "zoomOut": String(localized: "Zoom Out"), "actualSize": String(localized: "Actual Size"), "fit": String(localized: "Fit to Window"),
      "copy": String(localized: "Copy Image"), "copied": String(localized: "Copied"), "saveSvg": String(localized: "Save as SVG…"),
      "savePng": String(localized: "Save as PNG…"),
    ]
    values["codeFontSize"] = preferences.double("codeFontSize")
    return values
  }

  static var zoom: Double { min(max(preferences.double("zoom"), 0.5), 2) }

  // MARK: Files

  static var autosaves: Bool { preferences.bool("autoSave") }
  static var autosaveDelay: Duration { .milliseconds(Int(preferences.double("autoSaveDelay"))) }
  static var opensReadOnly: Bool { preferences.string("defaultOpenMode") == "read" }

  static var loading: LoadOptions {
    var options = LoadOptions()
    options.preferredLineEnding = LineEnding(rawValue: preferences.string("endOfLine")) ?? .lf
    options.guessEncoding = preferences.bool("autoGuessEncoding")
    options.normalizeLineEndings = preferences.bool("autoNormalizeLineEndings")
    options.trailingNewline = trailingNewline
    return options
  }

  private static var trailingNewline: TrailingNewline { TrailingNewline(rawValue: Int(preferences.double("trimTrailingNewline"))) ?? .preserve }

  static var newDocument: DocumentFormat {
    // A new document has nothing to preserve.
    DocumentFormat(
      encoding: TextEncoding(preferences.string("defaultEncoding")), lineEnding: loading.preferredLineEnding,
      trailingNewline: trailingNewline == .preserve ? .ensureSingle : trailingNewline)
  }

  static var restoring: RestoreOptions {
    var options = RestoreOptions()
    options.action = .init(rawValue: preferences.string("startUpAction")) ?? .restoreAll
    options.layout = preferences.bool("restoreLayoutState")
    options.tabs = preferences.bool("restoreEditors")
    options.positions = preferences.bool("restoreViewState")
    return options
  }

  static var pandocSyntax: Pandoc.Syntax {
    var syntax = Pandoc.Syntax()
    syntax.alerts = preferences.bool("githubAlerts")
    syntax.superSubScript = preferences.bool("superSubScript")
    syntax.footnotes = preferences.bool("footnote")
    syntax.mathDollars = preferences.bool("texMathDollars")
    syntax.mathGfm = preferences.bool("texMathGfm")
    syntax.mathSingleBackslash = preferences.bool("texMathSingleBackslash")
    syntax.mathDoubleBackslash = preferences.bool("texMathDoubleBackslash")
    syntax.fancyLists = preferences.bool("fancyLists")
    return syntax
  }

  // MARK: Folders

  static var searchScope: SearchScope {
    var scope = SearchScope()
    scope.exclusions = preferences["searchExclusions"] as? [String] ?? []
    scope.maxFileSize = preferences.string("searchMaxFileSize")
    scope.includeHidden = preferences.bool("searchIncludeHidden")
    scope.ignoreGitignore = preferences.bool("searchNoIgnore")
    scope.followLinks = preferences.bool("searchFollowSymlinks")
    return scope
  }

  static var folderRules: FolderRules {
    var rules = FolderRules()
    rules.sort = FolderSort(
      key: FolderSort.Key(rawValue: preferences.string("fileSortBy")) ?? .title, descending: preferences.string("fileSortOrder") == "desc")
    rules.showsHidden = preferences.bool("showHiddenFiles")
    rules.exclusions = preferences["treePathExcludePatterns"] as? [String] ?? []
    return rules
  }

  static var opensPreviews: Bool { preferences.bool("openFilesInPreviewMode") }
  static var revealsCurrentFile: Bool { preferences.bool("autoRevealInSidebar") }
  static var showsOutlineInSidebar: Bool { preferences.string("tocPosition") == "left" }
}
