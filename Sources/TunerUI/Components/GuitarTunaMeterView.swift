import SwiftUI
import TunerCore

/// Commercial-grade GuitarTuna × Fender Tune Horizon Meter:
/// - Full-width frameless precision scale with soft edge vignette & glowing vertical target beam
/// - Hero target note readout + unmistakable directional chevrons (`◀ TIGHTEN` / `LOOSEN ▶`)
/// - Smooth spring-driven glowing pitch reticle + circular lock-confirmation progress ring + shockwave pulse
public struct GuitarTunaMeterView: View {
    public let snapshot: TunerSnapshot
    public let accuracyMode: TunerAccuracyMode
    public let preset: TuningPreset

    public init(snapshot: TunerSnapshot, accuracyMode: TunerAccuracyMode, preset: TuningPreset) {
        self.snapshot = snapshot
        self.accuracyMode = accuracyMode
        self.preset = preset
    }

    private var activeCents: Double? { snapshot.stringCents }
    private var tolerance: Double { accuracyMode.inTuneToleranceCents }
    private var isActive: Bool { snapshot.isSignalActive && activeCents != nil }
    private var isLocked: Bool {
        if case .lockedInTune = snapshot.guidance { return true }
        return false
    }
    private var isInZone: Bool {
        guard let c = activeCents, isActive else { return false }
        return abs(c) <= tolerance
    }
    private var stateColor: Color {
        if isLocked { return StudioTheme.inTune }
        return isActive ? StudioTheme.pitchColor(cents: activeCents, tolerance: tolerance) : StudioTheme.textMuted
    }

    public var body: some View {
        VStack(spacing: 10) {
            // 1. Directional Hero Row: Left Chevron | Active Note + Cents | Right Chevron
            HStack(alignment: .center, spacing: 10) {
                directionCue(
                    text: "TIGHTEN",
                    symbol: "chevron.left.2",
                    active: isActive && !isInZone && (activeCents ?? 0) < 0,
                    color: stateColor
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                // Central Hero Badge (Note + Status)
                VStack(spacing: 2) {
                    if let str = snapshot.activeString {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(str.label)
                                .font(.system(size: 36, weight: .heavy, design: .rounded))
                                .foregroundStyle(isActive ? stateColor : StudioTheme.textPrimary)
                            Text("#\(str.stringNumber)")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(StudioTheme.textMuted)
                        }
                    } else {
                        Text(preset.strings.first?.label ?? "E")
                            .font(.system(size: 36, weight: .heavy, design: .rounded))
                            .foregroundStyle(StudioTheme.textMuted)
                    }

                    // Live telemetry line
                    if let cents = activeCents, let hz = snapshot.detectedFrequencyHz, isActive {
                        HStack(spacing: 6) {
                            Text(String(format: "%+.1f¢", cents))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(stateColor)
                            Text("·")
                                .foregroundStyle(StudioTheme.textMuted)
                            Text(String(format: "%.2f Hz", hz))
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(StudioTheme.textSecondary)
                        }
                    } else if let targetHz = snapshot.targetStringFrequencyHz {
                        Text(String(format: "Play string · %.1f Hz", targetHz))
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(StudioTheme.textMuted)
                    } else {
                        Text("Pluck any string")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(StudioTheme.textMuted)
                    }
                }
                .frame(minWidth: 148)

                directionCue(
                    text: "LOOSEN",
                    symbol: "chevron.right.2",
                    active: isActive && !isInZone && (activeCents ?? 0) > 0,
                    color: stateColor,
                    trailingIcon: true
                )
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 18)

            // 2. Full-Width Frameless Precision Crosshair Scale (GuitarTuna signature vertical target beam)
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let cx = w / 2.0
                let usableHalf = w * 0.43
                let clamped = max(-50.0, min(50.0, activeCents ?? 0.0))
                let reticleX = cx + CGFloat(clamped / 50.0) * usableHalf

                ZStack {
                    // Graduated Precision Horizon
                    Canvas { ctx, size in
                        let midX = size.width / 2.0
                        let midY = size.height / 2.0
                        let halfSpan = size.width * 0.43

                        // Subtle horizontal baseline
                        var baseLine = Path()
                        baseLine.move(to: CGPoint(x: 14, y: midY))
                        baseLine.addLine(to: CGPoint(x: size.width - 14, y: midY))
                        ctx.stroke(baseLine, with: .color(Color.white.opacity(0.08)), lineWidth: 1)

                        // Glowing emerald tolerance corridor
                        let tolW = max(10.0, CGFloat(tolerance / 50.0) * halfSpan * 2.0)
                        let tolRect = CGRect(x: midX - tolW / 2.0, y: 8, width: tolW, height: size.height - 16)
                        ctx.fill(
                            Path(roundedRect: tolRect, cornerRadius: 5),
                            with: .color(StudioTheme.inTune.opacity(isLocked ? 0.26 : (isInZone ? 0.18 : 0.09)))
                        )

                        // Fine graduated ticks (-50¢ to +50¢) with edge fade
                        for step in stride(from: -50, through: 50, by: 2) {
                            let norm = Double(step) / 50.0
                            let x = midX + CGFloat(norm) * halfSpan
                            let edgeFade = max(0.20, 1.0 - abs(norm) * 0.72)

                            if step == 0 {
                                // Iconic tall center target beam
                                var centerBeam = Path()
                                centerBeam.move(to: CGPoint(x: x, y: 2))
                                centerBeam.addLine(to: CGPoint(x: x, y: size.height - 2))
                                ctx.stroke(
                                    centerBeam,
                                    with: .color(StudioTheme.inTune.opacity(isInZone ? 1.0 : 0.65)),
                                    style: StrokeStyle(lineWidth: isInZone ? 2.8 : 2.0, lineCap: .round)
                                )
                            } else if step % 10 == 0 {
                                let tickH: CGFloat = 24
                                var p = Path()
                                p.move(to: CGPoint(x: x, y: midY - tickH / 2))
                                p.addLine(to: CGPoint(x: x, y: midY + tickH / 2))
                                ctx.stroke(p, with: .color(Color.white.opacity(0.32 * edgeFade)), lineWidth: 1.4)
                            } else if abs(step) <= 10 || step % 5 == 0 {
                                let tickH: CGFloat = abs(step) <= 10 ? 14 : 10
                                var p = Path()
                                p.move(to: CGPoint(x: x, y: midY - tickH / 2))
                                p.addLine(to: CGPoint(x: x, y: midY + tickH / 2))
                                ctx.stroke(p, with: .color(Color.white.opacity(0.16 * edgeFade)), lineWidth: 1.0)
                            }
                        }

                        // Connecting glowing ribbon between center target and active reticle
                        if isActive {
                            let ribbonStart = min(midX, reticleX)
                            let ribbonWidth = abs(reticleX - midX)
                            if ribbonWidth > 2 {
                                let ribbonRect = CGRect(x: ribbonStart, y: midY - 2.2, width: ribbonWidth, height: 4.4)
                                ctx.fill(Path(roundedRect: ribbonRect, cornerRadius: 2.2), with: .color(stateColor.opacity(0.42)))
                            }
                        }
                    }

                    // Flat / Sharp end markers
                    HStack {
                        Text("♭")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(StudioTheme.textMuted.opacity(0.75))
                        Spacer()
                        Text("♯")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(StudioTheme.textMuted.opacity(0.75))
                    }
                    .padding(.horizontal, 12)

                    // Center Lock Progress Halo & Shockwave
                    if isLocked {
                        Circle()
                            .stroke(StudioTheme.inTune.opacity(0.35), lineWidth: 2)
                            .frame(width: 60, height: 60)
                            .position(x: cx, y: h / 2.0)
                    }
                    if snapshot.lockProgress > 0.02 {
                        Circle()
                            .trim(from: 0, to: CGFloat(snapshot.lockProgress))
                            .stroke(StudioTheme.inTune, style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 48, height: 48)
                            .position(x: cx, y: h / 2.0)
                            .animation(.easeOut(duration: 0.07), value: snapshot.lockProgress)
                    }

                    // Active Pitch Reticle Bubble
                    if let cents = activeCents, isActive {
                        ZStack {
                            Circle()
                                .fill(stateColor.opacity(isLocked ? 0.30 : 0.20))
                                .frame(width: isLocked ? 52 : 42, height: isLocked ? 52 : 42)

                            Circle()
                                .fill(stateColor)
                                .frame(width: isLocked ? 34 : 28, height: isLocked ? 34 : 28)
                                .shadow(color: stateColor.opacity(0.75), radius: isLocked ? 14 : 9)

                            if isLocked {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundStyle(.black)
                            } else {
                                Text(reticleLabel(cents))
                                    .font(.system(size: 10, weight: .heavy, design: .rounded).monospacedDigit())
                                    .foregroundStyle(.black)
                            }
                        }
                        .position(x: reticleX, y: h / 2.0)
                        .animation(.interactiveSpring(response: 0.13, dampingFraction: 0.76), value: reticleX)
                    } else {
                        // Subtle idle target diamond on center
                        Circle()
                            .fill(StudioTheme.surfaceElevated)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(StudioTheme.inTune.opacity(0.45), lineWidth: 1.5))
                            .position(x: cx, y: h / 2.0)
                    }
                }
            }
            .frame(height: 68)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(StudioTheme.surfaceRecessed.opacity(0.85))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(
                                isLocked ? StudioTheme.inTune.opacity(0.60) : Color.white.opacity(0.06),
                                lineWidth: isLocked ? 1.4 : 1.0
                            )
                    )
            )
            .padding(.horizontal, 16)
        }
    }

    private func directionCue(
        text: String,
        symbol: String,
        active: Bool,
        color: Color,
        trailingIcon: Bool = false
    ) -> some View {
        HStack(spacing: 4) {
            if !trailingIcon {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .tracking(0.6)
            if trailingIcon {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
            }
        }
        .foregroundStyle(active ? color : StudioTheme.textMuted.opacity(0.32))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(active ? color.opacity(0.15) : Color.clear)
                .overlay(
                    Capsule()
                        .stroke(active ? color.opacity(0.40) : Color.clear, lineWidth: 1)
                )
        )
        .animation(.easeOut(duration: 0.14), value: active)
    }

    private func reticleLabel(_ c: Double) -> String {
        if accuracyMode == .pro {
            return String(format: "%+.0f", c)
        } else {
            let step = Int(round(c / 10.0))
            return step == 0 ? "0" : String(format: "%+d", step)
        }
    }
}
