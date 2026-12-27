import SwiftUI

/// Asks how to export or print a document.
struct ExportSheet: View {
  let kind: ExportKind
  @State var options = ExportOptions.last
  /// Receives `nil` when the user cancels.
  let onDone: (ExportOptions?) -> Void
  @State private var themes = ExportTheme.all()

  var body: some View {
    VStack(spacing: 0) {
      Form {
        if kind == .html {
          Section { TextField("Page title", text: $options.title, prompt: Text("From the document")) }
        } else {
          page
        }
        style
        if kind != .html {
          Section("Header") { StripFields(strip: $options.header) }
          Section("Footer") { StripFields(strip: $options.footer) }
          if options.header.style != .none || options.footer.style != .none { stripStyle }
        }
        Section {
          TextField("Title", text: $options.tocTitle, prompt: Text("Table of Contents"))
          Toggle("Include the top heading", isOn: $options.tocIncludesTopHeading)
        } header: {
          Text("Table of Contents")
        } footer: {
          Text("Appears where the document has a line with [TOC].")
        }
      }
      .formStyle(.grouped)
      Divider()
      HStack {
        Button("Restore Defaults") { options = ExportOptions() }
        Spacer()
        Button("Cancel", role: .cancel) { onDone(nil) }.keyboardShortcut(.cancelAction)
        Button(kind == .print ? "Print…" : "Export…") {
          ExportOptions.last = options
          onDone(options)
        }
        .keyboardShortcut(.defaultAction)
      }
      .padding()
    }
    .frame(width: 520, height: 600)
  }

  @ViewBuilder private var page: some View {
    Section("Page") {
      // The print dialog has these.
      if kind == .pdf {
        Picker("Size", selection: $options.paper) { ForEach(ExportOptions.Paper.allCases, id: \.self) { Text($0.name) } }
        if options.paper == .custom {
          NumberField(title: "Width", unit: "mm", value: $options.customWidth, range: 100...2000)
          NumberField(title: "Height", unit: "mm", value: $options.customHeight, range: 100...2000)
        }
        Picker("Orientation", selection: $options.isLandscape) {
          Text("Portrait").tag(false)
          Text("Landscape").tag(true)
        }
      }
      NumberField(title: "Top margin", unit: "mm", value: $options.topMargin, range: 0...100)
      NumberField(title: "Bottom margin", unit: "mm", value: $options.bottomMargin, range: 0...100)
      NumberField(title: "Left margin", unit: "mm", value: $options.leftMargin, range: 0...100)
      NumberField(title: "Right margin", unit: "mm", value: $options.rightMargin, range: 0...100)
    }
  }

  private var style: some View {
    Section("Style") {
      LabeledContent("Theme") {
        HStack {
          Picker("Theme", selection: $options.theme) {
            ForEach(themes) { Text($0.name).tag($0.id) }
            if !themes.contains(where: { $0.id == options.theme }) { Text("\(options.theme) (missing)").tag(options.theme) }
          }
          .labelsHidden()
          Button("Show Folder", systemImage: "folder", action: showThemes)
            .labelStyle(.iconOnly)
            .help("Your own themes are CSS files in this folder.")
        }
      }
      Toggle("Use another font", isOn: $options.replacesFont)
      if options.replacesFont {
        Picker("Font", selection: $options.fontFamily) {
          Text("Default").tag("")
          ForEach(NSFontManager.shared.availableFontFamilies, id: \.self) { Text($0).tag($0) }
        }
        NumberField(title: "Size", unit: "px", value: $options.fontSize, range: 8...32)
        NumberField(title: "Line height", unit: "", value: $options.lineHeight, range: 1...2, step: 0.1)
      }
      Toggle("Number the headings", isOn: $options.numbersHeadings)
      Toggle("Show front matter", isOn: $options.showsFrontMatter)
    }
  }

  private var stripStyle: some View {
    Section("Header and Footer Style") {
      Toggle("Customize", isOn: $options.customizesStrips)
      if options.customizesStrips {
        Toggle("Show a line", isOn: $options.stripsHaveLine)
        NumberField(title: "Text size", unit: "px", value: $options.stripFontSize, range: 8...20)
      }
    }
  }

  private func showThemes() {
    try? FileManager.default.createDirectory(at: ExportTheme.folder, withIntermediateDirectories: true)
    NSWorkspace.shared.open(ExportTheme.folder)
  }
}

private struct StripFields: View {
  @Binding var strip: ExportOptions.Strip

  var body: some View {
    Picker("Content", selection: $strip.style) { ForEach(ExportOptions.Strip.Style.allCases, id: \.self) { Text($0.name) } }
    if strip.style == .threeParts { TextField("Left", text: $strip.left) }
    if strip.style != .none { TextField(strip.style == .single ? "Text" : "Center", text: $strip.center) }
    if strip.style == .threeParts { TextField("Right", text: $strip.right) }
  }
}

private struct NumberField: View {
  let title: LocalizedStringKey
  let unit: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  var step = 1.0

  var body: some View {
    LabeledContent(title) {
      HStack {
        TextField(title, value: $value, format: .number.precision(.fractionLength(0...1)))
          .labelsHidden()
          .frame(width: 60)
          .onChange(of: value) { value = min(max(value, range.lowerBound), range.upperBound) }
        Stepper(title, value: $value, in: range, step: step).labelsHidden()
        Text(unit).foregroundStyle(.secondary).frame(width: 24, alignment: .leading)
      }
    }
  }
}
