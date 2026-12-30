import SwiftUI
import TunerCore

/// Peterson iStroboSoft-inspired Optical Dual-Track Digital Strobe Band.
/// Features phosphor-glow segments, subtle curved-drum side vignette, and live Fletcher stiffness `B`.
public struct StrobeBandView: View {
    public let snapshot: TunerSnapshot
    public let toleranceCents: Double

    public init(snapshot: TunerSnapshot, toleranceCents: Double) {
        self.snapshot = snapshot
        self.toleranceCents = toleranceCents
    }

    private var activeCents: Double? { snapshot.chromatic?.cents }
    private var isInTune: Bool {
        guard let c = activeCents, snapshot.isSignalActive else { return false }
        return abs(c) <= toleranceCents
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(isInTune ? StudioTheme.inTune : (snapshot.isSignalActive ? StudioTheme.accent : StudioTheme.textMuted))
                        .frame(width: 6, height: 6)
                    Text("STROBE ±0.1¢")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(isInTune ? StudioTheme.inTune : StudioTheme.textSecondary)
                }

                Spacer()

                if snapshot.isSignalActive && snapshot.inharmonicityB > 1e-6 {
                    Text(String(format: "B %.1f×10⁻⁴", snapshot.inharmonicityB * 1e4))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(StudioTheme.accent)
                } else {
                    Text(statusText)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(isInTune ? StudioTheme.inTune : StudioTheme.textMuted)
                }
            }

            ZStack {
                Canvas { ctx, size in
                    let activeColor = snapshot.isSignalActive
                        ? StudioTheme.pitchColor(cents: activeCents, tolerance: toleranceCents)
                        : StudioTheme.textMuted.opacity(0.24)

                    // Top track: Fundamental 8-cell optical drum
                    drawStrobeRow(
                        ctx: &ctx,
                        size: size,
                        y: 3,
                        height: (size.height - 8) * 0.56,
                        cellCount: 8,
                        phase: snapshot.strobePhase,
                        color: activeColor
                    )

                    // Bottom track: 2x Harmonic fine vernier 16-cell drum
                    drawStrobeRow(
                        ctx: &ctx,
                        size: size,
                        y: (size.height - 8) * 0.56 + 5,
                        height: (size.height - 8) * 0.44,
                        cellCount: 16,
                        phase: (snapshot.strobePhase * 2.0).truncatingRemainder(dividingBy: 1.0),
                        color: activeColor.opacity(0.70)
                    )

                    // Center optical hairline
                    var centerLine = Path()
                    centerLine.move(to: CGPoint(x: size.width / 2.0, y: 0))
                    centerLine.addLine(to: CGPoint(x: size.width / 2.0, y: size.height))
                    ctx.stroke(centerLine, with: .color(Color.white.opacity(0.55)), lineWidth: 1.2)
                }

                // Curved optical drum side vignette
                LinearGradient(
                    colors: [
                        StudioTheme.surfaceRecessed.opacity(0.92),
                        Color.clear,
                        Color.clear,
                        StudioTheme.surfaceRecessed.opacity(0.92)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .allowsHitTesting(false)
            }
            .frame(height: 36)
            .background(StudioTheme.surfaceRecessed)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(isInTune ? StudioTheme.inTune.opacity(0.55) : Color.white.opacity(0.06), lineWidth: 1)
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .studioCard(cornerRadius: 16, accentBorder: isInTune ? StudioTheme.inTune.opacity(0.40) : nil)
    }

    private var statusText: String {
        guard snapshot.isSignalActive, let c = activeCents else { return "STANDBY" }
        if isInTune { return "LOCKED" }
        return c < 0 ? "◀ DRIFT FLAT" : "DRIFT SHARP ▶"
    }

    private func drawStrobeRow(
        ctx: inout GraphicsContext,
        size: CGSize,
        y: CGFloat,
        height: CGFloat,
        cellCount: Int,
        phase: Double,
        color: Color
    ) {
        let cellW = size.width / CGFloat(cellCount)
        let blockW = cellW * 0.50
        let shift = CGFloat(phase) * cellW

        for i in -1...(cellCount + 1) {
            let x = CGFloat(i) * cellW + shift
            let rect = CGRect(x: x, y: y, width: blockW, height: height)
            if rect.maxX >= 0 && rect.minX <= size.width {
                ctx.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(color))
            }
        }
    }
}
