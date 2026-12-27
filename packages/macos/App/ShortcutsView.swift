import SwiftUI

/// The Shortcuts page of the settings.
struct ShortcutsView: View {
  let query: String
  @State private var recording: String?
  @State private var conflict: Conflict?
  @State private var isConfirmingReset = false

  struct Conflict {
    var shortcut: Shortcut
    var entry: Shortcuts.Entry
    var owner: Shortcuts.Entry
  }

  /// Commands whose name, menu or shortcut contains every word.
  static func entries(matching query: String) -> [Shortcuts.Entry] {
    let words = query.split(separator: " ")
    return Shortcuts.entries.filter { entry in
      let text = "\(entry.menu) \(entry.title) \(Shortcuts.shortcut(for: entry.id)?.displayed ?? "")"
      return words.allSatisfy { text.localizedStandardContains($0) }
    }
  }

  var body: some View {
    let entries = Self.entries(matching: query)
    let menus = entries.map(\.menu).reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
    Group {
      ForEach(menus, id: \.self) { menu in
        Section(menu) { ForEach(entries.filter { $0.menu == menu }) { row($0) } }
      }
      if query.isEmpty { Button("Restore Defaults") { isConfirmingReset = true } }
    }
    .alert(
      "“\(conflict?.shortcut.displayed ?? "")” already belongs to “\(conflict?.owner.title ?? "")”.",
      isPresented: Binding { conflict != nil } set: { if !$0 { conflict = nil } }, presenting: conflict
    ) { conflict in
      Button("Use It Here") { Shortcuts.set(conflict.shortcut, for: conflict.entry.id) }
      Button("Cancel", role: .cancel) {}
    } message: { conflict in
      Text("If you use it for “\(conflict.entry.title)”, “\(conflict.owner.title)” will have no shortcut.")
    }
    .confirmationDialog("Restore all original shortcuts?", isPresented: $isConfirmingReset) {
      Button("Restore Defaults", action: Shortcuts.resetAll)
    }
  }

  private func row(_ entry: Shortcuts.Entry) -> some View {
    LabeledContent(entry.title) {
      HStack {
        if Shortcuts.isCustom(entry.id) {
          Button("Restore", systemImage: "arrow.uturn.backward") { record(Shortcuts.original(entry.id), for: entry) }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Restore the original shortcut")
        }
        ShortcutField(
          title: entry.title, shortcut: Shortcuts.shortcut(for: entry.id),
          isRecording: Binding { recording == entry.id } set: { recording = $0 ? entry.id : nil }
        ) { record($0, for: entry) }
      }
    }
  }

  private func record(_ shortcut: Shortcut?, for entry: Shortcuts.Entry) {
    if let shortcut, let owner = Shortcuts.owner(of: shortcut, besides: entry.id) {
      conflict = Conflict(shortcut: shortcut, entry: entry, owner: owner)
    } else {
      Shortcuts.set(shortcut, for: entry.id)
    }
  }
}

/// Shows a shortcut. After a click, the next key press replaces it.
private struct ShortcutField: View {
  let title: String
  let shortcut: Shortcut?
  @Binding var isRecording: Bool
  let onRecord: (Shortcut?) -> Void
  @State private var monitor: Any?

  var body: some View {
    Button { isRecording.toggle() } label: {
      Text(isRecording ? String(localized: "Type a shortcut") : shortcut?.displayed ?? String(localized: "None"))
        .foregroundStyle(isRecording || shortcut == nil ? .secondary : .primary)
        .frame(width: 120)
    }
    .help(isRecording ? "Press Delete for no shortcut, or Escape to cancel." : "Click to change the shortcut")
    .accessibilityLabel("Shortcut for \(title)")
    .accessibilityValue(isRecording ? String(localized: "Recording") : shortcut?.displayed ?? String(localized: "None"))
    .onChange(of: isRecording) { isRecording ? startListening() : stopListening() }
    .onDisappear {
      stopListening()
      if isRecording { isRecording = false }
    }
  }

  // The menu would otherwise act on the key press.
  private func startListening() {
    stopListening()
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
      if event.type == .leftMouseDown {
        // A click on this button also ends the recording, by itself.
        Task { isRecording = false }
        return event
      }
      guard let new = Shortcut(event) else { return nil }
      if new.modifiers.isEmpty, new.key == "\u{1B}" {
        isRecording = false
      } else if new.modifiers.isEmpty, ["\u{8}", "\u{F728}"].contains(new.key) {
        isRecording = false
        onRecord(nil)
      } else if new.isUsable {
        isRecording = false
        onRecord(new)
      } else {
        NSSound.beep()
      }
      return nil
    }
  }

  private func stopListening() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }
}
