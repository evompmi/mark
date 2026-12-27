import AppKit

enum ExportKind: String {
  case html = "styledHtml"
  case pdf, print
}

/// What the export sheet asks for, with MarkText's defaults. Lengths are in millimetres.
struct ExportOptions: Codable, Equatable {
  struct Strip: Codable, Equatable {
    enum Style: Int, Codable, CaseIterable {
      case none, single, threeParts

      var name: String {
        switch self {
        case .none: String(localized: "None")
        case .single: String(localized: "Centered text")
        case .threeParts: String(localized: "Left, center and right")
        }
      }
    }

    var style = Style.none
    var left = ""
    var center = ""
    var right = ""

    fileprivate var payload: [String: Any]? {
      style == .none ? nil : ["type": style.rawValue, "left": left, "center": center, "right": right]
    }
  }

  enum Paper: String, Codable, CaseIterable {
    case a3 = "A3"
    case a4 = "A4"
    case a5 = "A5"
    case legal = "Legal"
    case letter = "Letter"
    case tabloid = "Tabloid"
    case custom = "Custom"

    var name: String {
      switch self {
      case .legal: String(localized: "Legal")
      case .letter: String(localized: "Letter")
      case .tabloid: String(localized: "Tabloid")
      case .custom: String(localized: "Custom")
      default: rawValue
      }
    }

    fileprivate var size: (width: Double, height: Double)? {
      switch self {
      case .a3: (297, 420)
      case .a4: (210, 297)
      case .a5: (148, 210)
      case .legal: (215.9, 355.6)
      case .letter: (215.9, 279.4)
      case .tabloid: (279.4, 431.8)
      case .custom: nil
      }
    }
  }

  var title = ""
  var paper = Paper.a4
  var customWidth = 210.0
  var customHeight = 297.0
  var isLandscape = false
  var topMargin = 20.0
  var rightMargin = 15.0
  var bottomMargin = 20.0
  var leftMargin = 15.0
  var replacesFont = false
  var fontFamily = ""
  var fontSize = 14.0
  var lineHeight = 1.5
  var numbersHeadings = false
  var showsFrontMatter = false
  /// Empty for the standard theme, the name of a built-in one, or a file in `ExportTheme.folder`.
  var theme = ""
  var header = Strip()
  var footer = Strip()
  var customizesStrips = false
  var stripsHaveLine = true
  var stripFontSize = 12.0
  var tocTitle = ""
  var tocIncludesTopHeading = true

  // MARK: Remembering

  private static let setting = "exportOptions"

  /// The options of the last export.
  static var last: ExportOptions {
    get {
      let stored = Data(Preferences.shared.string(setting).utf8)
      return (try? JSONDecoder().decode(ExportOptions.self, from: stored)) ?? ExportOptions()
    }
    set { Preferences.shared[setting] = (try? JSONEncoder().encode(newValue)).map { String(decoding: $0, as: UTF8.self) } }
  }

  // MARK: Using

  private static let pointsPerMillimetre = 72 / 25.4

  /// - Parameter paperSize: Replaces the chosen paper, in points.
  func layout(paperSize: CGSize? = nil) -> PageLayout {
    func points(_ margin: Double) -> Double { min(max(margin, 0), 100) * Self.pointsPerMillimetre }
    let margins = NSEdgeInsets(top: points(topMargin), left: points(leftMargin), bottom: points(bottomMargin), right: points(rightMargin))
    if let paperSize { return PageLayout(size: paperSize, margins: margins) }
    let (width, height) = paper.size ?? (max(customWidth, 100), max(customHeight, 100))
    let size = CGSize(width: width * Self.pointsPerMillimetre, height: height * Self.pointsPerMillimetre)
    return PageLayout(size: isLandscape ? CGSize(width: size.height, height: size.width) : size, margins: margins)
  }

  /// The page's `ExportOptions`, in `export.ts`.
  func payload(_ kind: ExportKind, title documentTitle: String) -> [String: Any] {
    var values: [String: Any] = [
      "type": kind.rawValue, "title": title.isEmpty ? documentTitle : title, "direction": Preferences.shared.string("textDirection"),
      "autoNumberingHeadings": numbersHeadings, "showFrontMatter": showsFrontMatter, "theme": theme, "tocTitle": tocTitle,
      "tocIncludeTopHeading": tocIncludesTopHeading,
    ]
    values["themeCss"] = ExportTheme.css(theme)
    if replacesFont {
      values["fontFamily"] = fontFamily
      values["fontSize"] = min(max(fontSize, 8), 32)
      values["lineHeight"] = min(max(lineHeight, 1), 2)
    }
    if kind != .html {
      values["header"] = header.payload
      values["footer"] = footer.payload
      if customizesStrips {
        values["headerFooterStyled"] = stripsHaveLine
        values["headerFooterFontSize"] = min(max(stripFontSize, 8), 20)
      }
    }
    return values
  }
}

/// A style sheet for exported documents.
struct ExportTheme: Identifiable, Equatable {
  let id: String
  let name: String

  static let builtIn = [
    ExportTheme(id: "", name: "GitHub"), ExportTheme(id: "academic", name: "Academic"), ExportTheme(id: "liber", name: "Liber"),
  ]

  /// Where users put their own.
  static var folder: URL { URL.applicationSupportDirectory.appending(path: "MarkText Native/themes/export", directoryHint: .isDirectory) }

  static func all(in folder: URL = folder) -> [ExportTheme] {
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    let own = files.filter { $0.pathExtension.lowercased() == "css" }.map { file in
      ExportTheme(id: file.lastPathComponent, name: name(in: css(file.lastPathComponent, in: folder) ?? "") ?? file.deletingPathExtension().lastPathComponent)
    }
    return builtIn + own.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  /// A comment on the first line, as MarkText has it.
  static func name(in css: String) -> String? {
    guard let name = css.prefix(while: { !$0.isNewline }).wholeMatch(of: /\s*\/\*+\s*(.+?)\s*\*+\/\s*/)?.1 else { return nil }
    return String(name)
  }

  /// `nil` for the built-in themes, which the page has itself.
  static func css(_ id: String, in folder: URL = folder) -> String? {
    guard !builtIn.contains(where: { $0.id == id }), !id.contains("/") else { return nil }
    return try? String(contentsOf: folder.appending(path: id), encoding: .utf8)
  }
}
