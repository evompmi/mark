import Foundation
import MarkTextCore

/// MarkText's default preferences, translated for the engine and for reading files.
enum EditorOptions {
  static let spellingKey = "checkSpelling"

  private static let preferences: [String: Any] = {
    let url = Bundle.main.url(forResource: "DefaultPreferences", withExtension: "json")!
    return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
  }()

  private static let sharedNames = [
    "preferLooseListItem", "autoPairBracket", "autoPairMarkdownSyntax", "autoPairQuote",
    "trimUnnecessaryCodeBlockEmptyLines", "bulletListMarker", "orderListDelimiter", "tabSize",
    "fontSize", "lineHeight", "editorFontFamily", "codeFontSize", "codeFontFamily", "wrapCodeBlocks",
    "codeBlockLineNumbers", "listIndentation", "frontmatterType", "superSubScript", "footnote",
    "texMathDollars", "texMathGfm", "texMathSingleBackslash", "texMathDoubleBackslash", "fancyLists",
    "highlightSyntax", "inlineDiff", "multilineBlockquote", "githubAlerts", "softNewlineAsSpace",
    "hideQuickInsertHint", "hideLinkPopup", "autoCheck", "sequenceTheme", "plantumlServer",
  ]

  static var engine: [String: Any] {
    var options = preferences.filter { sharedNames.contains($0.key) }
    for (key, fallback) in [("editorFontFamily", "-apple-system, sans-serif"), ("codeFontFamily", "Menlo, monospace")] {
      options[key] = [options[key] as? String, fallback].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
    options["disableHtml"] = !(preferences["isHtmlEnabled"] as? Bool ?? true)
    options["spellcheckEnabled"] = UserDefaults.standard.bool(forKey: spellingKey)
    return options
  }

  static var loading: LoadOptions {
    var options = LoadOptions()
    options.guessEncoding = preferences["autoGuessEncoding"] as? Bool ?? true
    options.normalizeLineEndings = preferences["autoNormalizeLineEndings"] as? Bool ?? false
    options.trailingNewline = (preferences["trimTrailingNewline"] as? Int).flatMap(TrailingNewline.init) ?? .preserve
    return options
  }

  static var searchScope: SearchScope {
    var scope = SearchScope()
    scope.exclusions = preferences["searchExclusions"] as? [String] ?? []
    scope.maxFileSize = preferences["searchMaxFileSize"] as? String ?? ""
    scope.includeHidden = preferences["searchIncludeHidden"] as? Bool ?? false
    scope.ignoreGitignore = preferences["searchNoIgnore"] as? Bool ?? false
    scope.followLinks = preferences["searchFollowSymlinks"] as? Bool ?? true
    return scope
  }

  static var folderSort: FolderSort {
    FolderSort(
      key: (preferences["fileSortBy"] as? String).flatMap(FolderSort.Key.init) ?? .title,
      descending: preferences["fileSortOrder"] as? String == "desc")
  }

  static var opensPreviews: Bool { preferences["openFilesInPreviewMode"] as? Bool ?? true }
  static var revealsCurrentFile: Bool { preferences["autoRevealInSidebar"] as? Bool ?? true }
}
