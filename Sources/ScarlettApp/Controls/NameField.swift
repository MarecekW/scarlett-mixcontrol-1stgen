import SwiftUI

/// A name that's changed when typing is over: with Enter, or on leaving the
/// field.  Esc keeps the old one.
struct NameField: View {
    let name: String
    /// Shown while it has none.
    let placeholder: String
    let label: String
    var limit = 24
    var startsFocused = false
    /// A new value puts the cursor in the field.
    var focusRequests = 0
    let rename: (String) -> Void
    /// Also called when the name stays as it was.
    var finished: () -> Void = {}

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.roundedBorder)
            .focused($isFocused)
            .onAppear {
                text = name
                // Not before the field is in the window.
                if startsFocused { Task { isFocused = true } }
            }
            .onChange(of: name) { text = name }
            .onChange(of: focusRequests) { isFocused = true }
            .onSubmit { commit() }
            .onExitCommand {
                text = name
                isFocused = false
            }
            .onChange(of: isFocused) { if !isFocused { commit() } }
            .onDisappear { save() }
            .accessibilityLabel(label)
    }

    private func commit() {
        save()
        finished()
    }

    private func save() {
        let new = String(text.trimmingCharacters(in: .whitespaces).prefix(limit))
        if new != name { rename(new) }
    }
}
