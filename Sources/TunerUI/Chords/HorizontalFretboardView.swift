import SwiftUI
import TunerCore

/// Commercial-grade Interactive Horizontal Guitar Fretboard Map (Oolimo × Fender Tune × SmartChord):
/// - Continuous 15-fret horizontal rosewood guitar neck (Nut on left, Frets 1 → 15 ascending right)
/// - High e (thinnest) at top → Low E (thickest wound) at bottom (matches player gaze & TAB convention)
/// - Smooth left/right DragGesture: dragging LEFT glides toward higher frets and snaps cleanly across CAGED voicings
/// - Renders barre chord bridge pills, color-coded Root/Interval dots, optional full-neck ghost chord-tone map,
///   and tap-to-pluck audio preview on any note!
public struct HorizontalFretboardView: View {
    public let preset: TuningPreset
    public let chord: ChordDefinition
    public let voicings: [ChordVoicing]
    @Binding public var selectedVoicingIndex: Int
    public let labelMode: FretLabelMode
    public let showAllNeckTones: Bool
    public let capoFret: Int
    public let onPluckMidi: (Int) -> Void

    @State private var dragTranslationX: CGFloat = 0
    @State private var lastPluckedKey: String? = nil

    private let totalFrets: Int = ChordVoicingEngine.maxNeckFret
    private let nutAreaWidth: CGFloat = 46
    private let fretWidth: CGFloat = 68

    public init(
        preset: TuningPreset,
        chord: ChordDefinition,
        voicings: [ChordVoicing],
        selectedVoicingIndex: Binding<Int>,
        labelMode: FretLabelMode,
        showAllNeckTones: Bool,
        capoFret: Int = 0,
        onPluckMidi: @escaping (Int) -> Void
    ) {
        self.preset = preset
        self.chord = chord
        self.voicings = voicings
        self._selectedVoicingIndex = selectedVoicingIndex
        self.labelMode = labelMode
        self.showAllNeckTones = showAllNeckTones
        self.capoFret = max(0, min(10, capoFret))
        self.onPluckMidi = onPluckMidi
    }

    private var activeVoicing: ChordVoicing? {
        guard !voicings.isEmpty else { return nil }
        let safe = max(0, min(selectedVoicingIndex, voicings.count - 1))
        return voicings[safe]
    }

    private var allNeckTones: [StringFretPosition] {
        ChordVoicingEngine.allNeckChordTones(for: chord, preset: preset, maxFret: totalFrets)
    }

    private var stringCount: Int { max(4, preset.strings.count) }

    /// Total horizontal width of the 15-fret neck canvas (Nut area + 15 frets + right tail padding).
    private var totalNeckWidth: CGFloat {
        nutAreaWidth + CGFloat(totalFrets) * fretWidth + 32
    }

    /// Target horizontal scroll offset (<= 0) that places `voicing` cleanly into the viewport focus zone.
    private func scrollOffsetX(for voicing: ChordVoicing?, viewportWidth: CGFloat) -> CGFloat {
        guard let v = voicing else { return 0 }
        let minOffset = min(0, viewportWidth - totalNeckWidth)

        // Open position relative to capo (or Fret 0): anchor right next to the capo / bone nut!
        if v.focusStartFret == 0 {
            if capoFret <= 1 { return 0 }
            let capoX = nutAreaWidth + CGFloat(capoFret - 1) * fretWidth
            return max(minOffset, min(0, 26 - capoX))
        }

        // Closed / Barre voicing: place actual neck frets (shifted by capoFret) centered in viewport
        let actualMin = v.minFrettedFret + capoFret
        let actualMax = v.maxFret + capoFret
        let voicingCenterFret = Double(actualMin + actualMax) * 0.5
        let targetCenterX = nutAreaWidth + CGFloat(voicingCenterFret - 0.5) * fretWidth
        let desired = (viewportWidth * 0.50) - targetCenterX
        return max(minOffset, min(0, desired))
    }

    /// X-coordinate of the center of a given fret (`0` = open string zone left of nut, `1..15` = center of fret cell).
    private func xCenter(forFret fret: Int) -> CGFloat {
        if fret <= 0 {
            return nutAreaWidth * 0.44
        }
        return nutAreaWidth + (CGFloat(fret) - 0.5) * fretWidth
    }

    /// Y-coordinate for `stringIndex` (0 = Low E at BOTTOM, `stringCount - 1` = High e at TOP).
    private func yPosition(forStringIndex stringIndex: Int, boardTop: CGFloat, boardHeight: CGFloat) -> CGFloat {
        let padY: CGFloat = 18
        let usable = max(20, boardHeight - padY * 2)
        // Invert so highest string (index = count - 1) is at top (row 0), lowest string (index = 0) is at bottom!
        let rowFromTop = (stringCount - 1) - stringIndex
        let frac = stringCount == 1 ? 0.5 : CGFloat(rowFromTop) / CGFloat(stringCount - 1)
        return boardTop + padY + frac * usable
    }

    public var body: some View {
        GeometryReader { geo in
            let viewportW = geo.size.width
            let boardTop: CGFloat = 10
            let rulerHeight: CGFloat = 24
            let boardHeight = max(140, geo.size.height - boardTop - rulerHeight - 6)
            let baseScrollX = scrollOffsetX(for: activeVoicing, viewportWidth: viewportW)
            let minScrollX = min(0, viewportW - totalNeckWidth)
            let currentScrollX = max(minScrollX - 36, min(36, baseScrollX + dragTranslationX))

            ZStack(alignment: .topLeading) {
                // Sliding Continuous 15-Fret Rosewood Guitar Neck
                ZStack(alignment: .topLeading) {
                    // 1. Rosewood Neck Canvas: wood grain, focus spotlight, frets, pearl inlays, strings, barre & ruler
                    fretboardCanvas(boardTop: boardTop, boardHeight: boardHeight, rulerHeight: rulerHeight)

                    // 2. Interactive Ghost Chord Tones (Full-Neck CAGED Map Layer)
                    if showAllNeckTones {
                        ghostTonesOverlay(boardTop: boardTop, boardHeight: boardHeight)
                    }

                    // 3. Active Focused Voicing Overlay (Barre Bridge + Crisp Finger/Note/Interval Dots + Open/Mute Badges)
                    if let voicing = activeVoicing {
                        activeVoicingOverlay(voicing: voicing, boardTop: boardTop, boardHeight: boardHeight)
                    }
                }
                .frame(width: totalNeckWidth, height: geo.size.height, alignment: .topLeading)
                .offset(x: currentScrollX)
                .animation(.interactiveSpring(response: 0.34, dampingFraction: 0.82), value: selectedVoicingIndex)
                .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.84), value: dragTranslationX == 0)

                // Subtle Left/Right Edge Vignettes indicating continuous scrollable neck
                edgeVignettes(currentScrollX: currentScrollX, minScrollX: minScrollX)
            }
            .frame(width: viewportW, height: geo.size.height, alignment: .topLeading)
            .background(StudioTheme.surfaceRecessed)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(StudioTheme.hardwareStroke, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { value in
                        dragTranslationX = value.translation.width
                    }
                    .onEnded { value in
                        handleSwipeEnd(
                            translationX: value.translation.width,
                            predictedEndX: value.predictedEndTranslation.width,
                            currentBaseOffset: baseScrollX,
                            viewportWidth: viewportW
                        )
                    }
            )
        }
        .frame(minHeight: 205, maxHeight: 256)
    }

    // MARK: - Swipe Physics & Voicing Snapping

    private func handleSwipeEnd(
        translationX: CGFloat,
        predictedEndX: CGFloat,
        currentBaseOffset: CGFloat,
        viewportWidth: CGFloat
    ) {
        defer { dragTranslationX = 0 }
        guard voicings.count > 1 else { return }

        // 1. Crisp directional flick (left flick -> next higher voicing; right flick -> previous lower voicing)
        let velocityLike = predictedEndX - translationX
        if abs(translationX) > 32 && abs(translationX) < 130 && abs(velocityLike) > 40 {
            let nextIdx = translationX < 0
                ? min(voicings.count - 1, selectedVoicingIndex + 1)
                : max(0, selectedVoicingIndex - 1)
            if nextIdx != selectedVoicingIndex {
                HapticsEngine.selection()
                selectedVoicingIndex = nextIdx
            }
            return
        }

        // 2. Long drag: find the voicing whose ideal viewport offset is closest to where user dragged the neck!
        let projectedOffset = currentBaseOffset + translationX + velocityLike * 0.35
        var bestIdx = selectedVoicingIndex
        var bestDist = CGFloat.infinity
        for (idx, v) in voicings.enumerated() {
            let ideal = scrollOffsetX(for: v, viewportWidth: viewportWidth)
            let d = abs(ideal - projectedOffset)
            if d < bestDist {
                bestDist = d
                bestIdx = idx
            }
        }
        if bestIdx != selectedVoicingIndex {
            HapticsEngine.selection()
            selectedVoicingIndex = bestIdx
        }
    }

    // MARK: - Rosewood Neck Canvas

    private func fretboardCanvas(boardTop: CGFloat, boardHeight: CGFloat, rulerHeight: CGFloat) -> some View {
        Canvas { ctx, size in
            let neckRect = CGRect(x: nutAreaWidth, y: boardTop, width: CGFloat(totalFrets) * fretWidth, height: boardHeight)

            // 1. Rosewood fretboard wood base + horizontal wood grain
            ctx.fill(
                Path(roundedRect: neckRect, cornerRadius: 4),
                with: .linearGradient(
                    Gradient(colors: [StudioTheme.woodMid, StudioTheme.woodDark, StudioTheme.woodMid.opacity(0.9)]),
                    startPoint: CGPoint(x: neckRect.minX, y: neckRect.minY),
                    endPoint: CGPoint(x: neckRect.minX, y: neckRect.maxY)
                )
            )
            for yLine in stride(from: neckRect.minY + 6, through: neckRect.maxY - 6, by: 7.0) {
                var grain = Path()
                grain.move(to: CGPoint(x: neckRect.minX, y: yLine))
                grain.addLine(to: CGPoint(x: neckRect.maxX, y: yLine + 1.5))
                ctx.stroke(grain, with: .color(Color.black.opacity(0.14)), lineWidth: 1.0)
            }

            // 2. Subtle Glowing Spotlight Zone behind the Active Voicing's Frets
            if let v = activeVoicing {
                let hiStartFret = max(1, (v.focusStartFret == 0 ? 1 : v.minFrettedFret) + capoFret)
                let hiEndFret = min(totalFrets, max(hiStartFret, v.maxFret + capoFret))
                let x0 = nutAreaWidth + CGFloat(hiStartFret - 1) * fretWidth
                let x1 = nutAreaWidth + CGFloat(hiEndFret) * fretWidth
                let focusRect = CGRect(x: x0, y: boardTop, width: x1 - x0, height: boardHeight)
                ctx.fill(
                    Path(focusRect),
                    with: .color(StudioTheme.accent.opacity(0.09))
                )
                // Top & bottom subtle accent edge rails on focused zone
                var topRail = Path()
                topRail.move(to: CGPoint(x: x0 + 2, y: boardTop + 1))
                topRail.addLine(to: CGPoint(x: x1 - 2, y: boardTop + 1))
                ctx.stroke(topRail, with: .color(StudioTheme.accent.opacity(0.55)), lineWidth: 2.0)

                var botRail = Path()
                botRail.move(to: CGPoint(x: x0 + 2, y: boardTop + boardHeight - 1))
                botRail.addLine(to: CGPoint(x: x1 - 2, y: boardTop + boardHeight - 1))
                ctx.stroke(botRail, with: .color(StudioTheme.accent.opacity(0.55)), lineWidth: 2.0)
            }

            // 3. Ivory Bone Nut at Fret 0
            let nutRect = CGRect(x: nutAreaWidth - 6, y: boardTop - 1, width: 7, height: boardHeight + 2)
            ctx.fill(
                Path(roundedRect: nutRect, cornerRadius: 2),
                with: .linearGradient(
                    Gradient(colors: [StudioTheme.ivoryNut, Color(white: 0.72)]),
                    startPoint: CGPoint(x: nutRect.minX, y: nutRect.minY),
                    endPoint: CGPoint(x: nutRect.maxX, y: nutRect.minY)
                )
            )

            // 4. Mother-of-Pearl Fretboard Inlay Dots (3, 5, 7, 9, double 12, 15)
            let singleInlays: Set<Int> = [3, 5, 7, 9, 15]
            for fret in 1...totalFrets {
                let fx = xCenter(forFret: fret)
                if singleInlays.contains(fret) {
                    let dotR = CGRect(x: fx - 5, y: boardTop + boardHeight * 0.5 - 5, width: 10, height: 10)
                    ctx.fill(Path(ellipseIn: dotR), with: .color(Color(red: 0.88, green: 0.86, blue: 0.82).opacity(0.26)))
                } else if fret == 12 {
                    let d1 = CGRect(x: fx - 5, y: boardTop + boardHeight * 0.28 - 5, width: 10, height: 10)
                    let d2 = CGRect(x: fx - 5, y: boardTop + boardHeight * 0.72 - 5, width: 10, height: 10)
                    ctx.fill(Path(ellipseIn: d1), with: .color(Color(red: 0.88, green: 0.86, blue: 0.82).opacity(0.32)))
                    ctx.fill(Path(ellipseIn: d2), with: .color(Color(red: 0.88, green: 0.86, blue: 0.82).opacity(0.32)))
                }
            }

            // 5. Brushed Nickel-Silver Fret Wires (1...15)
            for fret in 1...totalFrets {
                let wireX = nutAreaWidth + CGFloat(fret) * fretWidth
                let wireRect = CGRect(x: wireX - 1.3, y: boardTop, width: 2.6, height: boardHeight)
                ctx.fill(
                    Path(wireRect),
                    with: .linearGradient(
                        Gradient(colors: [StudioTheme.chromeDark, StudioTheme.chromeLight, StudioTheme.chromeDark]),
                        startPoint: CGPoint(x: wireRect.minX, y: wireRect.minY),
                        endPoint: CGPoint(x: wireRect.maxX, y: wireRect.minY)
                    )
                )
            }

            // 6. Top & bottom cream fretboard binding strips
            ctx.stroke(
                Path(roundedRect: neckRect, cornerRadius: 4),
                with: .color(Color(red: 0.86, green: 0.82, blue: 0.74).opacity(0.22)),
                lineWidth: 1.2
            )

            // 7. Graduated Guitar Strings (High e thin silver at top -> Low E thick phosphor-bronze at bottom)
            for sIdx in 0..<stringCount {
                let y = yPosition(forStringIndex: sIdx, boardTop: boardTop, boardHeight: boardHeight)
                let isMuted = activeVoicing?.positions[safe: sIdx]?.isMuted ?? false
                let thickness = CGFloat(1.0 + Double(stringCount - 1 - sIdx) * 0.36)
                let isWoundBass = sIdx < (stringCount / 2)
                let baseColor = isWoundBass
                    ? Color(red: 0.84, green: 0.72, blue: 0.56) // Phosphor-bronze wound
                    : Color(red: 0.84, green: 0.87, blue: 0.92) // Plain steel

                var strLine = Path()
                strLine.move(to: CGPoint(x: nutAreaWidth - 4, y: y))
                strLine.addLine(to: CGPoint(x: neckRect.maxX, y: y))
                ctx.stroke(
                    strLine,
                    with: .color(baseColor.opacity(isMuted ? 0.22 : 0.72)),
                    lineWidth: thickness
                )
            }

            // 7b. Physical Metallic Guitar Capo Clamp Bar (when Capo >= 1)
            if capoFret > 0 {
                let capoX = xCenter(forFret: capoFret)
                let clampRect = CGRect(x: capoX - 9, y: boardTop - 4, width: 18, height: boardHeight + 8)
                ctx.fill(
                    Path(roundedRect: clampRect, cornerRadius: 6),
                    with: .linearGradient(
                        Gradient(colors: [StudioTheme.chromeLight, StudioTheme.chromeMid, StudioTheme.chromeDark]),
                        startPoint: CGPoint(x: clampRect.minX, y: clampRect.minY),
                        endPoint: CGPoint(x: clampRect.maxX, y: clampRect.minY)
                    )
                )
                ctx.stroke(Path(roundedRect: clampRect, cornerRadius: 6), with: .color(StudioTheme.close.opacity(0.85)), lineWidth: 1.5)
            }

            // 8. Fret Number Ruler along bottom
            let rulerY = boardTop + boardHeight + rulerHeight * 0.54
            let focusLo = activeVoicing.map { ($0.focusStartFret == 0 ? 1 : $0.minFrettedFret) + capoFret } ?? 1
            let focusHi = (activeVoicing?.maxFret ?? 4) + capoFret
            for fret in 1...totalFrets {
                let fx = xCenter(forFret: fret)
                let isCapo = fret == capoFret
                let inFocus = fret >= focusLo && fret <= focusHi
                let isInlay = singleInlays.contains(fret) || fret == 12
                let label = Text(isCapo ? "C\(fret)" : "\(fret)")
                    .font(.system(size: isCapo || inFocus ? 11 : 10, weight: isCapo || inFocus ? .heavy : (isInlay ? .bold : .medium), design: .monospaced))
                    .foregroundColor(isCapo ? StudioTheme.close : (inFocus ? StudioTheme.accent : (isInlay ? StudioTheme.textSecondary : StudioTheme.textMuted)))
                ctx.draw(label, at: CGPoint(x: fx, y: rulerY))
            }
        }
    }

    // MARK: - Full-Neck Ghost Chord Tones Layer (CAGED Interconnection Map)

    private func ghostTonesOverlay(boardTop: CGFloat, boardHeight: CGFloat) -> some View {
        let activeKeys: Set<String> = {
            guard let v = activeVoicing else { return [] }
            return Set(v.positions.compactMap { p in
                guard let f = p.fret else { return nil }
                return "\(p.stringIndex)-\(f + capoFret)"
            })
        }()
        // Sounding chord pitch classes for accurate ghost map even when capo is clamped
        let soundingChord = ChordDefinition(root: chord.root.transposed(by: capoFret), quality: chord.quality)
        let neckTones = ChordVoicingEngine.allNeckChordTones(for: soundingChord, preset: preset, maxFret: totalFrets)

        return ZStack(alignment: .topLeading) {
            ForEach(neckTones.filter { ($0.fret ?? 0) > capoFret && !activeKeys.contains("\($0.stringIndex)-\($0.fret ?? -1)") }, id: \.self) { pos in
                if let f = pos.fret, let midi = pos.midiNote {
                    let x = xCenter(forFret: f)
                    let y = yPosition(forStringIndex: pos.stringIndex, boardTop: boardTop, boardHeight: boardHeight)
                    let ghostColor = pos.isRoot ? StudioTheme.close : StudioTheme.accent

                    Button {
                        HapticsEngine.pegTap()
                        lastPluckedKey = "ghost-\(pos.stringIndex)-\(f)"
                        onPluckMidi(midi)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(StudioTheme.background.opacity(0.62))
                                .frame(width: 21, height: 21)
                            Circle()
                                .stroke(ghostColor.opacity(pos.isRoot ? 0.55 : 0.34), lineWidth: pos.isRoot ? 1.5 : 1.1)
                                .frame(width: 21, height: 21)
                            Text(ghostDotText(for: pos))
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundStyle(ghostColor.opacity(pos.isRoot ? 0.82 : 0.60))
                        }
                    }
                    .buttonStyle(.plain)
                    .position(x: x, y: y)
                }
            }
        }
    }

    // MARK: - Active Focused Voicing Overlay (Barre Bridge + Finger/Note/Interval Dots)

    private func activeVoicingOverlay(
        voicing: ChordVoicing,
        boardTop: CGFloat,
        boardHeight: CGFloat
    ) -> some View {
        ZStack(alignment: .topLeading) {
            // 1. Barre Bridge Pill (shifted by capoFret on real neck!)
            if let barre = voicing.barre, barre.fret + capoFret <= totalFrets {
                let x = xCenter(forFret: barre.fret + capoFret)
                let yTop = yPosition(forStringIndex: barre.toStringIndex, boardTop: boardTop, boardHeight: boardHeight)
                let yBot = yPosition(forStringIndex: barre.fromStringIndex, boardTop: boardTop, boardHeight: boardHeight)
                let bridgeH = abs(yBot - yTop) + 26
                let bridgeMidY = (yTop + yBot) * 0.5

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [StudioTheme.accent.opacity(0.45), StudioTheme.accent.opacity(0.28)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Capsule()
                            .stroke(StudioTheme.accent.opacity(0.85), lineWidth: 1.6)
                    )
                    .frame(width: 28, height: bridgeH)
                    .shadow(color: StudioTheme.accent.opacity(0.35), radius: 8)
                    .position(x: x, y: bridgeMidY)
            }

            // 2. Per-String Open/Mute Nut Markers & Fretted Dots
            ForEach(voicing.positions) { pos in
                let y = yPosition(forStringIndex: pos.stringIndex, boardTop: boardTop, boardHeight: boardHeight)
                let openLabel = preset.strings[safe: pos.stringIndex]?.label ?? ""

                if pos.isMuted {
                    // Muted string X on left of nut
                    HStack(spacing: 3) {
                        Text(openLabel)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(StudioTheme.textMuted.opacity(0.55))
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(StudioTheme.outOfTune.opacity(0.75))
                    }
                    .position(x: nutAreaWidth * 0.44, y: y)
                } else if pos.isOpen, let baseMidi = pos.midiNote {
                    // Open string glowing ring O on nut (or on Capo clamp when capoFret > 0!)
                    let soundingMidi = baseMidi + capoFret
                    let ringColor = dotColor(for: pos)
                    let openX = capoFret > 0 ? xCenter(forFret: capoFret) : nutAreaWidth * 0.44
                    Button {
                        HapticsEngine.pegTap()
                        onPluckMidi(soundingMidi)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(StudioTheme.background.opacity(capoFret > 0 ? 0.85 : 0.18))
                                .frame(width: 22, height: 22)
                            Circle()
                                .stroke(ringColor, lineWidth: 2.0)
                                .frame(width: 22, height: 22)
                            Text(openDotText(for: pos, fallback: openLabel))
                                .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(ringColor)
                        }
                    }
                    .buttonStyle(.plain)
                    .position(x: openX, y: y)
                } else if let relFret = pos.fret, relFret > 0, let baseMidi = pos.midiNote {
                    let neckFret = relFret + capoFret
                    let soundingMidi = baseMidi + capoFret
                    let x = xCenter(forFret: neckFret)
                    let fillCol = dotColor(for: pos)

                    // Subtle string name hint on nut edge when fret > 0
                    Text(openLabel)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(StudioTheme.textMuted.opacity(0.55))
                        .position(x: nutAreaWidth * 0.44, y: y)

                    if neckFret <= totalFrets {
                        Button {
                            HapticsEngine.pegTap()
                            onPluckMidi(soundingMidi)
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(fillCol.opacity(0.24))
                                    .frame(width: 34, height: 34)
                                Circle()
                                    .fill(fillCol)
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.white.opacity(pos.isRoot ? 0.65 : 0.25), lineWidth: pos.isRoot ? 1.6 : 1.0)
                                    )
                                    .shadow(color: fillCol.opacity(0.65), radius: 7)

                                Text(activeDotText(for: pos, soundingMidi: soundingMidi))
                                    .font(.system(size: activeDotText(for: pos, soundingMidi: soundingMidi).count > 2 ? 9.5 : 11.5, weight: .black, design: .rounded))
                                    .foregroundStyle(.black)
                            }
                        }
                        .buttonStyle(.plain)
                        .position(x: x, y: y)
                    }
                }
            }
        }
    }

    // MARK: - Edge Vignettes

    private func edgeVignettes(currentScrollX: CGFloat, minScrollX: CGFloat) -> some View {
        HStack {
            if currentScrollX < -8 {
                LinearGradient(
                    colors: [StudioTheme.surfaceRecessed.opacity(0.92), Color.clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 22)
            }
            Spacer()
            if currentScrollX > minScrollX + 8 {
                LinearGradient(
                    colors: [Color.clear, StudioTheme.surfaceRecessed.opacity(0.92)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 26)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Label & Semantic Color Helpers

    private func dotColor(for pos: StringFretPosition) -> Color {
        if pos.isRoot { return StudioTheme.close } // Warm Gold anchor for Root!
        if labelMode == .intervals {
            switch pos.intervalLabel {
            case "3", "b3": return StudioTheme.inTune
            case "7", "b7", "bb7", "9", "2", "6": return Color(red: 0.72, green: 0.54, blue: 0.99) // Studio Violet
            default: return StudioTheme.accent
            }
        }
        return StudioTheme.accent
    }

    private func activeDotText(for pos: StringFretPosition, soundingMidi: Int) -> String {
        switch labelMode {
        case .fingers:
            return pos.finger.map { "\($0)" } ?? "•"
        case .notes:
            return PitchClass.from(midi: soundingMidi).displayName
        case .intervals:
            return pos.intervalLabel
        }
    }

    private func openDotText(for pos: StringFretPosition, fallback: String) -> String {
        switch labelMode {
        case .fingers: return "O"
        case .notes:
            if let m = pos.midiNote { return PitchClass.from(midi: m + capoFret).displayName }
            return fallback
        case .intervals: return pos.intervalLabel
        }
    }

    private func ghostDotText(for pos: StringFretPosition) -> String {
        switch labelMode {
        case .intervals: return pos.intervalLabel
        default: return pos.pitchClass?.displayName ?? ""
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
