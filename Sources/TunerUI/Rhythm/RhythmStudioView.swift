import SwiftUI
import TunerCore

/// Commercial-Grade Zero-Scroll Rhythm Studio (Fender Tune × Soundcorset × iReal Pro):
/// - Sample-accurate Metronome & 6-Style Synthesized Drum Grooves (`Click`, `Rock`, `Folk`, `Blues`, `Funk`, `Bossa`)
/// - Live Glowing Beat LED Bar, Tap Tempo, Time Signatures (`4/4`..`5/4`) & Subdivisions
/// - Transposable 4-Bar Chord Progression Looper with sample-locked downbeat guitar strums & `NOW`/`NEXT` callouts
/// - Speed Trainer (Auto-Ramp BPM every N bars up to target tempo)
public struct RhythmStudioView: View {
    @ObservedObject public var controller: AudioTunerController
    @State private var showCustomEditor = false

    public init(controller: AudioTunerController) {
        self.controller = controller
    }

    private var snap: RhythmSnapshot { controller.rhythmSnapshot }
    private var config: RhythmAudioEngine.Configuration { controller.rhythmConfig }

    private var activeChords: [ChordDefinition] {
        controller.selectedProgression.chords(inKey: controller.progressionKey)
    }

    private var tempoItalianName: String {
        let bpm = snap.isPlaying ? snap.bpm : config.bpm
        switch bpm {
        case ..<60: return "Largo"
        case 60..<76: return "Adagio"
        case 76..<96: return "Andante"
        case 96..<116: return "Moderato"
        case 116..<140: return "Allegro"
        case 140..<168: return "Vivace"
        default: return "Presto"
        }
    }

    public var body: some View {
        VStack(spacing: 10) {
            // 1. Hero BPM & Beat LED Stage Card
            bpmHeroCard
                .padding(.horizontal, 16)

            // 2. 6-Style Drum Groove Selector
            grooveSelectorCard
                .padding(.horizontal, 16)

            // 3. Transposable 4-Bar Chord Progression Looper
            chordLooperCard
                .padding(.horizontal, 16)

            // 4. Speed Trainer (Auto-BPM Ramp)
            speedTrainerCard
                .padding(.horizontal, 16)

            Spacer(minLength: 0)
        }
        .sheet(isPresented: $showCustomEditor) {
            CustomProgressionEditorSheet(controller: controller)
        }
    }

    // MARK: - 1. Hero BPM, Beat LEDs & Transport Card

    private var bpmHeroCard: some View {
        let displayBPM = Int((snap.isPlaying ? snap.bpm : config.bpm).rounded())
        let beatsCount = max(2, config.timeSignature.beatsPerBar)

        return VStack(spacing: 11) {
            // Top bar: Glowing Beat LED Pads + Time Signature Menu + Bar Counter
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(0..<beatsCount, id: \.self) { beatIdx in
                        let isLit = snap.isPlaying && snap.currentBeat == beatIdx
                        let isDownbeat = beatIdx == 0
                        let activeColor = isDownbeat ? StudioTheme.close : StudioTheme.inTune

                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isLit ? activeColor : StudioTheme.surfaceElevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(isLit ? activeColor : Color.white.opacity(0.08), lineWidth: 1)
                            )
                            .frame(width: beatsCount <= 4 ? 26 : 20, height: 12)
                            .shadow(color: isLit ? activeColor.opacity(0.75) : .clear, radius: 6)
                    }
                }

                Spacer()

                // Bar Counter Badge
                Text("BAR \(snap.currentBar + 1)")
                    .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                    .foregroundStyle(snap.isPlaying ? StudioTheme.inTune : StudioTheme.textMuted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(StudioTheme.surfaceElevated))

                // Time Signature Picker Menu
                Menu {
                    ForEach(TimeSignature.allCases) { sig in
                        Button {
                            HapticsEngine.selection()
                            controller.rhythmConfig.timeSignature = sig
                        } label: {
                            HStack {
                                Text(sig.rawValue)
                                if config.timeSignature == sig { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(config.timeSignature.rawValue)
                            .font(.system(size: 11.5, weight: .heavy, design: .monospaced))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundStyle(StudioTheme.textPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(StudioTheme.surfaceElevated))
                    .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            // Middle Row: Giant BPM Readout + Transport Play/Stop Orb
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(displayBPM)")
                            .font(.system(size: 46, weight: .heavy, design: .monospaced))
                            .foregroundStyle(StudioTheme.textPrimary)
                            .monospacedDigit()
                            .lineLimit(1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("BPM")
                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                .foregroundStyle(StudioTheme.accent)
                            Text(tempoItalianName)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(StudioTheme.textSecondary)
                        }
                    }
                    Text("Sample-Locked 48kHz · \(config.subdivision.label) Grid")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(StudioTheme.textMuted)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                // TAP Tempo Pill
                Button {
                    HapticsEngine.pegTap()
                    controller.registerTapTempo()
                } label: {
                    VStack(spacing: 1) {
                        Text("TAP")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                        Text("TEMPO")
                            .font(.system(size: 7.5, weight: .bold, design: .rounded))
                            .foregroundStyle(StudioTheme.textMuted)
                    }
                    .foregroundStyle(StudioTheme.textPrimary)
                    .frame(width: 48, height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(StudioTheme.surfaceElevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)

                // Play / Stop Studio Transport Button
                Button {
                    HapticsEngine.pegTap()
                    controller.toggleRhythmPlayback()
                } label: {
                    ZStack {
                        Circle()
                            .fill(snap.isPlaying ? StudioTheme.outOfTune : StudioTheme.inTune)
                            .frame(width: 54, height: 54)
                            .shadow(
                                color: (snap.isPlaying ? StudioTheme.outOfTune : StudioTheme.inTune).opacity(0.50),
                                radius: 12
                            )
                        Image(systemName: snap.isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.black)
                            .offset(x: snap.isPlaying ? 0 : 1.5)
                    }
                }
                .buttonStyle(.plain)
            }

            // Bottom Row: Precision BPM Stepper Pills + Subdivision Picker
            HStack(spacing: 5) {
                bpmStepButton(delta: -5, label: "-5")
                bpmStepButton(delta: -1, label: "-1")
                bpmStepButton(delta: 1, label: "+1")
                bpmStepButton(delta: 5, label: "+5")

                Spacer(minLength: 4)

                // Subdivision Selector
                HStack(spacing: 2) {
                    ForEach(BeatSubdivision.allCases) { sub in
                        let active = config.subdivision == sub
                        Button {
                            HapticsEngine.selection()
                            controller.rhythmConfig.subdivision = sub
                        } label: {
                            Text(sub.label)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(active ? StudioTheme.accent.opacity(0.24) : Color.clear))
                                .foregroundStyle(active ? StudioTheme.accent : StudioTheme.textMuted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Capsule().fill(StudioTheme.surfaceElevated))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .studioCard(cornerRadius: 18, accentBorder: snap.isPlaying ? StudioTheme.inTune.opacity(0.45) : nil)
    }

    private func bpmStepButton(delta: Double, label: String) -> some View {
        Button {
            HapticsEngine.selection()
            controller.rhythmConfig.bpm = min(240.0, max(35.0, controller.rhythmConfig.bpm + delta))
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: .heavy, design: .monospaced))
                .foregroundStyle(StudioTheme.textPrimary)
                .frame(width: 34, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(StudioTheme.surfaceElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 2. 6-Style Synthesized Drum Groove Selector

    private var grooveSelectorCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("DRUM GROOVE")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(StudioTheme.textMuted)
                Spacer()
                Text(config.groove.subtitle)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(StudioTheme.accent)
            }

            HStack(spacing: 5) {
                ForEach(DrumGrooveStyle.allCases) { style in
                    let isSelected = config.groove == style
                    Button {
                        HapticsEngine.selection()
                        controller.rhythmConfig.groove = style
                        controller.rhythmConfig.subdivision = style.preferredSubdivision
                    } label: {
                        Text(style.rawValue)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .frame(height: 29)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(isSelected ? StudioTheme.accent : StudioTheme.surfaceElevated)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .stroke(isSelected ? StudioTheme.accent : Color.white.opacity(0.07), lineWidth: 1)
                                    )
                            )
                            .foregroundStyle(isSelected ? .black : StudioTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .studioCard(cornerRadius: 16)
    }

    // MARK: - 3. Transposable 4-Bar Chord Progression Looper

    private var chordLooperCard: some View {
        let steps = controller.selectedProgression.steps
        let chords = activeChords
        let activeIdx = snap.activeProgressionIndex % max(1, steps.count)
        let nextIdx = (activeIdx + 1) % max(1, steps.count)

        return VStack(spacing: 9) {
            // Header Row: Title + Key Menu + Preset Menu + Enable Toggle
            HStack(spacing: 6) {
                Text("LOOPER")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(StudioTheme.textMuted)

                // Key Selector Menu
                Menu {
                    ForEach(PitchClass.allCases) { key in
                        Button {
                            HapticsEngine.selection()
                            controller.progressionKey = key
                        } label: {
                            HStack {
                                Text("Key of \(key.displayName)")
                                if controller.progressionKey == key { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("Key \(controller.progressionKey.displayName)")
                            .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(StudioTheme.close)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(StudioTheme.close.opacity(0.16)))
                    .overlay(Capsule().stroke(StudioTheme.close.opacity(0.38), lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                // Progression Preset Menu (+ Custom Song Editor)
                Menu {
                    ForEach(controller.allProgressions) { preset in
                        Button {
                            HapticsEngine.selection()
                            controller.applyProgressionPreset(preset)
                        } label: {
                            HStack {
                                Text("\(preset.name)  (\(preset.styleTag))")
                                if controller.selectedProgression.id == preset.id { Image(systemName: "checkmark") }
                            }
                        }
                    }
                    Divider()
                    Button {
                        HapticsEngine.selection()
                        showCustomEditor = true
                    } label: {
                        Label("Customize 4-Bar Song…", systemImage: "slider.horizontal.3")
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(controller.selectedProgression.name)
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(StudioTheme.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(StudioTheme.surfaceElevated))
                    .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 2)

                // Strum Sync ON/OFF Pill
                Button {
                    HapticsEngine.selection()
                    controller.rhythmConfig.enableChordLooper.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(config.enableChordLooper ? StudioTheme.inTune : StudioTheme.textMuted)
                            .frame(width: 6, height: 6)
                        Text(config.enableChordLooper ? "ON" : "OFF")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(config.enableChordLooper ? StudioTheme.inTune : StudioTheme.textMuted)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(config.enableChordLooper ? StudioTheme.inTune.opacity(0.14) : StudioTheme.surfaceElevated))
                    .overlay(Capsule().stroke(config.enableChordLooper ? StudioTheme.inTune.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            // 2x2 Bar Chord Grid (Music-Stand Readable!)
            VStack(spacing: 7) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 7) {
                        ForEach(0..<2, id: \.self) { col in
                            let idx = row * 2 + col
                            if idx < steps.count && idx < chords.count {
                                let step = steps[idx]
                                let chord = chords[idx]
                                let isActive = snap.isPlaying && config.enableChordLooper && activeIdx == idx
                                let isNext = snap.isPlaying && config.enableChordLooper && nextIdx == idx
                                looperBarTile(
                                    barNumber: idx + 1,
                                    step: step,
                                    chord: chord,
                                    isActive: isActive,
                                    isNext: isNext
                                )
                            }
                        }
                    }
                }
            }
            .opacity(config.enableChordLooper ? 1.0 : 0.45)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .studioCard(cornerRadius: 16)
    }

    private func looperBarTile(
        barNumber: Int,
        step: ProgressionStep,
        chord: ChordDefinition,
        isActive: Bool,
        isNext: Bool
    ) -> some View {
        let firstVoicing = ChordVoicingEngine.voicings(for: chord, preset: controller.settings.activePreset).first
        let tabSig = firstVoicing?.tabSignature ?? "—"

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text("BAR \(barNumber) · \(step.romanLabel)")
                    .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                    .foregroundStyle(isActive ? StudioTheme.inTune : StudioTheme.textMuted)
                Spacer()
                if isActive {
                    Text("NOW")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(StudioTheme.inTune))
                } else if isNext {
                    Text("NEXT")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(StudioTheme.close)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(StudioTheme.close.opacity(0.18)))
                }
            }

            HStack(alignment: .center, spacing: 5) {
                Button {
                    HapticsEngine.pegTap()
                    if let v = firstVoicing {
                        if !controller.isPreviewInstance && !controller.isRunning {
                            controller.requestMicrophoneAndStart()
                        }
                        controller.strumChord(v, arpeggio: false)
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(chord.symbol)
                            .font(.system(size: 21, weight: .heavy, design: .rounded))
                            .foregroundStyle(isActive ? StudioTheme.inTune : StudioTheme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text(tabSig)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(StudioTheme.textSecondary)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    HapticsEngine.selection()
                    controller.openChordInFretboard(chord)
                } label: {
                    Image(systemName: "rectangle.grid.3x2")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(StudioTheme.accent)
                        .padding(5)
                        .background(Circle().fill(StudioTheme.accent.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Inspect \(chord.symbol) on fretboard")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isActive ? StudioTheme.inTune.opacity(0.15) : StudioTheme.surfaceElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            isActive ? StudioTheme.inTune.opacity(0.85)
                                : (isNext ? StudioTheme.close.opacity(0.45) : Color.white.opacity(0.07)),
                            lineWidth: isActive ? 1.5 : 1
                        )
                )
        )
        .shadow(color: isActive ? StudioTheme.inTune.opacity(0.28) : .clear, radius: 8)
    }

    // MARK: - 4. Speed Trainer (Auto-Ramp BPM)

    private var speedTrainerCard: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(config.speedTrainerEnabled ? StudioTheme.close : StudioTheme.textMuted)
                    Text("SPEED TRAINER")
                        .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(StudioTheme.textPrimary)
                }
                Text("+\(Int(config.speedStepBPM)) BPM every \(config.speedBarsPerStep) bars → \(Int(config.speedTargetBPM)) BPM")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(config.speedTrainerEnabled ? StudioTheme.close : StudioTheme.textMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            // Quick Target BPM Adjuster
            HStack(spacing: 4) {
                Button {
                    HapticsEngine.selection()
                    let newTarget = max(config.bpm, config.speedTargetBPM - 5)
                    controller.rhythmConfig.speedTargetBPM = newTarget
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(StudioTheme.textPrimary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(StudioTheme.surfaceElevated))
                }
                .buttonStyle(.plain)

                Button {
                    HapticsEngine.selection()
                    let newTarget = min(240, config.speedTargetBPM + 5)
                    controller.rhythmConfig.speedTargetBPM = newTarget
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(StudioTheme.textPrimary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(StudioTheme.surfaceElevated))
                }
                .buttonStyle(.plain)
            }

            // Toggle Speed Trainer ON/OFF
            Button {
                HapticsEngine.selection()
                controller.rhythmConfig.speedTrainerEnabled.toggle()
                if controller.rhythmConfig.speedTrainerEnabled && controller.rhythmConfig.speedTargetBPM <= controller.rhythmConfig.bpm {
                    controller.rhythmConfig.speedTargetBPM = min(240, controller.rhythmConfig.bpm + 20)
                }
            } label: {
                Text(config.speedTrainerEnabled ? "ON" : "OFF")
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(config.speedTrainerEnabled ? .black : StudioTheme.textMuted)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(config.speedTrainerEnabled ? StudioTheme.close : StudioTheme.surfaceElevated))
                    .overlay(Capsule().stroke(config.speedTrainerEnabled ? StudioTheme.close : Color.white.opacity(0.08), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .studioCard(cornerRadius: 15, accentBorder: config.speedTrainerEnabled ? StudioTheme.close.opacity(0.45) : nil)
    }
}

/// Interactive 4-Bar Custom Song Editor allowing guitarists to build & save their own backing loop.
public struct CustomProgressionEditorSheet: View {
    @ObservedObject public var controller: AudioTunerController
    @Environment(\.dismiss) private var dismiss

    private static let editableQualities: [ChordQuality] = [
        .major, .minor, .dominant7, .major7, .minor7, .sus4, .add9, .power5
    ]

    public init(controller: AudioTunerController) {
        self.controller = controller
    }

    public var body: some View {
        let chords = controller.customProgression.chords(inKey: controller.progressionKey)
        NavigationStack {
            Form {
                Section("Customize 4-Bar Song (Key of \(controller.progressionKey.displayName))") {
                    ForEach(0..<4, id: \.self) { idx in
                        let current = idx < chords.count ? chords[idx] : ChordDefinition(root: .c, quality: .major)
                        HStack(spacing: 10) {
                            Text("Bar \(idx + 1)")
                                .font(.system(size: 13, weight: .heavy, design: .monospaced))
                                .foregroundStyle(StudioTheme.textMuted)
                                .frame(width: 44, alignment: .leading)

                            Picker("Root", selection: Binding(
                                get: { current.root },
                                set: { newRoot in
                                    controller.updateCustomBar(index: idx, chord: ChordDefinition(root: newRoot, quality: current.quality))
                                }
                            )) {
                                ForEach(PitchClass.allCases) { pc in
                                    Text(pc.displayName).tag(pc)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)

                            Picker("Quality", selection: Binding(
                                get: { current.quality },
                                set: { newQ in
                                    controller.updateCustomBar(index: idx, chord: ChordDefinition(root: current.root, quality: newQ))
                                }
                            )) {
                                ForEach(Self.editableQualities) { q in
                                    Text(q.chipLabel).tag(q)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)

                            Spacer()

                            Button {
                                HapticsEngine.pegTap()
                                if let v = ChordVoicingEngine.voicings(for: current, preset: controller.settings.activePreset).first {
                                    controller.strumChord(v, arpeggio: false)
                                }
                            } label: {
                                Text(current.symbol)
                                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(StudioTheme.accent))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    Text("Changes are saved automatically and transposed seamlessly whenever you change the Looper key.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("My Song Looper")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
