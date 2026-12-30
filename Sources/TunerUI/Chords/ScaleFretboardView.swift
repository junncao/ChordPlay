import SwiftUI
import TunerCore

/// SmartChord × Fender Tune Dual-Layer Scale + Chord-Target Horizontal Fretboard Map:
/// - 10 Essential Scales & Modes across 5 swipeable ergonomic CAGED Box Positions (Frets 0–15)
/// - Dual-Layer Chord Target Highlighting: Gold = Root, Emerald = Active Chord Target Tones (3/5/b7),
///   Violet = Blue Note (b5), Cyan = Scale Passing Tones!
public struct ScaleFretboardView: View {
    @ObservedObject public var controller: AudioTunerController
    @State private var selectedRoot: PitchClass
    @State private var selectedScale: ScaleType
    @State private var selectedBoxIndex: Int
    @State private var highlightChordTargets: Bool
    @State private var showDegrees: Bool
    @State private var dragX: CGFloat = 0

    private static let quickScales: [ScaleType] = [
        .minorPentatonic, .majorPentatonic, .blues, .major, .naturalMinor
    ]

    private let totalFrets = ScaleFretboardEngine.maxNeckFret
    private let nutWidth: CGFloat = 44
    private let fretWidth: CGFloat = 68

    public init(
        controller: AudioTunerController,
        initialRoot: PitchClass = .a,
        initialScale: ScaleType = .minorPentatonic,
        initialBoxIndex: Int = 0
    ) {
        self.controller = controller
        self._selectedRoot = State(initialValue: initialRoot)
        self._selectedScale = State(initialValue: initialScale)
        self._selectedBoxIndex = State(initialValue: initialBoxIndex)
        self._highlightChordTargets = State(initialValue: true)
        self._showDegrees = State(initialValue: true)
    }

    private var preset: TuningPreset { controller.settings.activePreset }
    private var stringCount: Int { preset.strings.count }
    private var overlayChord: ChordDefinition {
        ChordDefinition(root: selectedRoot, quality: selectedScale.defaultOverlayChordQuality)
    }
    private var boxes: [ScaleBoxPosition] {
        ScaleFretboardEngine.boxPositions(
            root: selectedRoot,
            scale: selectedScale,
            overlayChord: highlightChordTargets ? overlayChord : nil,
            preset: preset
        )
    }
    private var allScaleNotes: [ScaleFretNote] {
        ScaleFretboardEngine.allScaleNotes(
            root: selectedRoot,
            scale: selectedScale,
            overlayChord: highlightChordTargets ? overlayChord : nil,
            preset: preset
        )
    }
    private var activeBox: ScaleBoxPosition? {
        guard !boxes.isEmpty else { return nil }
        return boxes[max(0, min(selectedBoxIndex, boxes.count - 1))]
    }

    public var body: some View {
        VStack(spacing: 9) {
            // 1. Key Grid + Scale Selector Row
            VStack(spacing: 6) {
                keyGrid
                scaleRow
            }
            .padding(.horizontal, 16)

            // 2. Scale Hero Card + Play Ascending Box Audio
            scaleHeroCard
                .padding(.horizontal, 16)

            // 3. Interactive Horizontal 15-Fret Scale & Chord-Tone Fretboard
            scaleFretboardCanvas
                .padding(.horizontal, 16)

            // 4. 5-Box CAGED Quick Position Pills (Crisp 2-line studio chips, zero text crowding)
            HStack(spacing: 6) {
                ForEach(Array(boxes.enumerated()), id: \.element.id) { idx, box in
                    let active = idx == selectedBoxIndex
                    Button {
                        HapticsEngine.selection()
                        selectedBoxIndex = idx
                    } label: {
                        VStack(spacing: 1.5) {
                            Text("Box \(box.boxNumber)")
                                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                            Text(box.startFret == 0 ? "F0–\(box.endFret)" : "F\(box.startFret)–\(box.endFret)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(active ? Color.black.opacity(0.75) : StudioTheme.textMuted)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(active ? StudioTheme.accent : StudioTheme.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .stroke(active ? StudioTheme.accent : Color.white.opacity(0.08), lineWidth: 1)
                                )
                        )
                        .foregroundStyle(active ? .black : StudioTheme.textPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)

            // 5. Dual-Layer Controls (Chord Target Overlay + Degree/Note Toggle)
            HStack(spacing: 8) {
                Button {
                    HapticsEngine.selection()
                    highlightChordTargets.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(highlightChordTargets ? StudioTheme.inTune : StudioTheme.textMuted).frame(width: 6, height: 6)
                        Text("Targets: \(overlayChord.symbol)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(highlightChordTargets ? StudioTheme.inTune : StudioTheme.textMuted)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(highlightChordTargets ? StudioTheme.inTune.opacity(0.14) : StudioTheme.surface))
                    .overlay(Capsule().stroke(highlightChordTargets ? StudioTheme.inTune.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    HapticsEngine.selection()
                    showDegrees.toggle()
                } label: {
                    Text(showDegrees ? "Degrees (R b3 5)" : "Notes (A C E)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(StudioTheme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(StudioTheme.surface))
                        .overlay(Capsule().stroke(StudioTheme.hardwareStroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)

            // 6. Dual-Layer Color Legend Card
            HStack(spacing: 10) {
                legendDot(color: StudioTheme.close, label: "Root")
                legendDot(color: StudioTheme.inTune, label: "Chord Tone")
                legendDot(color: StudioTheme.accent, label: "Scale")
                legendDot(color: Color(red: 0.72, green: 0.45, blue: 1.0), label: "Blue b5")
                Spacer()
                Text("Swipe neck")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(StudioTheme.textMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .studioCard(cornerRadius: 12)
            .padding(.horizontal, 16)

            Spacer(minLength: 0)
        }
        .onChange(of: selectedRoot) { _, _ in selectedBoxIndex = 0 }
        .onChange(of: selectedScale) { _, _ in selectedBoxIndex = 0 }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(StudioTheme.textSecondary)
                .lineLimit(1)
        }
    }

    private var keyGrid: some View {
        let rows: [[PitchClass]] = [
            [.c, .cSharp, .d, .eFlat, .e, .f],
            [.fSharp, .g, .aFlat, .a, .bFlat, .b]
        ]
        return VStack(spacing: 5) {
            ForEach(0..<2, id: \.self) { r in
                HStack(spacing: 5) {
                    ForEach(rows[r]) { root in
                        let active = root == selectedRoot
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
                                        .fill(active ? StudioTheme.close : StudioTheme.surface)
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(active ? StudioTheme.close : Color.white.opacity(0.07), lineWidth: 1))
                                )
                                .foregroundStyle(active ? .black : StudioTheme.textPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var scaleRow: some View {
        let isExtended = !Self.quickScales.contains(selectedScale)
        return HStack(spacing: 4) {
            ForEach(Self.quickScales) { sc in
                let active = sc == selectedScale
                Button {
                    HapticsEngine.selection()
                    selectedScale = sc
                } label: {
                    Text(sc.shortLabel)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 27)
                        .background(Capsule().fill(active ? StudioTheme.accent.opacity(0.24) : StudioTheme.surface))
                        .overlay(Capsule().stroke(active ? StudioTheme.accent : Color.white.opacity(0.08), lineWidth: 1))
                        .foregroundStyle(active ? StudioTheme.accent : StudioTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }

            Menu {
                ForEach(ScaleType.allCases.filter { !Self.quickScales.contains($0) }) { sc in
                    Button {
                        HapticsEngine.selection()
                        selectedScale = sc
                    } label: {
                        Text(sc.rawValue)
                    }
                }
            } label: {
                HStack(spacing: 2) {
                    Text(isExtended ? selectedScale.shortLabel : "+5")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .padding(.horizontal, 8)
                .frame(height: 27)
                .background(Capsule().fill(isExtended ? StudioTheme.accent.opacity(0.24) : StudioTheme.surfaceElevated))
                .overlay(Capsule().stroke(isExtended ? StudioTheme.accent : Color.white.opacity(0.10), lineWidth: 1))
                .foregroundStyle(isExtended ? StudioTheme.accent : StudioTheme.textSecondary)
            }
            .buttonStyle(.plain)
        }
    }

    private var scaleHeroCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(selectedRoot.displayName) \(selectedScale.rawValue)")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(StudioTheme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(selectedScale.formulaString)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioTheme.accent)
                    if let box = activeBox {
                        Text("Frets \(box.startFret)–\(box.endFret)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(StudioTheme.textMuted)
                    }
                }
            }

            Spacer()

            Button {
                HapticsEngine.pegTap()
                if let box = activeBox, !controller.isPreviewInstance {
                    if !controller.isRunning { controller.requestMicrophoneAndStart() }
                    controller.playScaleNotes(box.ascendingMidiNotes)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10.5, weight: .bold))
                    Text("Scale")
                        .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(Capsule().fill(StudioTheme.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .studioCard(cornerRadius: 15)
    }

    private var scaleFretboardCanvas: some View {
        let totalW = nutWidth + CGFloat(totalFrets) * fretWidth + 24

        return GeometryReader { geo in
            let viewportW = geo.size.width
            let boardTop: CGFloat = 10
            let rulerH: CGFloat = 24
            let boardH = max(145, geo.size.height - boardTop - rulerH - 6)
            let minOff = min(0, viewportW - totalW)
            let baseOff = scrollOffsetX(for: activeBox, viewportW: viewportW, totalW: totalW)
            let curOff = max(minOff - 28, min(28, baseOff + dragX))
            let boxSet = Set(activeBox?.notes.map(\.id) ?? [])

            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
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
                        // Box Spotlight
                        if let box = activeBox {
                            let sF = max(1, box.startFret)
                            let eF = max(sF, box.endFret)
                            let x0 = nutWidth + CGFloat(sF - 1) * fretWidth
                            let x1 = nutWidth + CGFloat(eF) * fretWidth
                            ctx.fill(Path(CGRect(x: x0, y: boardTop, width: x1 - x0, height: boardH)),
                                     with: .color(StudioTheme.inTune.opacity(0.08)))
                        }
                        // Nut
                        ctx.fill(Path(roundedRect: CGRect(x: nutWidth - 6, y: boardTop - 1, width: 7, height: boardH + 2), cornerRadius: 2),
                                 with: .color(StudioTheme.ivoryNut))

                        let inlays: Set<Int> = [3, 5, 7, 9, 15]
                        for f in 1...totalFrets {
                            let cx = nutWidth + (CGFloat(f) - 0.5) * fretWidth
                            if inlays.contains(f) {
                                ctx.fill(Path(ellipseIn: CGRect(x: cx - 4.5, y: boardTop + boardH * 0.5 - 4.5, width: 9, height: 9)),
                                         with: .color(Color.white.opacity(0.22)))
                            } else if f == 12 {
                                ctx.fill(Path(ellipseIn: CGRect(x: cx - 4.5, y: boardTop + boardH * 0.28 - 4.5, width: 9, height: 9)),
                                         with: .color(Color.white.opacity(0.26)))
                                ctx.fill(Path(ellipseIn: CGRect(x: cx - 4.5, y: boardTop + boardH * 0.72 - 4.5, width: 9, height: 9)),
                                         with: .color(Color.white.opacity(0.26)))
                            }
                            let wireX = nutWidth + CGFloat(f) * fretWidth
                            ctx.fill(Path(CGRect(x: wireX - 1.2, y: boardTop, width: 2.4, height: boardH)),
                                     with: .color(StudioTheme.chromeMid.opacity(0.82)))
                            let inBox = activeBox.map { f >= max(1, $0.startFret) && f <= $0.endFret } ?? false
                            let lbl = Text("\(f)")
                                .font(.system(size: inBox ? 11 : 10, weight: inBox ? .heavy : .medium, design: .monospaced))
                                .foregroundColor(inBox ? StudioTheme.inTune : StudioTheme.textMuted)
                            ctx.draw(lbl, at: CGPoint(x: cx, y: boardTop + boardH + rulerH * 0.54))
                        }

                        for sIdx in 0..<stringCount {
                            let y = rowY(sIdx: sIdx, boardTop: boardTop, boardH: boardH)
                            let gauge = CGFloat(1.0 + Double(stringCount - 1 - sIdx) * 0.35)
                            var p = Path()
                            p.move(to: CGPoint(x: nutWidth - 4, y: y))
                            p.addLine(to: CGPoint(x: neckRect.maxX, y: y))
                            ctx.stroke(p, with: .color(Color(red: 0.84, green: 0.76, blue: 0.64).opacity(0.60)), lineWidth: gauge)
                        }
                    }

                    // Scale Note Dots (In-Box bright + Out-of-Box subtle ghost tones)
                    ForEach(allScaleNotes) { note in
                        let inBox = boxSet.contains(note.id)
                        let cx = note.fret == 0 ? nutWidth * 0.44 : nutWidth + (CGFloat(note.fret) - 0.5) * fretWidth
                        let cy = rowY(sIdx: note.stringIndex, boardTop: boardTop, boardH: boardH)
                        let col = colorFor(note)
                        let labelText = showDegrees ? note.degreeLabel : note.pitchClass.displayName

                        Button {
                            HapticsEngine.pegTap()
                            if !controller.isPreviewInstance {
                                if !controller.isRunning { controller.requestMicrophoneAndStart() }
                                controller.playMidiNote(note.midiNote)
                            }
                        } label: {
                            ZStack {
                                if inBox {
                                    Circle().fill(col.opacity(0.24)).frame(width: 30, height: 30)
                                    Circle()
                                        .fill(col)
                                        .frame(width: 23, height: 23)
                                        .overlay(Circle().stroke(Color.white.opacity(note.isRoot ? 0.7 : 0.2), lineWidth: note.isRoot ? 1.5 : 0.8))
                                    Text(labelText)
                                        .font(.system(size: labelText.count > 2 ? 8.5 : 10, weight: .black, design: .rounded))
                                        .foregroundStyle(.black)
                                } else {
                                    Circle().fill(StudioTheme.background.opacity(0.65)).frame(width: 18, height: 18)
                                    Circle().stroke(col.opacity(0.42), lineWidth: 1.1).frame(width: 18, height: 18)
                                    Text(labelText)
                                        .font(.system(size: 7.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(col.opacity(0.70))
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .position(x: cx, y: cy)
                    }
                }
                .frame(width: totalW, height: geo.size.height, alignment: .topLeading)
                .offset(x: curOff)
                .animation(.interactiveSpring(response: 0.34, dampingFraction: 0.82), value: selectedBoxIndex)
                .animation(.interactiveSpring(response: 0.24, dampingFraction: 0.84), value: dragX == 0)
            }
            .frame(width: viewportW, height: geo.size.height, alignment: .topLeading)
            .background(StudioTheme.surfaceRecessed)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(StudioTheme.hardwareStroke, lineWidth: 1))
            .gesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { v in dragX = v.translation.width }
                    .onEnded { v in
                        if abs(v.translation.width) > 36 {
                            let next = v.translation.width < 0
                                ? min(boxes.count - 1, selectedBoxIndex + 1)
                                : max(0, selectedBoxIndex - 1)
                            if next != selectedBoxIndex {
                                HapticsEngine.selection()
                                selectedBoxIndex = next
                            }
                        }
                        dragX = 0
                    }
            )
        }
        .frame(minHeight: 205, maxHeight: 256)
    }

    private func scrollOffsetX(for box: ScaleBoxPosition?, viewportW: CGFloat, totalW: CGFloat) -> CGFloat {
        guard let box else { return 0 }
        let minOff = min(0, viewportW - totalW)
        if box.startFret == 0 { return 0 }
        let midF = Double(box.startFret + box.endFret) * 0.5
        let targetX = nutWidth + CGFloat(midF - 0.5) * fretWidth
        return max(minOff, min(0, viewportW * 0.50 - targetX))
    }

    private func rowY(sIdx: Int, boardTop: CGFloat, boardH: CGFloat) -> CGFloat {
        let padY: CGFloat = 18
        let usable = max(20, boardH - padY * 2)
        let rowFromTop = (stringCount - 1) - sIdx
        let frac = stringCount == 1 ? 0.5 : CGFloat(rowFromTop) / CGFloat(stringCount - 1)
        return boardTop + padY + frac * usable
    }

    private func colorFor(_ note: ScaleFretNote) -> Color {
        if note.isRoot { return StudioTheme.close }
        if note.isBlueNote { return Color(red: 0.72, green: 0.54, blue: 0.99) }
        if highlightChordTargets && note.isChordTargetTone { return StudioTheme.inTune }
        return StudioTheme.accent
    }
}
