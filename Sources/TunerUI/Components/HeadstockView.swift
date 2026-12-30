import SwiftUI
import TunerCore

/// Sculpted Fender Tune × GuitarTuna Interactive Guitar Headstock:
/// - Rosewood/mahogany wood grain silhouette with specular chamfer, truss-rod bell & ivory bone nut
/// - Metallic chrome peg shafts connecting physical tuning buttons to string posts
/// - Focus-dimming hierarchy (active peg illuminates & scales up; tuned pegs wear emerald green checks)
/// - Real-time physically oscillating guitar strings (animated standing wave proportional to RMS volume!)
public struct HeadstockView: View {
    public let preset: TuningPreset
    public let layout: HeadstockLayout
    public let isLeftHanded: Bool
    public let snapshot: TunerSnapshot
    public let isAutoMode: Bool
    public let toleranceCents: Double
    public let onSelectString: (InstrumentString) -> Void

    public init(
        preset: TuningPreset,
        layout: HeadstockLayout,
        isLeftHanded: Bool,
        snapshot: TunerSnapshot,
        isAutoMode: Bool,
        toleranceCents: Double = 2.0,
        onSelectString: @escaping (InstrumentString) -> Void
    ) {
        self.preset = preset
        self.layout = layout
        self.isLeftHanded = isLeftHanded
        self.snapshot = snapshot
        self.isAutoMode = isAutoMode
        self.toleranceCents = toleranceCents
        self.onSelectString = onSelectString
    }

    private var splitColumns: (left: [InstrumentString], right: [InstrumentString]) {
        let s = preset.strings
        let rawLeft: [InstrumentString]
        let rawRight: [InstrumentString]
        switch layout {
        case .threePlusThree:
            rawLeft = Array(s.prefix(3).reversed())
            rawRight = Array(s.dropFirst(3))
        case .sixInLine, .fourInLine:
            rawLeft = Array(s.reversed())
            rawRight = []
        case .fourTwoPlusTwo:
            rawLeft = Array(s.prefix(2).reversed())
            rawRight = Array(s.dropFirst(2))
        case .fiveFourPlusOne, .sevenFourPlusThree:
            rawLeft = Array(s.prefix(4).reversed())
            rawRight = Array(s.dropFirst(4))
        }
        return isLeftHanded ? (rawRight, rawLeft) : (rawLeft, rawRight)
    }

    private var isInLineLayout: Bool {
        layout == .sixInLine || layout == .fourInLine
    }

    public var body: some View {
        let cols = splitColumns
        let maxSideCount = max(cols.left.count, cols.right.count)

        GeometryReader { outer in
            let headstockHeight = min(375, max(280, outer.size.height - 8))
            let headstockWidth: CGFloat = isInLineLayout ? 156 : 174
            let pegDiameter: CGFloat = maxSideCount >= 6 ? 44 : (maxSideCount >= 4 ? 50 : 58)

            HStack(spacing: -14) {
                Spacer(minLength: 4)

                // Left Peg Column (shafts tuck cleanly behind wood edge via negative spacing & zIndex)
                if !cols.left.isEmpty {
                    pegColumn(
                        strings: cols.left,
                        side: .left,
                        totalHeight: headstockHeight,
                        diameter: pegDiameter
                    )
                    .zIndex(0)
                }

                // Central Sculpted Rosewood Headstock + Animated Vibrating Strings
                ZStack {
                    HeadstockBodyCanvas(
                        preset: preset,
                        layout: layout,
                        isLeftHanded: isLeftHanded,
                        leftStrings: cols.left,
                        rightStrings: cols.right,
                        snapshot: snapshot,
                        toleranceCents: toleranceCents
                    )
                }
                .frame(width: headstockWidth, height: headstockHeight)
                .zIndex(1)

                // Right Peg Column
                if !cols.right.isEmpty {
                    pegColumn(
                        strings: cols.right,
                        side: .right,
                        totalHeight: headstockHeight,
                        diameter: pegDiameter
                    )
                    .zIndex(0)
                }

                Spacer(minLength: 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .frame(minHeight: 290, maxHeight: 390)
    }

    private enum PegSide { case left, right }

    private func pegColumn(
        strings: [InstrumentString],
        side: PegSide,
        totalHeight: CGFloat,
        diameter: CGFloat
    ) -> some View {
        let topPad: CGFloat = isInLineLayout ? 36 : 52
        let bottomPad: CGFloat = isInLineLayout ? 62 : 76
        let usableH = max(40, totalHeight - topPad - bottomPad)

        return ZStack(alignment: .top) {
            Color.clear.frame(width: diameter + 34, height: totalHeight)

            ForEach(Array(strings.enumerated()), id: \.element.id) { idx, str in
                let frac = strings.count == 1 ? 0.5 : CGFloat(idx) / CGFloat(strings.count - 1)
                let yCenter = topPad + frac * usableH

                HStack(spacing: 0) {
                    if side == .right {
                        chromeShaft(active: snapshot.activeString?.id == str.id)
                    }
                    pegButton(for: str, diameter: diameter)
                    if side == .left {
                        chromeShaft(active: snapshot.activeString?.id == str.id)
                    }
                }
                .position(x: (diameter + 34) / 2.0, y: yCenter)
            }
        }
        .frame(width: diameter + 34, height: totalHeight)
    }

    private func chromeShaft(active: Bool) -> some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        active ? StudioTheme.chromeLight : StudioTheme.chromeMid,
                        StudioTheme.chromeDark,
                        StudioTheme.chromeMid
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 28, height: 7)
            .overlay(
                Rectangle()
                    .fill(Color.white.opacity(active ? 0.45 : 0.18))
                    .frame(height: 1.5),
                alignment: .top
            )
    }

    private func pegButton(for string: InstrumentString, diameter: CGFloat) -> some View {
        let isActive = snapshot.activeString?.id == string.id
        let isTuned = snapshot.tunedStringIDs.contains(string.id)
        let isSignalOnThis = isActive && snapshot.isSignalActive
        let isLockedNow: Bool = {
            guard isActive else { return false }
            if case .lockedInTune = snapshot.guidance { return true }
            return false
        }()

        let activeColor: Color = {
            if isLockedNow || isTuned { return StudioTheme.inTune }
            if isSignalOnThis { return StudioTheme.pitchColor(cents: snapshot.stringCents, tolerance: toleranceCents) }
            if isActive { return StudioTheme.accent }
            return Color.white.opacity(0.20)
        }()

        // Focus dimming: when a string is actively being tuned, dim non-active untuned pegs slightly
        let opacity: Double = {
            if isActive || isTuned || !snapshot.isSignalActive { return 1.0 }
            return 0.62
        }()

        return Button {
            HapticsEngine.pegTap()
            onSelectString(string)
        } label: {
            ZStack(alignment: .topTrailing) {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: isActive
                                ? [activeColor.opacity(0.32), StudioTheme.surfaceElevated]
                                : [Color(red: 0.16, green: 0.19, blue: 0.25), Color(red: 0.09, green: 0.11, blue: 0.15)],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: diameter * 0.75
                        )
                    )
                    .frame(width: diameter, height: diameter)
                    .overlay(
                        Circle()
                            .stroke(
                                isActive || isTuned ? activeColor : Color.white.opacity(0.18),
                                lineWidth: isActive ? 2.6 : 1.3
                            )
                    )
                    .shadow(
                        color: isActive ? activeColor.opacity(0.55) : Color.black.opacity(0.55),
                        radius: isActive ? 11 : 4,
                        y: isActive ? 0 : 3
                    )
                    .overlay {
                        VStack(spacing: 0) {
                            Text(string.label)
                                .font(.system(size: diameter >= 48 ? 19 : 15, weight: .heavy, design: .rounded))
                                .foregroundStyle(isActive || isTuned ? .white : StudioTheme.textSecondary)
                            if diameter >= 46 {
                                Text("\(string.stringNumber)")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isActive ? activeColor : StudioTheme.textMuted)
                            }
                        }
                    }

                // GuitarTuna Emerald Checkmark Badge once tuned
                if isTuned {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: diameter >= 48 ? 17 : 14))
                        .foregroundStyle(StudioTheme.inTune)
                        .background(Circle().fill(StudioTheme.background).padding(2))
                        .offset(x: 4, y: -3)
                }
            }
            .scaleEffect(isActive ? 1.10 : 1.0)
            .opacity(opacity)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isActive)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("String \(string.stringNumber), note \(string.label)")
    }
}

/// Sculpted Rosewood Headstock + Standing-Wave Vibrating Guitar Strings.
private struct HeadstockBodyCanvas: View {
    let preset: TuningPreset
    let layout: HeadstockLayout
    let isLeftHanded: Bool
    let leftStrings: [InstrumentString]
    let rightStrings: [InstrumentString]
    let snapshot: TunerSnapshot
    let toleranceCents: Double

    private var isInLine: Bool {
        layout == .sixInLine || layout == .fourInLine
    }

    var body: some View {
        TimelineView(.animation(paused: !snapshot.isSignalActive)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate * 42.0
            let ampNorm = snapshot.isSignalActive ? max(0.0, min(1.0, (snapshot.rmsDB + 52.0) / 38.0)) : 0.0

            ZStack {
                // Sculpted Rosewood Headstock Shape with rich wood tone & chamfer rim
                HeadstockSilhouetteShape(layout: layout, isLeftHanded: isLeftHanded)
                    .fill(
                        LinearGradient(
                            colors: [StudioTheme.woodHighlight, StudioTheme.woodMid, StudioTheme.woodDark],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        // Subtle wood grain & truss-rod bell details clipped inside headstock
                        Canvas { ctx, size in
                            // Vertical subtle grain striations
                            for i in stride(from: 6.0, through: size.width - 6.0, by: 7.5) {
                                var g = Path()
                                g.move(to: CGPoint(x: i, y: 0))
                                g.addCurve(
                                    to: CGPoint(x: i + 3, y: size.height),
                                    control1: CGPoint(x: i - 4, y: size.height * 0.35),
                                    control2: CGPoint(x: i + 5, y: size.height * 0.68)
                                )
                                ctx.stroke(g, with: .color(Color.black.opacity(0.14)), lineWidth: 1.2)
                            }

                            // Pearloid headstock crown logo cleanly seated above the tuning posts (Martin-style!)
                            let logoText = Text("CHORDPLAY")
                                .font(.system(size: isInLine ? 6.2 : 8.0, weight: .bold, design: .serif))
                                .tracking(isInLine ? 1.2 : 2.0)
                                .foregroundColor(Color(red: 0.90, green: 0.84, blue: 0.70).opacity(0.62))
                            if isInLine {
                                let xLogo = isLeftHanded ? size.width * 0.45 : size.width * 0.53
                                ctx.draw(logoText, at: CGPoint(x: xLogo, y: size.height * 0.088))
                            } else {
                                ctx.draw(logoText, at: CGPoint(x: size.width * 0.50, y: size.height * 0.08))
                            }

                            // Classic truss-rod cover bell above the nut
                            var bell = Path()
                            let cx = size.width * 0.50
                            let bellBottom = size.height - 26
                            let bellTop = size.height - 62
                            bell.move(to: CGPoint(x: cx - 13, y: bellBottom))
                            bell.addQuadCurve(to: CGPoint(x: cx, y: bellTop), control: CGPoint(x: cx - 10, y: bellTop + 12))
                            bell.addQuadCurve(to: CGPoint(x: cx + 13, y: bellBottom), control: CGPoint(x: cx + 10, y: bellTop + 12))
                            bell.closeSubpath()
                            ctx.fill(bell, with: .color(Color.black.opacity(0.55)))
                            ctx.stroke(bell, with: .color(Color.white.opacity(0.14)), lineWidth: 0.8)
                        }
                        .clipShape(HeadstockSilhouetteShape(layout: layout, isLeftHanded: isLeftHanded))
                    )
                    .overlay(
                        HeadstockSilhouetteShape(layout: layout, isLeftHanded: isLeftHanded)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.24), Color.white.opacity(0.06), Color.black.opacity(0.4)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.6
                            )
                    )
                    .shadow(color: .black.opacity(0.70), radius: 18, y: 8)

                // Bone Nut, Metallic String Posts & Vibrating Strings
                Canvas { ctx, size in
                    let ordered = isLeftHanded ? Array(preset.strings.reversed()) : preset.strings
                    let count = max(1, ordered.count)
                    let nutWidth = size.width * 0.54
                    let startX = (size.width - nutWidth) / 2.0
                    let nutY = size.height - 23

                    // Carved ivory bone nut
                    let nutRect = CGRect(x: startX - 7, y: nutY, width: nutWidth + 14, height: 8)
                    ctx.fill(
                        Path(roundedRect: nutRect, cornerRadius: 2.5),
                        with: .linearGradient(
                            Gradient(colors: [StudioTheme.ivoryNut, Color(white: 0.74)]),
                            startPoint: CGPoint(x: nutRect.minX, y: nutRect.minY),
                            endPoint: CGPoint(x: nutRect.minX, y: nutRect.maxY)
                        )
                    )

                    for (idx, str) in ordered.enumerated() {
                        let frac = count == 1 ? 0.5 : Double(idx) / Double(count - 1)
                        let xNut = startX + CGFloat(frac) * nutWidth
                        let yPost = postY(for: str, height: size.height)
                        let xPost = postX(for: str, width: size.width)

                        let isActive = snapshot.activeString?.id == str.id
                        let isTuned = snapshot.tunedStringIDs.contains(str.id)
                        let isLockedNow: Bool = {
                            guard isActive else { return false }
                            if case .lockedInTune = snapshot.guidance { return true }
                            return false
                        }()

                        let strokeColor: Color
                        if isActive && snapshot.isSignalActive {
                            strokeColor = isLockedNow
                                ? StudioTheme.inTune
                                : StudioTheme.pitchColor(cents: snapshot.stringCents, tolerance: toleranceCents)
                        } else if isActive {
                            strokeColor = StudioTheme.accent
                        } else if isTuned {
                            strokeColor = StudioTheme.inTune.opacity(0.75)
                        } else {
                            strokeColor = Color(red: 0.78, green: 0.72, blue: 0.62).opacity(0.45) // Phosphor-bronze wire tint
                        }

                        // Draw string path: bottom neck -> nut -> post (vibrating standing wave when active!)
                        let vibOffset: CGFloat = (isActive && snapshot.isSignalActive)
                            ? CGFloat(sin(phase) * (2.6 * ampNorm))
                            : 0.0

                        var stringPath = Path()
                        stringPath.move(to: CGPoint(x: xNut, y: size.height))
                        stringPath.addLine(to: CGPoint(x: xNut, y: nutY + 3))
                        if abs(vibOffset) > 0.1 {
                            let midPt = CGPoint(x: (xNut + xPost) * 0.5 + vibOffset, y: (nutY + yPost) * 0.5)
                            stringPath.addQuadCurve(to: CGPoint(x: xPost, y: yPost), control: midPt)
                        } else {
                            stringPath.addLine(to: CGPoint(x: xPost, y: yPost))
                        }

                        let gauge = CGFloat(1.1 + Double(str.stringNumber) * 0.24)
                        if isActive && snapshot.isSignalActive {
                            // Soft glowing aura around vibrating string
                            ctx.stroke(stringPath, with: .color(strokeColor.opacity(0.35)), lineWidth: gauge + 4.5)
                        }
                        ctx.stroke(stringPath, with: .color(strokeColor), lineWidth: isActive ? gauge + 0.9 : gauge)

                        // Metallic chrome tuning post bushing + cap
                        let outerPost = CGRect(x: xPost - 7.5, y: yPost - 7.5, width: 15, height: 15)
                        ctx.fill(
                            Path(ellipseIn: outerPost),
                            with: .radialGradient(
                                Gradient(colors: [StudioTheme.chromeLight, StudioTheme.chromeDark]),
                                center: CGPoint(x: xPost - 2, y: yPost - 2),
                                startRadius: 1,
                                endRadius: 8
                            )
                        )
                        let innerPin = CGRect(x: xPost - 3.5, y: yPost - 3.5, width: 7, height: 7)
                        ctx.fill(Path(ellipseIn: innerPin), with: .color(isActive ? strokeColor : StudioTheme.chromeDark))
                    }
                }
            }
        }
    }

    private func postY(for string: InstrumentString, height: CGFloat) -> CGFloat {
        let topPad: CGFloat = isInLine ? 36 : 52
        let bottomPad: CGFloat = isInLine ? 62 : 76
        let usable = max(40, height - topPad - bottomPad)

        if let idx = leftStrings.firstIndex(where: { $0.id == string.id }) {
            let count = max(1, leftStrings.count)
            let frac = count == 1 ? 0.5 : CGFloat(idx) / CGFloat(count - 1)
            return topPad + frac * usable
        }
        if let idx = rightStrings.firstIndex(where: { $0.id == string.id }) {
            let count = max(1, rightStrings.count)
            let frac = count == 1 ? 0.5 : CGFloat(idx) / CGFloat(count - 1)
            return topPad + frac * usable
        }
        return height * 0.4
    }

    private func postX(for string: InstrumentString, width: CGFloat) -> CGFloat {
        if leftStrings.contains(where: { $0.id == string.id }) {
            return isInLine ? width * 0.27 : width * 0.24
        }
        return isInLine ? width * 0.73 : width * 0.76
    }
}

/// Sculpted vector silhouettes for classic acoustic 3+3 and Fender-style 6-in-line headstocks.
private struct HeadstockSilhouetteShape: Shape {
    let layout: HeadstockLayout
    let isLeftHanded: Bool

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height

        switch layout {
        case .sixInLine, .fourInLine:
            let leftSide = !isLeftHanded
            if leftSide {
                p.move(to: CGPoint(x: w * 0.23, y: h))
                p.addLine(to: CGPoint(x: w * 0.21, y: h * 0.87))
                p.addLine(to: CGPoint(x: w * 0.12, y: h * 0.14))
                p.addQuadCurve(to: CGPoint(x: w * 0.46, y: h * 0.02), control: CGPoint(x: w * 0.18, y: h * 0.01))
                p.addQuadCurve(to: CGPoint(x: w * 0.76, y: h * 0.18), control: CGPoint(x: w * 0.82, y: h * 0.04))
                p.addQuadCurve(to: CGPoint(x: w * 0.79, y: h * 0.87), control: CGPoint(x: w * 0.64, y: h * 0.54))
                p.addLine(to: CGPoint(x: w * 0.77, y: h))
            } else {
                p.move(to: CGPoint(x: w * 0.77, y: h))
                p.addLine(to: CGPoint(x: w * 0.79, y: h * 0.87))
                p.addLine(to: CGPoint(x: w * 0.88, y: h * 0.14))
                p.addQuadCurve(to: CGPoint(x: w * 0.54, y: h * 0.02), control: CGPoint(x: w * 0.82, y: h * 0.01))
                p.addQuadCurve(to: CGPoint(x: w * 0.24, y: h * 0.18), control: CGPoint(x: w * 0.18, y: h * 0.04))
                p.addQuadCurve(to: CGPoint(x: w * 0.21, y: h * 0.87), control: CGPoint(x: w * 0.36, y: h * 0.54))
                p.addLine(to: CGPoint(x: w * 0.23, y: h))
            }
            p.closeSubpath()
        default:
            // Classic tapered acoustic / Martin-inspired headstock
            p.move(to: CGPoint(x: w * 0.22, y: h))
            p.addLine(to: CGPoint(x: w * 0.21, y: h * 0.87))
            p.addQuadCurve(to: CGPoint(x: w * 0.09, y: h * 0.73), control: CGPoint(x: w * 0.12, y: h * 0.85))
            p.addLine(to: CGPoint(x: w * 0.14, y: h * 0.07))
            p.addQuadCurve(to: CGPoint(x: w * 0.50, y: h * 0.02), control: CGPoint(x: w * 0.31, y: h * 0.03))
            p.addQuadCurve(to: CGPoint(x: w * 0.86, y: h * 0.07), control: CGPoint(x: w * 0.69, y: h * 0.03))
            p.addLine(to: CGPoint(x: w * 0.91, y: h * 0.73))
            p.addQuadCurve(to: CGPoint(x: w * 0.79, y: h * 0.87), control: CGPoint(x: w * 0.88, y: h * 0.85))
            p.addLine(to: CGPoint(x: w * 0.78, y: h))
            p.closeSubpath()
        }
        return p
    }
}
