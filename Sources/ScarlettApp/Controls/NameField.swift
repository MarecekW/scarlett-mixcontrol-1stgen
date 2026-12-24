import SwiftUI

/// A name that's changed when typing is over: with Enter, or on leaving the
/// field.  Esc keeps the old one.
struct NameField: View {
    let name: String
    /// Shown while it has none.
    let placeholder: String
    let label: String
    var limit = 24
    /// Set to put the cursor in the field; it's cleared then.
    @Binding var wantsFocus: Bool
    var accepts: (String) -> Bool = { _ in true }
    let rename: (String) -> Void
    /// The cursor left the field, whether the name changed or not.
    var finished: () -> Void = {}
    /// It left with Enter or Esc, so nothing else has the keyboard now.
    var releasedKeyboard: () -> Void = {}

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.roundedBorder)
            .focused($isFocused)
            .onAppear { text = name }
            .onChange(of: name) { text = name }
            .onChange(of: wantsFocus, initial: true) {
                guard wantsFocus else { return }
                // Not before the field is in the window.
                Task {
                    isFocused = true
                    wantsFocus = false
                }
            }
            .onSubmit { if newName.map(accepts) ?? true { leave() } }
            .onExitCommand {
                text = name
                leave()
            }
            .onChange(of: isFocused) {
                guard !isFocused else { return }
                save()
                finished()
            }
            .onDisappear { save() }
            .accessibilityLabel(label)
    }

    /// What was typed, if it's a change.  A name that was only looked at
    /// stays as it is, even if it's longer than what can be typed.
    private var newName: String? {
        guard text != name else { return nil }
        let new = String(text.trimmingCharacters(in: .whitespaces).prefix(limit))
        return new == name ? nil : new
    }

    private func leave() {
        isFocused = false
        releasedKeyboard()
    }

    private func save() {
        if let newName, accepts(newName) { rename(newName) } else { text = name }
    }
}
