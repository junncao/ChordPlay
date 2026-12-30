import SwiftUI
import TunerCore

/// GuitarTuna-style instrument & alternate tuning preset browser.
public struct InstrumentPickerSheet: View {
    @Binding public var selectedPresetID: String
    @Environment(\.dismiss) private var dismiss

    public init(selectedPresetID: Binding<String>) {
        self._selectedPresetID = selectedPresetID
    }

    public var body: some View {
        NavigationStack {
            List {
                ForEach(InstrumentCategory.allCases) { category in
                    let presets = InstrumentPresets.presets(for: category)
                    if !presets.isEmpty {
                        Section(category.rawValue) {
                            ForEach(presets) { preset in
                                Button {
                                    selectedPresetID = preset.id
                                    dismiss()
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(preset.name)
                                                .font(.system(size: 16, weight: .semibold))
                                                .foregroundStyle(.primary)
                                            Text(preset.subtitle)
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(preset.notesSummary)
                                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                                            .foregroundStyle(StudioTheme.accent)
                                        if preset.id == selectedPresetID {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(StudioTheme.inTune)
                                                .padding(.leading, 6)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Instruments & Tunings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
