import SwiftUI
import TunerCore

/// Soundcorset × Tunable Real-Time Rolling Pitch History Ribbon:
/// Visualizes pluck pitch-drop, vibrato, and long-tone sustain stability over an 8-second window
/// with translucent area fill toward 0¢ and emerald tolerance corridor.
public struct PitchHistoryChartView: View {
    public let samples: [PitchHistorySample]
    public let toleranceCents: Double

    public init(samples: [PitchHistorySample], toleranceCents: Double) {
        self.samples = samples
        self.toleranceCents = toleranceCents
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("PITCH TIMELINE")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(StudioTheme.textSecondary)
                Spacer()
                Text("±50¢ · 8s")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(StudioTheme.textMuted)
            }

            ZStack {
                Canvas { ctx, size in
                    let midY = size.height / 2.0
                    let usableHalfH = (size.height / 2.0) - 8.0

                    // 1. Emerald in-tune target corridor
                    let tolH = max(5.0, CGFloat(toleranceCents / 50.0) * usableHalfH * 2.0)
                    let tolRect = CGRect(x: 0, y: midY - tolH / 2.0, width: size.width, height: tolH)
                    ctx.fill(Path(tolRect), with: .color(StudioTheme.inTune.opacity(0.14)))

                    // 2. Reference grid lines (+25¢, 0¢, -25¢)
                    for ref in [-25.0, 0.0, 25.0] {
                        let y = midY - CGFloat(ref / 50.0) * usableHalfH
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: y))
                        line.addLine(to: CGPoint(x: size.width, y: y))
                        ctx.stroke(
                            line,
                            with: .color(ref == 0 ? StudioTheme.inTune.opacity(0.55) : Color.white.opacity(0.08)),
                            style: StrokeStyle(lineWidth: ref == 0 ? 1.2 : 0.9, dash: ref == 0 ? [] : [3, 4])
                        )
                    }

                    guard let latestT = samples.last?.timestamp else { return }
                    let windowSeconds: TimeInterval = 8.0
                    let startT = latestT - windowSeconds

                    // 3. Draw glowing trajectory + subtle vertical ribbon fill toward 0¢
                    var prevPoint: CGPoint?
                    var prevNote: Int?

                    for sample in samples {
                        guard let c = sample.cents else {
                            prevPoint = nil
                            prevNote = nil
                            continue
                        }
                        let xFrac = (sample.timestamp - startT) / windowSeconds
                        guard xFrac >= 0 && xFrac <= 1.0 else { continue }
                        let x = CGFloat(xFrac) * size.width
                        let clampedC = max(-50.0, min(50.0, c))
                        let y = midY - CGFloat(clampedC / 50.0) * usableHalfH
                        let pt = CGPoint(x: x, y: y)

                        if let p = prevPoint, prevNote == sample.midiNote {
                            let segColor = StudioTheme.pitchColor(cents: c, tolerance: toleranceCents)

                            // Translucent ribbon fill back to 0¢ baseline (Tunable aesthetic)
                            var area = Path()
                            area.move(to: CGPoint(x: p.x, y: midY))
                            area.addLine(to: p)
                            area.addLine(to: pt)
                            area.addLine(to: CGPoint(x: pt.x, y: midY))
                            area.closeSubpath()
                            ctx.fill(area, with: .color(segColor.opacity(0.14)))

                            // Crisp curve stroke
                            var seg = Path()
                            seg.move(to: p)
                            seg.addLine(to: pt)
                            ctx.stroke(seg, with: .color(segColor), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
                        }
                        prevPoint = pt
                        prevNote = sample.midiNote
                    }

                    // 4. Pulsing leading cursor dot
                    if let last = samples.last, let c = last.cents {
                        let clampedC = max(-50.0, min(50.0, c))
                        let y = midY - CGFloat(clampedC / 50.0) * usableHalfH
                        let dotColor = StudioTheme.pitchColor(cents: c, tolerance: toleranceCents)
                        let halo = CGRect(x: size.width - 11, y: y - 7, width: 14, height: 14)
                        ctx.fill(Path(ellipseIn: halo), with: .color(dotColor.opacity(0.28)))
                        let dot = CGRect(x: size.width - 7.5, y: y - 3.5, width: 7, height: 7)
                        ctx.fill(Path(ellipseIn: dot), with: .color(dotColor))
                    }
                }

                // Subtle left fade-out edge for infinite ribbon feel
                HStack {
                    LinearGradient(
                        colors: [StudioTheme.surfaceRecessed, Color.clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 24)
                    Spacer()
                }
                .allowsHitTesting(false)

                // Compact scale labels on left with subtle backing pill so curves never obscure them
                VStack(alignment: .leading) {
                    Text("+25")
                    Spacer()
                    Text("0¢")
                        .foregroundStyle(StudioTheme.inTune.opacity(0.9))
                    Spacer()
                    Text("-25")
                }
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .foregroundStyle(StudioTheme.textMuted.opacity(0.85))
                .padding(.vertical, 6)
                .padding(.horizontal, 6)
                .background(
                    LinearGradient(
                        colors: [StudioTheme.surfaceRecessed.opacity(0.95), StudioTheme.surfaceRecessed.opacity(0.0)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)
            }
            .frame(minHeight: 120, maxHeight: .infinity)
            .background(StudioTheme.surfaceRecessed)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .studioCard(cornerRadius: 18)
    }
}
