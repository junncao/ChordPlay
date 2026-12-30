import SwiftUI
import TunerCore

/// Soundcorset Studio Pitch Fork & Reference Tone Generator:
/// - Central animated acoustic resonator orb with expanding harmonic wave rings
/// - Tactile hardware-style 12-semitone pad grid with sharp/natural visual hierarchy
/// - One-tap open-string Karplus-Strong pluck strip for your active instrument
public struct PitchForkView: View {
    @ObservedObject public var controller: AudioTunerController
    @State private var selectedOctave: Int = 4

    public init(controller: AudioTunerController) {
        self.controller = controller
    }

    private var currentPitchClass: Int {
        ((controller.pitchForkMidiNote % 12) + 12) % 12
    }

    private var currentFrequencyHz: Double {
        NoteMath.frequencyForMidi(
            controller.pitchForkMidiNote,
            a4Hz: controller.settings.a4ReferenceHz,
            temperament: controller.settings.temperament
        )
    }

    private var formattedCurrentNote: (name: String, accidental: String, octave: Int, full: String) {
        NoteMath.formatNote(
            concertMidi: controller.pitchForkMidiNote,
            transpositionSemitones: controller.settings.transposition.rawValue,
            style: controller.settings.noteNamingStyle
        )
    }

    private static let sharpPitchClasses: Set<Int> = [1, 3, 6, 8, 10]

    public var body: some View {
        VStack(spacing: 14) {
            // Subtle studio telemetry sub-header
            Text(String(format: "REFERENCE TONE GENERATOR · A4 = %.1f Hz", controller.settings.a4ReferenceHz))
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .tracking(1.0)
                .foregroundStyle(StudioTheme.textMuted)
                .padding(.top, 6)

            // 1. Central Acoustic Resonator Orb
            TimelineView(.animation(paused: !controller.isPitchForkPlaying)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Button {
                    HapticsEngine.pegTap()
                    if !controller.isRunning {
                        controller.requestMicrophoneAndStart()
                    }
                    controller.togglePitchFork()
                } label: {
                    ZStack {
                        if controller.isPitchForkPlaying {
                            ForEach(0..<3, id: \.self) { ring in
                                let phase = (t * 0.75 + Double(ring) / 3.0).truncatingRemainder(dividingBy: 1.0)
                                Circle()
                                    .stroke(StudioTheme.accent.opacity((1.0 - phase) * 0.55), lineWidth: 2)
                                    .frame(width: 132 + CGFloat(phase) * 76, height: 132 + CGFloat(phase) * 76)
                            }
                        } else {
                            Circle()
                                .stroke(Color.white.opacity(0.06), lineWidth: 1.2)
                                .frame(width: 158, height: 158)
                        }

                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: controller.isPitchForkPlaying
                                        ? [StudioTheme.accent.opacity(0.32), StudioTheme.surfaceElevated]
                                        : [StudioTheme.surfaceElevated, StudioTheme.surface],
                                    center: .topLeading,
                                    startRadius: 8,
                                    endRadius: 80
                                )
                            )
                            .frame(width: 136, height: 136)
                            .overlay(
                                Circle()
                                    .stroke(
                                        controller.isPitchForkPlaying ? StudioTheme.accent : Color.white.opacity(0.14),
                                        lineWidth: controller.isPitchForkPlaying ? 2.5 : 1.2
                                    )
                            )
                            .shadow(
                                color: controller.isPitchForkPlaying ? StudioTheme.accent.opacity(0.45) : .black.opacity(0.5),
                                radius: controller.isPitchForkPlaying ? 18 : 10
                            )

                        VStack(spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 1) {
                                Text(formattedCurrentNote.name)
                                    .font(.system(size: 42, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                                if !formattedCurrentNote.accidental.isEmpty {
                                    Text(formattedCurrentNote.accidental)
                                        .font(.system(size: 22, weight: .bold))
                                        .foregroundStyle(.white)
                                        .offset(y: -10)
                                }
                                Text("\(formattedCurrentNote.octave)")
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                                    .foregroundStyle(StudioTheme.textSecondary)
                            }

                            Text(String(format: "%.2f Hz", currentFrequencyHz))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(controller.isPitchForkPlaying ? StudioTheme.accent : StudioTheme.textSecondary)

                            HStack(spacing: 4) {
                                Image(systemName: controller.isPitchForkPlaying ? "stop.fill" : "play.fill")
                                    .font(.system(size: 10, weight: .bold))
                                Text(controller.isPitchForkPlaying ? "STOP" : "TONE")
                                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                                    .tracking(0.8)
                            }
                            .foregroundStyle(controller.isPitchForkPlaying ? StudioTheme.accent : StudioTheme.textMuted)
                            .padding(.top, 3)
                        }
                    }
                    .frame(height: 190)
                }
                .buttonStyle(.plain)
            }

            // 2. Tactile Octave Selector Bar
            HStack(spacing: 8) {
                Text("OCTAVE")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(StudioTheme.textMuted)
                Spacer()
                ForEach(2...6, id: \.self) { oct in
                    let active = selectedOctave == oct
                    Button {
                        HapticsEngine.selection()
                        selectedOctave = oct
                        controller.setPitchForkNote((oct + 1) * 12 + currentPitchClass)
                    } label: {
                        Text("\(oct)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .frame(width: 38, height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(active ? StudioTheme.accent : StudioTheme.surfaceElevated)
                            )
                            .foregroundStyle(active ? .black : StudioTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .studioCard(cornerRadius: 14)
            .padding(.horizontal, 16)

            // 3. Hardware 12-Semitone Chromatic Pad Matrix (subtle dark tint for accidentals)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(0..<12, id: \.self) { pc in
                    let midi = (selectedOctave + 1) * 12 + pc
                    let formatted = NoteMath.formatNote(
                        concertMidi: midi,
                        transpositionSemitones: controller.settings.transposition.rawValue,
                        style: controller.settings.noteNamingStyle
                    )
                    let isSelected = pc == currentPitchClass && ((controller.pitchForkMidiNote / 12) - 1) == selectedOctave
                    let isSharpKey = Self.sharpPitchClasses.contains(pc)

                    Button {
                        HapticsEngine.pegTap()
                        if !controller.isRunning {
                            controller.requestMicrophoneAndStart()
                        }
                        controller.setPitchForkNote(midi)
                        if !controller.isPitchForkPlaying {
                            controller.togglePitchFork(midiNote: midi)
                        }
                    } label: {
                        Text("\(formatted.name)\(formatted.accidental)")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? StudioTheme.accent.opacity(0.24)
                                            : (isSharpKey ? StudioTheme.surfaceRecessed : StudioTheme.surface)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(isSelected ? StudioTheme.accent : Color.white.opacity(isSharpKey ? 0.05 : 0.10), lineWidth: isSelected ? 1.6 : 1)
                                    )
                            )
                            .foregroundStyle(isSelected ? StudioTheme.accent : (isSharpKey ? StudioTheme.textSecondary : .white))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)

            // 4. Open-String Quick Pluck Strip (Karplus-Strong Acoustic Pluck)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("PLUCK REFERENCE · \(controller.settings.activePreset.name.uppercased())")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(StudioTheme.textMuted)
                    Spacer()
                }
                HStack(spacing: 8) {
                    ForEach(controller.settings.activePreset.strings) { str in
                        Button {
                            HapticsEngine.pegTap()
                            if !controller.isRunning {
                                controller.requestMicrophoneAndStart()
                            }
                            controller.playStringReference(str)
                        } label: {
                            VStack(spacing: 1) {
                                Text(str.label)
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                Text("#\(str.stringNumber)")
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(StudioTheme.textMuted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(StudioTheme.surfaceElevated)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                                    )
                            )
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)

            Spacer(minLength: 4)
        }
        .onAppear {
            selectedOctave = max(2, min(6, (controller.pitchForkMidiNote / 12) - 1))
        }
    }
}
