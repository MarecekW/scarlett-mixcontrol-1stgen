import SwiftUI
import ScarlettCore

/// Presets: load, save, update, rename and delete, and snapshot files.
@MainActor
struct PresetsMenu: View {
    let state: MixerState
    let close: () -> Void
    @State private var newName = ""
    @State private var problem: String?

    private var name: String { ScarlettPreset.normalizedName(newName) }
    private var canSave: Bool { state.setup != nil && !name.isEmpty }
    /// The loaded preset, if it's a saved one with changes since.
    private var changed: ScarlettPreset? {
        guard state.loadedPresetModified else { return nil }
        return state.presets.first { state.loadedPreset?.source == .preset($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                VStack(spacing: 4) {
                    Button {
                        state.userLoadStandardSetup()
                        close()
                    } label: {
                        PresetLabel(title: MixerState.standardSetupName, detail: "Built in")
                    }
                    .buttonStyle(BarButtonStyle(kind: state.loadedPreset?.source == .factoryDefault ? .lit : .normal, fillsWidth: true))
                    ForEach(state.presets.sorted { $0.createdAt > $1.createdAt }) { preset in
                        PresetRow(state: state, preset: preset) { load(preset) }
                    }
                }
            }
            .frame(maxHeight: 260).fixedSize(horizontal: false, vertical: true)
            if let changed {
                Button("Update “\(changed.name)” with changes") {
                    state.userUpdatePreset(changed)
                    close()
                }
                .buttonStyle(BarButtonStyle(fillsWidth: true))
            }
            if let problem {
                Text(problem).foregroundStyle(Palette.dangerText.color).fixedSize(horizontal: false, vertical: true)
            }
            Text("Save current settings as").foregroundStyle(Palette.secondaryText.color)
            HStack(spacing: 4) {
                TextField("Preset name", text: $newName).textFieldStyle(.roundedBorder).onSubmit(save)
                Button(state.presetNameTaken(name) ? "Replace" : "Save", action: save).buttonStyle(BarButtonStyle()).disabled(!canSave)
            }
            Text("Output levels aren't part of a preset.").font(.system(size: 11))
                .foregroundStyle(Palette.secondaryText.color)
            Divider()
            HStack(spacing: 4) {
                Button("Save to File…") { file(exportSnapshot) }.buttonStyle(BarButtonStyle(fillsWidth: true))
                    .disabled(state.setup == nil)
                Button("Open File…") { file(importSnapshot) }.buttonStyle(BarButtonStyle(fillsWidth: true))
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Palette.text.color)
        .padding(10)
        .frame(width: 270)
    }

    private func load(_ preset: ScarlettPreset) {
        do {
            try state.userLoadPreset(preset)
            close()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func save() {
        guard canSave else { return }
        state.userSavePreset(name: name)
        close()
    }

    /// The file dialog opens once this popover is gone.
    private func file(_ action: @escaping @MainActor (MixerState) -> Void) {
        close()
        Task { action(state) }
    }
}

@MainActor
private struct PresetRow: View {
    let state: MixerState
    let preset: ScarlettPreset
    let load: () -> Void

    private enum Mode { case normal, renaming, deleting }
    @State private var mode = Mode.normal
    @State private var isNameTaken = false

    var body: some View {
        switch mode {
        case .normal:
            let isOtherModel = preset.setup.productID != state.profile.productID
            let model = DeviceProfile.all.first { $0.productID == preset.setup.productID }?.modelName ?? preset.deviceName
            HStack(spacing: 4) {
                Button(action: load) {
                    PresetLabel(title: preset.name, detail: isOtherModel ? "For \(model)"
                                : preset.createdAt.formatted(date: .abbreviated, time: .shortened))
                }
                .buttonStyle(BarButtonStyle(kind: state.loadedPreset?.source == .preset(preset.id) ? .lit : .normal, fillsWidth: true))
                .disabled(isOtherModel)
                IconButton(symbol: "pencil", label: "Rename \(preset.name)") { mode = .renaming }
                IconButton(symbol: "trash", label: "Delete \(preset.name)") { mode = .deleting }
            }
        case .renaming:
            VStack(alignment: .leading, spacing: 2) {
                NameField(name: preset.name, placeholder: preset.name, label: "Preset name", limit: 60,
                          wantsFocus: .constant(true)) { new in
                    isNameTaken = state.presetNameTaken(new, excluding: preset)
                    return !isNameTaken
                } rename: { new in
                    state.userRenamePreset(preset, to: new)
                } finished: {
                    isNameTaken = false
                    mode = .normal
                }
                if isNameTaken {
                    Text("Another preset has that name.").font(.system(size: 11)).foregroundStyle(Palette.dangerText.color)
                }
            }
        case .deleting:
            HStack(spacing: 4) {
                Text("Delete “\(preset.name)”?").lineLimit(1)
                Spacer(minLength: 0)
                Button("Delete") { state.userDeletePreset(preset) }.buttonStyle(BarButtonStyle(kind: .danger))
                Button("Cancel") { mode = .normal }.buttonStyle(BarButtonStyle())
            }
        }
    }
}

private struct PresetLabel: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 8) {
            Text(title).lineLimit(1)
            Spacer(minLength: 0)
            Text(detail).font(.system(size: 10)).opacity(0.7).lineLimit(1).layoutPriority(1)
        }
    }
}
