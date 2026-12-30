import SwiftUI
import TunerCore

/// Full-Neck 15-Fret Interactive Position Mini-Map Scrubber (Visually Audited):
/// - Visualizes every CAGED voicing position along the entire 15-fret guitar neck
/// - Sliding viewport focus capsule synced live with the horizontal fretboard swipe
/// - Zero-scroll balanced single-row position jump pills (`Open`, `Fr 3`, `Fr 5`, `Fr 8`, `Fr 10`...)
public struct FretboardMiniMapView: View {
    public let voicings: [ChordVoicing]
    @Binding public var selectedIndex: Int

    private let totalFrets = ChordVoicingEngine.maxNeckFret

    public init(voicings: [ChordVoicing], selectedIndex: Binding<Int>) {
        self.voicings = voicings
        self._selectedIndex = selectedIndex
    }

    private var activeVoicing: ChordVoicing? {
        guard !voicings.isEmpty else { return nil }
        return voicings[max(0, min(selectedIndex, voicings.count - 1))]
    }

    public var body: some View {
        VStack(spacing: 9) {
            // 1. Visual 15-Fret Neck Overview Rail with Sliding Focus Window
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let stepW = w / CGFloat(totalFrets + 1)

                ZStack(alignment: .leading) {
                    Canvas { ctx, size in
                        let railRect = CGRect(x: 0, y: size.height * 0.28, width: size.width, height: size.height * 0.44)
                        ctx.fill(Path(roundedRect: railRect, cornerRadius: 4), with: .color(StudioTheme.woodDark))
                        ctx.stroke(Path(roundedRect: railRect, cornerRadius: 4), with: .color(Color.white.opacity(0.09)), lineWidth: 0.8)

                        // Nut marker
                        var nut = Path()
                        nut.move(to: CGPoint(x: stepW, y: railRect.minY))
                        nut.addLine(to: CGPoint(x: stepW, y: railRect.maxY))
                        ctx.stroke(nut, with: .color(StudioTheme.ivoryNut.opacity(0.80)), lineWidth: 2.0)

                        let inlays: Set<Int> = [3, 5, 7, 9, 12, 15]
                        for f in 1...totalFrets {
                            let x = CGFloat(f + 1) * stepW
                            var tick = Path()
                            tick.move(to: CGPoint(x: x, y: railRect.minY))
                            tick.addLine(to: CGPoint(x: x, y: railRect.maxY))
                            ctx.stroke(tick, with: .color(Color.white.opacity(0.10)), lineWidth: 0.7)

                            if inlays.contains(f) {
                                let cx = (CGFloat(f) + 0.5) * stepW
                                let dot = CGRect(x: cx - 1.5, y: size.height * 0.5 - 1.5, width: 3, height: 3)
                                ctx.fill(Path(ellipseIn: dot), with: .color(Color.white.opacity(0.32)))
                            }
                        }
                    }

                    // Active Voicing Focus Window Highlight
                    if let v = activeVoicing {
                        let startF = CGFloat(v.focusStartFret)
                        let endF = CGFloat(max(v.focusStartFret + 3, v.maxFret + 1))
                        let winX = startF * stepW
                        let winW = max(stepW * 3.0, min(w - winX, (endF - startF) * stepW))

                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(StudioTheme.accent.opacity(0.24))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(StudioTheme.accent, lineWidth: 1.5)
                            )
                            .frame(width: winW, height: h - 4)
                            .offset(x: winX)
                            .animation(.spring(response: 0.30, dampingFraction: 0.80), value: selectedIndex)
                    }

                    // Clickable Voicing Position Nodes along the Neck
                    ForEach(Array(voicings.enumerated()), id: \.element.id) { idx, v in
                        let centerFret = v.focusStartFret == 0
                            ? 1.5
                            : (Double(v.minFrettedFret + v.maxFret) * 0.5 + 0.5)
                        let cx = CGFloat(centerFret) * stepW
                        let isSelected = idx == selectedIndex

                        Button {
                            HapticsEngine.selection()
                            selectedIndex = idx
                        } label: {
                            Circle()
                                .fill(isSelected ? StudioTheme.accent : StudioTheme.textSecondary.opacity(0.75))
                                .frame(width: isSelected ? 10 : 7, height: isSelected ? 10 : 7)
                                .shadow(color: isSelected ? StudioTheme.accent.opacity(0.8) : .clear, radius: 5)
                                .frame(width: 24, height: h)
                        }
                        .buttonStyle(.plain)
                        .position(x: min(w - 10, max(10, cx)), y: h / 2.0)
                    }
                }
            }
            .frame(height: 22)

            // 2. Zero-Scroll Balanced Single-Row CAGED Position Pills
            HStack(spacing: 5) {
                ForEach(Array(voicings.enumerated()), id: \.element.id) { idx, v in
                    let isSelected = idx == selectedIndex
                    Button {
                        HapticsEngine.selection()
                        selectedIndex = idx
                    } label: {
                        HStack(spacing: 3) {
                            Text(v.focusStartFret == 0 ? "Open" : "F\(v.minFrettedFret)")
                                .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                                .lineLimit(1)
                            if v.barre != nil {
                                Circle()
                                    .fill(isSelected ? .black.opacity(0.55) : StudioTheme.close)
                                    .frame(width: 4, height: 4)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(isSelected ? StudioTheme.accent : StudioTheme.surfaceElevated)
                        )
                        .foregroundStyle(isSelected ? .black : StudioTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .studioCard(cornerRadius: 16)
    }
}
