import SwiftUI
import TunerCore

/// Oolimo-inspired Interactive Reverse Chord Analyzer:
/// Tap ANY fret across the horizontal 15-fret rosewood neck (or toggle open/mute on the nut),
/// and instantly identify exact chord names, slash inversions (`C/G`, `D/F#`), and enharmonic aliases!
public struct ReverseFretboardView: View {
    @ObservedObject public var controller: AudioTunerController
    @State private var tappedFrets: [Int?]
    @State private var neckOffsetFret: Int = 0
    @State private var dragX: CGFloat = 0

    private let totalFrets = ChordVoicingEngine.maxNeckFret
    private let nutWidth: CGFloat = 46
    private let fretWidth: CGFloat = 68

    public init(
        controller: AudioTunerController,
        initialFrets: [Int?]? = nil
    ) {
        self.controller = controller
        let defaultCount = controller.settings.activePreset.strings.count
        if let f = initialFrets, f.count == defaultCount {
            self._tappedFrets = State(initialValue: f)
        } else if defaultCount == 6 {
            // Start with an evocative slash chord (C/G = 332010) so the screen immediately demonstrates power!
            self._tappedFrets = State(initialValue: [3, 3, 2, 0, 1, 0])
        } else {
            self._tappedFrets = State(initialValue: Array(repeating: 0, count: defaultCount))
        }
    }

    private var preset: TuningPreset { controller.settings.activePreset }
    private var stringCount: Int { preset.strings.count }
    private var matches: [ReverseChordMatch] {
        ReverseChordAnalyzer.analyze(frets: tappedFrets, preset: preset)
    }
    private var topMatch: ReverseChordMatch? { matches.first }

    private var soundingMidis: [Int] {
        var out: [Int] = []
        for (i, fOpt) in tappedFrets.enumerated() where i < preset.strings.count {
            if let f = fOpt { out.append(preset.strings[i].midiNote + f) }
        }
        return out
    }

    public var body: some View {
        VStack(spacing: 10) {
            // 1. Live Identified Chord Result Card
            resultHeroCard
                .padding(.horizontal, 16)

            // 2. Alternative / Enharmonic Aliases + Quick Mystery Presets
            if matches.count > 1 {
                HStack(spacing: 6) {
                    Text("ALSO")
                        .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(StudioTheme.textMuted)
                    ForEach(matches.dropFirst().prefix(3)) { alt in
                        Text(alt.displaySymbol)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(StudioTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(StudioTheme.surface))
                            .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 1))
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
            }

            // 3. Interactive Tap-Any-Fret Horizontal Rosewood Neck (Swipeable Frets 0–15!)
            tappableFretboard
                .padding(.horizontal, 16)

            // 4. Quick Neck Position Jump Bar + Presets & Clear
            HStack(spacing: 6) {
                Text("NECK:")
                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(StudioTheme.textMuted)

                ForEach([(0, "F1–5"), (4, "F5–9"), (8, "F9–13"), (10, "F11–15")], id: \.0) { startFret, label in
                    let active = neckOffsetFret == startFret
                    Button {
                        HapticsEngine.selection()
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            neckOffsetFret = startFret
                        }
                    } label: {
                        Text(label)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(active ? .black : StudioTheme.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(active ? StudioTheme.accent : StudioTheme.surface))
                            .overlay(Capsule().stroke(active ? StudioTheme.accent : Color.white.opacity(0.08), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(.horizontal, 16)

            // 5. Quick Mystery Presets & Clear Bar
            HStack(spacing: 6) {
                Text("TRY:")
                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(StudioTheme.textMuted)

                ForEach(quickExamples, id: \.0) { label, pattern in
                    Button {
                        HapticsEngine.selection()
                        tappedFrets = pattern
                        neckOffsetFret = 0
                        strumCurrent()
                    } label: {
                        Text(label)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(StudioTheme.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(StudioTheme.surface))
                            .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    HapticsEngine.selection()
                    tappedFrets = Array(repeating: nil, count: stringCount)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.system(size: 10, weight: .bold))
                        Text("Clear")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(StudioTheme.outOfTune)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(StudioTheme.outOfTune.opacity(0.14)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)

            // 6. String-by-String Pitch & Interval Anatomy Strip (Oolimo-style!)
            stringAnatomyCard
                .padding(.horizontal, 16)

            Spacer(minLength: 0)
        }
        .onChange(of: controller.settings.selectedPresetID) { _, _ in
            tappedFrets = Array(repeating: nil, count: preset.strings.count)
        }
    }

    private var stringAnatomyCard: some View {
        let rootPC = topMatch?.chord.root
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("STRING ANATOMY")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(StudioTheme.textMuted)
                Spacer()
                Text("Tap frets to edit · Tap nut for Open / Mute")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(StudioTheme.textMuted)
            }

            HStack(spacing: 5) {
                ForEach(0..<stringCount, id: \.self) { sIdx in
                    let str = preset.strings[sIdx]
                    let fOpt = sIdx < tappedFrets.count ? tappedFrets[sIdx] : nil
                    let midi = fOpt.map { str.midiNote + $0 }
                    let pc = midi.map { PitchClass.from(midi: $0) }
                    let octave = midi.map { ($0 / 12) - 1 }
                    let isRoot = (pc != nil && pc == rootPC)
                    let degLabel: String = {
                        guard let pc, let rootPC else { return "—" }
                        let iv = (pc.rawValue - rootPC.rawValue + 12) % 12
                        let names = ["R", "b2", "2", "b3", "3", "4", "b5", "5", "#5", "6", "b7", "7"]
                        return names[iv]
                    }()

                    VStack(spacing: 3) {
                        Text("S\(str.stringNumber)")
                            .font(.system(size: 9, weight: .heavy, design: .monospaced))
                            .foregroundStyle(StudioTheme.textMuted)

                        if let pc, let octave {
                            Text("\(pc.displayName)\(octave)")
                                .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(isRoot ? StudioTheme.close : StudioTheme.textPrimary)
                            Text(degLabel)
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(isRoot ? StudioTheme.close : StudioTheme.accent)
                        } else {
                            Text("✕")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(StudioTheme.outOfTune.opacity(0.75))
                            Text("Mute")
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .foregroundStyle(StudioTheme.textMuted)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isRoot ? StudioTheme.close.opacity(0.14) : StudioTheme.surfaceElevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(isRoot ? StudioTheme.close.opacity(0.55) : Color.white.opacity(0.06), lineWidth: 1)
                            )
                    )
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .studioCard(cornerRadius: 15)
    }

    private var quickExamples: [(String, [Int?])] {
        guard stringCount == 6 else { return [] }
        return [
            ("C/G", [3, 3, 2, 0, 1, 0]),
            ("D/F#", [2, 0, 0, 2, 3, 2]),
            ("Em9", [0, 2, 0, 0, 0, 2]),
            ("Fmaj7", [nil, nil, 3, 2, 1, 0])
        ]
    }

    private var resultHeroCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                if let match = topMatch {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(match.displaySymbol)
                            .font(.system(size: 32, weight: .heavy, design: .rounded))
                            .foregroundStyle(StudioTheme.textPrimary)
                        Text(match.subtitle)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(StudioTheme.textSecondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 4) {
                        ForEach(Array(match.chord.orderedNoteNames.enumerated()), id: \.offset) { idx, note in
                            Text(note)
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                .foregroundStyle(idx == 0 ? .black : StudioTheme.textPrimary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(idx == 0 ? StudioTheme.close : StudioTheme.surfaceElevated))
                        }
                        Text(tabSig)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(StudioTheme.accent)
                            .padding(.leading, 4)
                    }
                } else {
                    Text(soundingMidis.isEmpty ? "Tap Frets" : "Custom Cluster")
                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                        .foregroundStyle(StudioTheme.textSecondary)
                    Text(soundingMidis.isEmpty ? "Tap any string & fret below to decode a chord" : "Played notes: \(uniquePlayedNoteNames)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(StudioTheme.textMuted)
                }
            }

            Spacer(minLength: 4)

            Button {
                HapticsEngine.pegTap()
                strumCurrent()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("Strum")
                        .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Capsule().fill(soundingMidis.isEmpty ? StudioTheme.textMuted : StudioTheme.accent))
            }
            .buttonStyle(.plain)
            .disabled(soundingMidis.isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .studioCard(cornerRadius: 16, accentBorder: topMatch != nil ? StudioTheme.accent.opacity(0.45) : nil)
    }

    private var tappableFretboard: some View {
        let totalW = nutWidth + CGFloat(totalFrets) * fretWidth + 24

        return GeometryReader { geo in
            let viewportW = geo.size.width
            let boardTop: CGFloat = 10
            let rulerH: CGFloat = 24
            let boardH = max(145, geo.size.height - boardTop - rulerH - 6)
            let minOff = min(0, viewportW - totalW)
            let baseOff = max(minOff, min(0, -CGFloat(neckOffsetFret) * fretWidth))
            let curOff = max(minOff - 28, min(28, baseOff + dragX))

            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    // Rosewood Neck Canvas
                    Canvas { ctx, size in
                        let neckRect = CGRect(x: nutWidth, y: boardTop, width: CGFloat(totalFrets) * fretWidth, height: boardH)
                        ctx.fill(
                            Path(roundedRect: neckRect, cornerRadius: 4),
                            with: .linearGradient(
                                Gradient(colors: [StudioTheme.woodMid, StudioTheme.woodDark, StudioTheme.woodMid.opacity(0.9)]),
                                startPoint: CGPoint(x: neckRect.minX, y: neckRect.minY),
                                endPoint: CGPoint(x: neckRect.minX, y: neckRect.maxY)
                            )
                        )
                        // Ivory Nut
                        let nutRect = CGRect(x: nutWidth - 6, y: boardTop - 1, width: 7, height: boardH + 2)
                        ctx.fill(Path(roundedRect: nutRect, cornerRadius: 2), with: .color(StudioTheme.ivoryNut))

                        // Pearl Inlays & Fret Wires
                        let singleInlays: Set<Int> = [3, 5, 7, 9, 15]
                        for f in 1...totalFrets {
                            let cx = nutWidth + (CGFloat(f) - 0.5) * fretWidth
                            if singleInlays.contains(f) {
                                ctx.fill(Path(ellipseIn: CGRect(x: cx - 5, y: boardTop + boardH * 0.5 - 5, width: 10, height: 10)),
                                         with: .color(Color.white.opacity(0.22)))
                            } else if f == 12 {
                                ctx.fill(Path(ellipseIn: CGRect(x: cx - 5, y: boardTop + boardH * 0.28 - 5, width: 10, height: 10)),
                                         with: .color(Color.white.opacity(0.26)))
                                ctx.fill(Path(ellipseIn: CGRect(x: cx - 5, y: boardTop + boardH * 0.72 - 5, width: 10, height: 10)),
                                         with: .color(Color.white.opacity(0.26)))
                            }
                            let wireX = nutWidth + CGFloat(f) * fretWidth
                            ctx.fill(Path(CGRect(x: wireX - 1.2, y: boardTop, width: 2.4, height: boardH)),
                                     with: .color(StudioTheme.chromeMid.opacity(0.85)))
                            let lbl = Text("\(f)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(StudioTheme.textSecondary)
                            ctx.draw(lbl, at: CGPoint(x: cx, y: boardTop + boardH + rulerH * 0.54))
                        }

                        // Strings (High e top -> Low E bottom)
                        for sIdx in 0..<stringCount {
                            let y = rowY(sIdx: sIdx, boardTop: boardTop, boardH: boardH)
                            let gauge = CGFloat(1.0 + Double(stringCount - 1 - sIdx) * 0.36)
                            var p = Path()
                            p.move(to: CGPoint(x: nutWidth - 4, y: y))
                            p.addLine(to: CGPoint(x: neckRect.maxX, y: y))
                            let muted = (sIdx < tappedFrets.count ? tappedFrets[sIdx] : nil) == nil
                            ctx.stroke(p, with: .color(Color(red: 0.84, green: 0.76, blue: 0.64).opacity(muted ? 0.24 : 0.75)), lineWidth: gauge)
                        }
                    }

                    // Interactive Nut Buttons (Open O <-> Muted X)
                    ForEach(0..<stringCount, id: \.self) { sIdx in
                        let y = rowY(sIdx: sIdx, boardTop: boardTop, boardH: boardH)
                        let val = sIdx < tappedFrets.count ? tappedFrets[sIdx] : nil
                        let strLabel = preset.strings[sIdx].label

                        Button {
                            HapticsEngine.pegTap()
                            if val == 0 {
                                tappedFrets[sIdx] = nil
                            } else {
                                tappedFrets[sIdx] = 0
                                pluck(midi: preset.strings[sIdx].midiNote)
                            }
                        } label: {
                            ZStack {
                                if val == 0 {
                                    Circle()
                                        .fill(StudioTheme.accent.opacity(0.20))
                                        .frame(width: 24, height: 24)
                                    Circle()
                                        .stroke(StudioTheme.accent, lineWidth: 2)
                                        .frame(width: 24, height: 24)
                                    Text(PitchClass.from(midi: preset.strings[sIdx].midiNote).displayName)
                                        .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                                        .foregroundStyle(StudioTheme.accent)
                                } else if val == nil {
                                    HStack(spacing: 2) {
                                        Text(strLabel)
                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                            .foregroundStyle(StudioTheme.textMuted.opacity(0.55))
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9.5, weight: .heavy))
                                            .foregroundStyle(StudioTheme.outOfTune.opacity(0.75))
                                    }
                                } else {
                                    Text(strLabel)
                                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(StudioTheme.textMuted.opacity(0.6))
                                }
                            }
                            .frame(width: 38, height: 28)
                        }
                        .buttonStyle(.plain)
                        .position(x: nutWidth * 0.44, y: y)
                    }

                    // Interactive Fretted Grid Hitboxes (Strings x Frets 1..15)
                    ForEach(0..<stringCount, id: \.self) { sIdx in
                        let y = rowY(sIdx: sIdx, boardTop: boardTop, boardH: boardH)
                        let currentFret = sIdx < tappedFrets.count ? tappedFrets[sIdx] : nil

                        ForEach(1...totalFrets, id: \.self) { fret in
                            let cx = nutWidth + (CGFloat(fret) - 0.5) * fretWidth
                            let isSelected = currentFret == fret
                            let midi = preset.strings[sIdx].midiNote + fret
                            let pc = PitchClass.from(midi: midi)
                            let isRoot = topMatch?.chord.root == pc

                            Button {
                                HapticsEngine.pegTap()
                                if isSelected {
                                    tappedFrets[sIdx] = nil
                                } else {
                                    tappedFrets[sIdx] = fret
                                    pluck(midi: midi)
                                }
                            } label: {
                                ZStack {
                                    Color.clear.frame(width: fretWidth - 6, height: 28)
                                    if isSelected {
                                        let col = isRoot ? StudioTheme.close : StudioTheme.accent
                                        Circle()
                                            .fill(col.opacity(0.24))
                                            .frame(width: 34, height: 34)
                                        Circle()
                                            .fill(col)
                                            .frame(width: 26, height: 26)
                                            .shadow(color: col.opacity(0.65), radius: 7)
                                        Text(pc.displayName)
                                            .font(.system(size: 10.5, weight: .black, design: .rounded))
                                            .foregroundStyle(.black)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .position(x: cx, y: y)
                        }
                    }
                }
                .frame(width: totalW, height: geo.size.height, alignment: .topLeading)
                .offset(x: curOff)
                .animation(.interactiveSpring(response: 0.30, dampingFraction: 0.84), value: neckOffsetFret)
                .animation(.interactiveSpring(response: 0.24, dampingFraction: 0.85), value: dragX == 0)
            }
            .frame(width: viewportW, height: geo.size.height, alignment: .topLeading)
            .background(StudioTheme.surfaceRecessed)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(StudioTheme.hardwareStroke, lineWidth: 1))
            .gesture(
                DragGesture(minimumDistance: 14)
                    .onChanged { v in dragX = v.translation.width }
                    .onEnded { v in
                        let deltaFrets = Int(round(-v.translation.width / fretWidth))
                        neckOffsetFret = max(0, min(totalFrets - 4, neckOffsetFret + deltaFrets))
                        dragX = 0
                    }
            )
        }
        .frame(minHeight: 225, maxHeight: 280)
    }

    private func rowY(sIdx: Int, boardTop: CGFloat, boardH: CGFloat) -> CGFloat {
        let padY: CGFloat = 18
        let usable = max(20, boardH - padY * 2)
        let rowFromTop = (stringCount - 1) - sIdx
        let frac = stringCount == 1 ? 0.5 : CGFloat(rowFromTop) / CGFloat(stringCount - 1)
        return boardTop + padY + frac * usable
    }

    private var tabSig: String {
        tappedFrets.map { $0.map { "\($0)" } ?? "x" }.joined(separator: tappedFrets.compactMap { $0 }.max() ?? 0 >= 10 ? "-" : "")
    }

    private var uniquePlayedNoteNames: String {
        let pcs = Array(Set(soundingMidis.map { PitchClass.from(midi: $0) })).sorted { $0.rawValue < $1.rawValue }
        return pcs.map(\.displayName).joined(separator: " · ")
    }

    private func pluck(midi: Int) {
        guard !controller.isPreviewInstance else { return }
        if !controller.isRunning { controller.requestMicrophoneAndStart() }
        controller.playMidiNote(midi)
    }

    private func strumCurrent() {
        guard !controller.isPreviewInstance, !soundingMidis.isEmpty else { return }
        if !controller.isRunning { controller.requestMicrophoneAndStart() }
        controller.strumMidiNotes(soundingMidis, arpeggio: false)
    }
}
