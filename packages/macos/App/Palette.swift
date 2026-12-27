import AppKit
import SwiftUI

struct PaletteRow: Identifiable, Equatable {
  let id: String
  var symbol = ""
  let title: String
  var detail = ""
  var shortcut = ""
}

enum PaletteChoice {
  /// Closes the panel, and then does this.
  case close(() -> Void)
  /// Keeps the panel open, which now shows something else.
  case stay
}

/// A list that narrows down while the user types.
protocol PaletteModel: AnyObject, Observable {
  var prompt: String { get }
  var emptyTitle: String { get }
  var text: String { get set }
  var rows: [PaletteRow] { get }
  var selection: Int { get set }
  var isLoading: Bool { get }
  func choose(_ index: Int) -> PaletteChoice
}

extension PaletteModel {
  func moveSelection(by offset: Int) {
    let count = rows.count
    if count > 0 { selection = (selection + offset + count) % count }
  }
}

final class PalettePanel: NSPanel {
  private static var current: PalettePanel?

  static func show(_ model: some PaletteModel, over window: NSWindow) {
    current?.close()
    let size = NSSize(width: 560, height: 380)
    let panel = PalettePanel(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.isReleasedWhenClosed = false
    panel.appearance = window.appearance
    panel.contentViewController = NSHostingController(
      rootView: PaletteView(model: model) { [weak panel, weak window] action in
        panel?.close()
        // Commands act on the key window.
        window?.makeKey()
        action?()
      })
    panel.setContentSize(size)
    let frame = window.frame
    panel.setFrameOrigin(NSPoint(x: frame.midX - 280, y: max(frame.minY, frame.maxY - 480)))
    window.addChildWindow(panel, ordered: .above)
    panel.makeKeyAndOrderFront(nil)
    current = panel
  }

  override var canBecomeKey: Bool { true }

  override func resignKey() {
    super.resignKey()
    close()
  }

  override func close() {
    if Self.current === self { Self.current = nil }
    parent?.removeChildWindow(self)
    super.close()
  }
}

private struct PaletteView<Model: PaletteModel>: View {
  let model: Model
  /// Receives `nil` when the user cancels.
  let finish: ((() -> Void)?) -> Void
  @FocusState private var isFocused: Bool

  var body: some View {
    let rows = model.rows
    VStack(spacing: 0) {
      HStack {
        TextField(model.prompt, text: Binding { model.text } set: { model.text = $0 })
          .textFieldStyle(.plain)
          .font(.title3)
          .focused($isFocused)
          .onSubmit { choose(model.selection) }
          .onKeyPress(.downArrow) { model.moveSelection(by: 1); return .handled }
          .onKeyPress(.upArrow) { model.moveSelection(by: -1); return .handled }
        if model.isLoading { ProgressView().controlSize(.small) }
      }
      .padding(14)
      Divider()
      if rows.isEmpty {
        ContentUnavailableView(model.emptyTitle, systemImage: "magnifyingglass")
      } else {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                view(row, isSelected: index == model.selection).id(index).onTapGesture { choose(index) }
              }
            }
            .padding(6)
          }
          .onChange(of: model.selection) { _, index in proxy.scrollTo(index) }
        }
      }
    }
    .ignoresSafeArea()
    .onExitCommand { finish(nil) }
    .onAppear { isFocused = true }
  }

  private func choose(_ index: Int) {
    switch model.choose(index) {
    case .close(let action): finish(action)
    case .stay: isFocused = true
    }
  }

  private func view(_ row: PaletteRow, isSelected: Bool) -> some View {
    HStack {
      Image(systemName: row.symbol).foregroundStyle(.secondary).frame(width: 18).opacity(row.symbol.isEmpty ? 0 : 1)
      Text(row.title).lineLimit(1)
      Text(row.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
      Spacer(minLength: 0)
      Text(row.shortcut).foregroundStyle(.secondary)
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 5)
    .background(isSelected ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
  }
}
