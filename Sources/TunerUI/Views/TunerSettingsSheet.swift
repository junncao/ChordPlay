import SwiftUI
import TunerCore

/// Unified Settings Sheet combining GuitarTuna (Pro Accuracy, Left-handed, Headstock Style, Chime, Noise Filter)
/// and Soundcorset (A4 Calibration, Transposition, Solfege/Flats, Historical Temperaments).
public struct TunerSettingsSheet: View {
    @Binding public var settings: TunerSettings
    @Environment(\.dismiss) private var dismiss

    public init(settings: Binding<TunerSettings>) {
        self._settings = settings
    }

    public var body: some View {
        NavigationStack {
            Form {
                // Soundcorset & GuitarTuna A4 Reference Calibration
                Section("Reference Pitch Calibration (A4)") {
                    HStack {
                        Text("A4 Frequency")
                        Spacer()
                        Text(String(format: "%.1f Hz", settings.a4ReferenceHz))
                            .font(.system(size: 16, weight: .bold, design: .monospaced))
                            .foregroundStyle(StudioTheme.accent)
                    }

                    Slider(value: $settings.a4ReferenceHz, in: 415.0...466.0, step: 0.5)
                        .tint(StudioTheme.accent)

                    HStack(spacing: 8) {
                        ForEach([432.0, 440.0, 442.0, 444.0], id: \.self) { hz in
                            Button {
                                settings.a4ReferenceHz = hz
                            } label: {
                                Text("\(Int(hz)) Hz")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(abs(settings.a4ReferenceHz - hz) < 0.1 ? StudioTheme.accent : StudioTheme.surfaceElevated)
                                    )
                                    .foregroundStyle(abs(settings.a4ReferenceHz - hz) < 0.1 ? .black : .white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // GuitarTuna Accuracy & Ergonomics
                Section("GuitarTuna Mode") {
                    Picker("Accuracy Tolerance", selection: $settings.accuracyMode) {
                        ForEach(TunerAccuracyMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }

                    Toggle("6-in-Line Headstock (Strat / Tele)", isOn: $settings.preferSixInLineForGuitar)
                    Toggle("Left-Handed Headstock Mirror", isOn: $settings.isLeftHanded)
                    Toggle("In-Tune Chime Sound", isOn: $settings.chimeOnLock)
                    #if os(iOS)
                    Toggle("In-Tune Haptic Feedback", isOn: $settings.hapticOnLock)
                    #endif
                }

                // Soundcorset Professional Notation & Theory
                Section("Soundcorset Chromatic & Theory") {
                    Picker("Note Notation", selection: $settings.noteNamingStyle) {
                        ForEach(NoteNamingStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }

                    Picker("Transposition", selection: $settings.transposition) {
                        ForEach(TranspositionPreset.allCases) { trans in
                            Text(trans.displayName).tag(trans)
                        }
                    }

                    Picker("Temperament", selection: $settings.temperament) {
                        ForEach(Temperament.allCases) { temp in
                            Text(temp.rawValue).tag(temp)
                        }
                    }

                    Toggle("Peterson Digital Strobe Band (±0.1¢)", isOn: $settings.showStrobeBand)
                }

                // DSP Audio Processing & Studio Ergonomics
                Section("Audio, Power & Ergonomics") {
                    Toggle("Adaptive Noise Gate", isOn: $settings.adaptiveNoiseSuppression)
                    Toggle("Playback Echo Guard", isOn: $settings.playbackEchoGuard)
                    #if os(iOS)
                    Toggle("Keep Screen Awake", isOn: $settings.keepScreenAwake)
                    #endif
                    Text("Keeps iOS AVAudioSession in .measurement mode for uncolored Low-E response, suppresses speaker-to-mic echo during strums & beats, and sleeps FFT DSP on non-tuner tabs.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button(role: .destructive) {
                        HapticsEngine.selection()
                        settings = TunerSettings()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Reset All Settings to Defaults")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                            Spacer()
                        }
                    }
                } footer: {
                    Text("ChordPlay Studio · 48 kHz Hybrid MPM/YIN/SWIPE' DSP · 228 Chords · 600 Scale Boxes")
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 4)
                }
            }
            .navigationTitle("Studio Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
