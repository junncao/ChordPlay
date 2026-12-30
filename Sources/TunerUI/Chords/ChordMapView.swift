import SwiftUI
import TunerCore

/// Sub-modes inside the unified Chords & Fretboard Studio tab.
public enum ChordStudioSubMode: String, CaseIterable, Identifiable, Sendable {
    case library = "Chords"
    case reverse = "Reverse"
    case scales = "Scales"

    public var id: String { rawValue }
}

/// Complete Commercial Guitar Chord, Capo, Reverse Analyzer & Scale Map Hub:
/// - Sub-mode switcher: `Chords` (228 CAGED Chords + Smart Capo) | `Reverse` (Tap fretboard to decode) | `Scales` (10 Scales + Chord Targets)
public struct ChordMapView: View {
    @ObservedObject public var controller: AudioTunerController

    @State private var subMode: ChordStudioSubMode
    @State private var selectedRoot: PitchClass
    @State private var selectedQuality: ChordQuality
    @State private var selectedVoicingIndex: Int
    @State private var labelMode: FretLabelMode
    @State private var showAllNeckTones: Bool
    @State private var capoFret: Int

    private static let primaryQualities: [ChordQuality] = [
        .major, .minor, .dominant7, .major7, .minor7, .sus4, .add9
    ]

    public init(
        controller: AudioTunerController,
        initialSubMode: ChordStudioSubMode = .library,
        initialRoot: PitchClass = .c,
        initialQuality: ChordQuality = .major,
        initialVoicingIndex: Int = 0,
        initialLabelMode: FretLabelMode = .fingers,
        initialShowAllNeckTones: Bool = true,
        initialCapoFret: Int = 0
    ) {
        self.controller = controller
        self._subMode = State(initialValue: initialSubMode)
        self._selectedRoot = State(initialValue: initialRoot)
        self._selectedQuality = State(initialValue: initialQuality)
        self._selectedVoicingIndex = State(initialValue: initialVoicingIndex)
        self._labelMode = State(initialValue: initialLabelMode)
        self._showAllNeckTones = State(initialValue: initialShowAllNeckTones)
        self._capoFret = State(initialValue: initialCapoFret)
    }

    /// Desired concert-pitch sounding chord.
    private var soundingChord: ChordDefinition {
        ChordDefinition(root: selectedRoot, quality: selectedQuality)
    }

    /// Shape chord played relative to `capoFret` (equals `soundingChord` when Capo == 0).
    private var shapeChord: ChordDefinition {
        ReverseChordAnalyzer.shapeChord(forSounding: soundingChord, capoFret: capoFret)
    }

    private var activePreset: TuningPreset {
        controller.settings.activePreset
    }

    private var voicings: [ChordVoicing] {
        // Filter voicings whose real neck maxFret <= 15 when capo is clamped
        let raw = ChordVoicingEngine.voicings(for: shapeChord, preset: activePreset)
        let valid = raw.filter { ($0.maxFret + capoFret) <= ChordVoicingEngine.maxNeckFret }
        return valid.isEmpty ? raw : valid
    }

    private var currentVoicing: ChordVoicing? {
        guard !voicings.isEmpty else { return nil }
        return voicings[max(0, min(selectedVoicingIndex, voicings.count - 1))]
    }

    private var smartCapoHint: (capoFret: Int, shapeChord: ChordDefinition)? {
        guard capoFret == 0 else { return nil }
        return ReverseChordAnalyzer.suggestedEasyCapo(forSounding: soundingChord, preset: activePreset)
    }

    public var body: some View {
        VStack(spacing: 8) {
            // Compact Sub-Mode Switcher + Capo Menu
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(ChordStudioSubMode.allCases) { m in
                        let active = subMode == m
                        Button {
                            HapticsEngine.selection()
                            withAnimation(.easeInOut(duration: 0.16)) { subMode = m }
                        } label: {
                            Text(m.rawValue)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(active ? StudioTheme.surfaceElevated : Color.clear))
                                .foregroundStyle(active ? StudioTheme.textPrimary : StudioTheme.textMuted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Capsule().fill(StudioTheme.surface))
                .overlay(Capsule().stroke(StudioTheme.hardwareStroke, lineWidth: 1))

                Spacer()

                if subMode == .library {
                    HStack(spacing: 6) {
                        favoritesMenuPill
                        capoMenuPill
                    }
                }
            }
            .padding(.horizontal, 16)

            // Active Sub-Mode Content
            switch subMode {
            case .library:
                libraryBody
            case .reverse:
                ReverseFretboardView(controller: controller)
            case .scales:
                ScaleFretboardView(controller: controller, initialRoot: selectedRoot)
            }
        }
        .onAppear {
            consumePendingNavigationIfNeeded()
        }
        .onChange(of: controller.pendingChordNavigation) { _, _ in
            consumePendingNavigationIfNeeded()
        }
        .onChange(of: selectedRoot) { _, _ in selectedVoicingIndex = 0 }
        .onChange(of: selectedQuality) { _, _ in selectedVoicingIndex = 0 }
        .onChange(of: capoFret) { _, _ in selectedVoicingIndex = 0 }
        .onChange(of: controller.settings.selectedPresetID) { _, _ in selectedVoicingIndex = 0 }
    }

    private func consumePendingNavigationIfNeeded() {
        guard let target = controller.pendingChordNavigation else { return }
        subMode = .library
        selectedRoot = target.root
        selectedQuality = target.quality
        selectedVoicingIndex = 0
        controller.pendingChordNavigation = nil
    }

    // MARK: - Library Sub-Mode

    private var libraryBody: some View {
        VStack(spacing: 8) {
            // 1. Zero-Scroll 12-Root Grid + Quick Quality Row
            VStack(spacing: 5) {
                rootGridPicker
                qualityRowPicker
            }
            .padding(.horizontal, 16)

            // 2. Hero Chord Card (+ Capo Shape Info / Smart Capo Tip + Strum/Arp)
            heroChordCard
                .padding(.horizontal, 16)

            // 3. Voicing Context Header
            voicingHeaderBar
                .padding(.horizontal, 16)

            // 4. Interactive Continuous Horizontal 15-Fret Rosewood Fretboard (Capo-aware!)
            HorizontalFretboardView(
                preset: activePreset,
                chord: shapeChord,
                voicings: voicings,
                selectedVoicingIndex: $selectedVoicingIndex,
                labelMode: labelMode,
                showAllNeckTones: showAllNeckTones,
                capoFret: capoFret,
                onPluckMidi: { midi in
                    ensureAudioReady()
                    controller.playMidiNote(midi)
                }
            )
            .padding(.horizontal, 16)

            // 5. Full-Neck 15-Fret Position Mini-Map
            FretboardMiniMapView(
                voicings: voicings,
                selectedIndex: $selectedVoicingIndex
            )
            .padding(.horizontal, 16)

            // 6. Bottom Label & Ghost-Map Controls
            displayControlBar
                .padding(.horizontal, 16)

            Spacer(minLength: 0)
        }
    }

    private var favoritesMenuPill: some View {
        let isFav = controller.isFavoriteChord(soundingChord)
        return Menu {
            Button {
                HapticsEngine.selection()
                controller.toggleFavoriteChord(soundingChord)
            } label: {
                Label(
                    isFav ? "Remove \(soundingChord.symbol) from Saved" : "Save \(soundingChord.symbol)",
                    systemImage: isFav ? "star.slash" : "star.fill"
                )
            }
            if !controller.favoriteChords.isEmpty {
                Divider()
                ForEach(controller.favoriteChords, id: \.self) { fav in
                    Button {
                        HapticsEngine.selection()
                        selectedRoot = fav.root
                        selectedQuality = fav.quality
                        selectedVoicingIndex = 0
                    } label: {
                        HStack {
                            Text("\(fav.symbol)  (\(fav.quality.fullName))")
                            if fav == soundingChord { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: isFav ? "star.fill" : "star")
                    .font(.system(size: 10.5, weight: .bold))
                if !controller.favoriteChords.isEmpty {
                    Text("\(controller.favoriteChords.count)")
                        .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                }
            }
            .foregroundStyle(isFav ? StudioTheme.close : StudioTheme.textSecondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Capsule().fill(isFav ? StudioTheme.close.opacity(0.15) : StudioTheme.surface))
            .overlay(Capsule().stroke(isFav ? StudioTheme.close.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Saved favorite chords")
    }

    private var capoMenuPill: some View {
        Menu {
            Button("No Capo (Open)") { capoFret = 0 }
            Divider()
            ForEach(1...10, id: \.self) { fret in
                Button {
                    HapticsEngine.selection()
                    capoFret = fret
                } label: {
                    HStack {
                        let sh = ReverseChordAnalyzer.shapeChord(forSounding: soundingChord, capoFret: fret)
                        Text("Capo Fret \(fret)  →  Play \(sh.symbol)")
                        if capoFret == fret { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "paperclip")
                    .font(.system(size: 10.5, weight: .bold))
                Text(capoFret == 0 ? "Capo" : "Capo \(capoFret)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(capoFret > 0 ? .black : StudioTheme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(capoFret > 0 ? StudioTheme.close : StudioTheme.surface))
            .overlay(Capsule().stroke(capoFret > 0 ? StudioTheme.close : Color.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var rootGridPicker: some View {
        let rows: [[PitchClass]] = [
            [.c, .cSharp, .d, .eFlat, .e, .f],
            [.fSharp, .g, .aFlat, .a, .bFlat, .b]
        ]
        return VStack(spacing: 4) {
            ForEach(0..<2, id: \.self) { rIdx in
                HStack(spacing: 5) {
                    ForEach(rows[rIdx]) { root in
                        let isSelected = root == selectedRoot
                        Button {
                            HapticsEngine.selection()
                            selectedRoot = root
                        } label: {
                            Text(root.displayName)
                                .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                                .frame(maxWidth: .infinity)
                                .frame(height: 26)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isSelected ? StudioTheme.close : StudioTheme.surface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(isSelected ? StudioTheme.close : Color.white.opacity(0.07), lineWidth: 1)
                                        )
                                )
                                .foregroundStyle(isSelected ? .black : StudioTheme.textPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var qualityRowPicker: some View {
        let isExtendedSelected = !Self.primaryQualities.contains(selectedQuality)
        return HStack(spacing: 4) {
            ForEach(Self.primaryQualities) { q in
                let isSelected = q == selectedQuality
                Button {
                    HapticsEngine.selection()
                    selectedQuality = q
                } label: {
                    Text(q.chipLabel)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(
                            Capsule()
                                .fill(isSelected ? StudioTheme.accent.opacity(0.24) : StudioTheme.surface)
                                .overlay(
                                    Capsule()
                                        .stroke(isSelected ? StudioTheme.accent : Color.white.opacity(0.08), lineWidth: 1)
                                )
                        )
                        .foregroundStyle(isSelected ? StudioTheme.accent : StudioTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }

            Menu {
                ForEach(ChordQuality.allCases.filter { !Self.primaryQualities.contains($0) }) { q in
                    Button {
                        HapticsEngine.selection()
                        selectedQuality = q
                    } label: {
                        HStack {
                            Text("\(selectedRoot.displayName)\(q.symbolSuffix)  (\(q.fullName))")
                            if q == selectedQuality { Image(systemName: "checkmark") }
                        }
                    }
                }
            } label: {
                HStack(spacing: 2) {
                    Text(isExtendedSelected ? selectedQuality.chipLabel : "+12")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .padding(.horizontal, 7)
                .frame(height: 26)
                .background(
                    Capsule()
                        .fill(isExtendedSelected ? StudioTheme.accent.opacity(0.24) : StudioTheme.surfaceElevated)
                        .overlay(
                            Capsule()
                                .stroke(isExtendedSelected ? StudioTheme.accent : Color.white.opacity(0.10), lineWidth: 1)
                        )
                )
                .foregroundStyle(isExtendedSelected ? StudioTheme.accent : StudioTheme.textSecondary)
            }
            .buttonStyle(.plain)
        }
    }

    private var heroChordCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(soundingChord.symbol)
                        .font(.system(size: 27, weight: .heavy, design: .rounded))
                        .foregroundStyle(StudioTheme.textPrimary)

                    if capoFret > 0 {
                        Text("Play \(shapeChord.symbol) · Capo \(capoFret)")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(StudioTheme.close)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(StudioTheme.close.opacity(0.16)))
                            .lineLimit(1)
                    } else if let hint = smartCapoHint {
                        Button {
                            HapticsEngine.selection()
                            capoFret = hint.capoFret
                        } label: {
                            Text("Easy: Capo \(hint.capoFret) → \(hint.shapeChord.symbol)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(StudioTheme.close)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(StudioTheme.close.opacity(0.14)))
                                .overlay(Capsule().stroke(StudioTheme.close.opacity(0.40), lineWidth: 0.8))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(soundingChord.quality.fullName)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(StudioTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 4) {
                    ForEach(Array(soundingChord.orderedNoteNames.enumerated()), id: \.offset) { idx, noteName in
                        Text(noteName)
                            .font(.system(size: 10, weight: .heavy, design: .monospaced))
                            .foregroundStyle(idx == 0 ? .black : StudioTheme.textPrimary)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(idx == 0 ? StudioTheme.close : StudioTheme.surfaceElevated))
                    }
                    Text(soundingChord.quality.formulaString.replacingOccurrences(of: " – ", with: "-"))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(StudioTheme.textMuted)
                        .lineLimit(1)
                        .padding(.leading, 2)
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Button {
                    HapticsEngine.pegTap()
                    strumActive(arpeggio: true)
                } label: {
                    Image(systemName: "music.note")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(StudioTheme.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(StudioTheme.surfaceElevated))
                        .overlay(Circle().stroke(Color.white.opacity(0.10), lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    HapticsEngine.pegTap()
                    strumActive(arpeggio: false)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 11.5, weight: .bold))
                        Text("Strum")
                            .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(Capsule().fill(StudioTheme.accent))
                    .shadow(color: StudioTheme.accent.opacity(0.38), radius: 7)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .studioCard(cornerRadius: 15, accentBorder: capoFret > 0 ? StudioTheme.close.opacity(0.45) : nil)
    }

    private var voicingHeaderBar: some View {
        HStack(spacing: 6) {
            if let v = currentVoicing {
                Text(v.shapeLabel)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(StudioTheme.textPrimary)
                    .lineLimit(1)

                Text(capoFret > 0 ? "Capo +\(v.maxFret)" : v.fretRangeText)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioTheme.accent)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(StudioTheme.accent.opacity(0.15)))
                    .lineLimit(1)

                Text(v.tabSignature)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(StudioTheme.textMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                Button {
                    guard selectedVoicingIndex > 0 else { return }
                    HapticsEngine.selection()
                    selectedVoicingIndex -= 1
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(selectedVoicingIndex > 0 ? StudioTheme.textPrimary : StudioTheme.textMuted.opacity(0.35))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(StudioTheme.surface))
                }
                .buttonStyle(.plain)

                Text("\(min(selectedVoicingIndex + 1, max(1, voicings.count)))/\(max(1, voicings.count))")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioTheme.textSecondary)
                    .frame(minWidth: 24)

                Button {
                    guard selectedVoicingIndex < voicings.count - 1 else { return }
                    HapticsEngine.selection()
                    selectedVoicingIndex += 1
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(selectedVoicingIndex < voicings.count - 1 ? StudioTheme.textPrimary : StudioTheme.textMuted.opacity(0.35))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(StudioTheme.surface))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var displayControlBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(FretLabelMode.allCases) { mode in
                    let active = labelMode == mode
                    Button {
                        HapticsEngine.selection()
                        labelMode = mode
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(active ? StudioTheme.surfaceElevated : Color.clear))
                            .foregroundStyle(active ? StudioTheme.textPrimary : StudioTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Capsule().fill(StudioTheme.surface))
            .overlay(Capsule().stroke(StudioTheme.hardwareStroke, lineWidth: 1))

            Spacer()

            Button {
                HapticsEngine.selection()
                withAnimation(.easeInOut(duration: 0.18)) { showAllNeckTones.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Circle().fill(showAllNeckTones ? StudioTheme.inTune : StudioTheme.textMuted).frame(width: 6, height: 6)
                    Text("Neck Map")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(showAllNeckTones ? StudioTheme.inTune : StudioTheme.textMuted)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Capsule().fill(showAllNeckTones ? StudioTheme.inTune.opacity(0.14) : StudioTheme.surface))
                .overlay(Capsule().stroke(showAllNeckTones ? StudioTheme.inTune.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private func ensureAudioReady() {
        guard !controller.isPreviewInstance else { return }
        if !controller.isRunning { controller.requestMicrophoneAndStart() }
    }

    private func strumActive(arpeggio: Bool) {
        guard let v = currentVoicing else { return }
        ensureAudioReady()
        controller.strumChord(v, arpeggio: arpeggio, capoShift: capoFret)
    }
}
