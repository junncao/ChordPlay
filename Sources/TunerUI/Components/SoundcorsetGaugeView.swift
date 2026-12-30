import SwiftUI
import TunerCore

/// Soundcorset × Tunable Studio Chromatic Precision Dial (Visually Audited v3.1):
/// - Tightly proportioned 140° precision arc hugging the top of the card with zero dead whitespace
/// - 12 o'clock emerald target diamond, 2¢ micro-ticks near center, glowing deviation sweep & tapered needle
/// - Giant 66pt distance-legible Note Hero tucked cleanly inside the belly of the arc
/// - Segmented LED dBFS intensity meter with live adaptive noise-floor marker
public struct SoundcorsetGaugeView: View {
    public let snapshot: TunerSnapshot
    public let accuracyMode: TunerAccuracyMode

    public init(snapshot: TunerSnapshot, accuracyMode: TunerAccuracyMode) {
        self.snapshot = snapshot
        self.accuracyMode = accuracyMode
    }

    private var cents: Double { snapshot.chromatic?.cents ?? 0 }
    private var tolerance: Double { accuracyMode.inTuneToleranceCents }
    private var isActive: Bool { snapshot.isSignalActive && snapshot.chromatic != nil }
    private var isInTune: Bool { isActive && abs(cents) <= tolerance }
    private var accentColor: Color {
        isActive ? StudioTheme.pitchColor(cents: cents, tolerance: tolerance) : StudioTheme.textMuted
    }

    public var body: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .bottom) {
                Canvas { ctx, size in
                    // Anchor arc center below bottom edge so the 140° arc fills the upper 70% cleanly!
                    let radius = min(size.width * 0.56, 178.0)
                    let center = CGPoint(x: size.width / 2.0, y: radius + 24.0)
                    let spanDeg = 124.0 // -50¢ -> 208°, 0¢ -> 270°, +50¢ -> 332°
                    let degPerCent = spanDeg / 100.0

                    // 1. Recessed precision arc track
                    var track = Path()
                    track.addArc(
                        center: center,
                        radius: radius,
                        startAngle: .degrees(270.0 - spanDeg / 2.0),
                        endAngle: .degrees(270.0 + spanDeg / 2.0),
                        clockwise: false
                    )
                    ctx.stroke(track, with: .color(Color.white.opacity(0.08)), style: StrokeStyle(lineWidth: 9, lineCap: .round))

                    // 2. Emerald in-tune target corridor cleanly flush with track
                    let tolHalfDeg = max(2.8, tolerance * degPerCent)
                    var tolArc = Path()
                    tolArc.addArc(
                        center: center,
                        radius: radius,
                        startAngle: .degrees(270.0 - tolHalfDeg),
                        endAngle: .degrees(270.0 + tolHalfDeg),
                        clockwise: false
                    )
                    ctx.stroke(
                        tolArc,
                        with: .color(StudioTheme.inTune.opacity(isInTune ? 0.92 : 0.42)),
                        style: StrokeStyle(lineWidth: 9, lineCap: .round)
                    )

                    // 3. Active glowing deviation sweep from 0¢ to current needle angle
                    let clampedCents = max(-50.0, min(50.0, isActive ? cents : 0.0))
                    if isActive && abs(clampedCents) > 0.35 {
                        let startA = Angle.degrees(min(270.0, 270.0 + clampedCents * degPerCent))
                        let endA = Angle.degrees(max(270.0, 270.0 + clampedCents * degPerCent))
                        var sweep = Path()
                        sweep.addArc(center: center, radius: radius, startAngle: startA, endAngle: endA, clockwise: false)
                        ctx.stroke(sweep, with: .color(accentColor.opacity(0.28)), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        ctx.stroke(sweep, with: .color(accentColor.opacity(0.90)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    }

                    // 4. Graduated ticks (-50..+50, 2¢ micro ticks inside ±10¢)
                    for step in stride(from: -50, through: 50, by: 2) {
                        let isZero = step == 0
                        let isMajor = step % 10 == 0
                        let isMid = step % 5 == 0
                        if !isMajor && !isMid && abs(step) > 10 { continue }

                        let deg = 270.0 + Double(step) * degPerCent
                        let rad = deg * Double.pi / 180.0
                        let innerR = radius - (isZero ? 20 : (isMajor ? 15 : 10))
                        let outerR = radius + (isZero ? 6 : 2)

                        var tick = Path()
                        tick.move(to: CGPoint(x: center.x + CGFloat(cos(rad)) * innerR, y: center.y + CGFloat(sin(rad)) * innerR))
                        tick.addLine(to: CGPoint(x: center.x + CGFloat(cos(rad)) * outerR, y: center.y + CGFloat(sin(rad)) * outerR))
                        ctx.stroke(
                            tick,
                            with: .color(isZero ? StudioTheme.inTune : Color.white.opacity(isMajor ? 0.45 : 0.16)),
                            lineWidth: isZero ? 2.2 : (isMajor ? 1.4 : 0.9)
                        )
                    }

                    // 5. Crisp 12 o'clock target chevron above 0¢
                    let apexY = center.y - radius - 11
                    var tri = Path()
                    tri.move(to: CGPoint(x: center.x, y: apexY + 6))
                    tri.addLine(to: CGPoint(x: center.x - 4.5, y: apexY))
                    tri.addLine(to: CGPoint(x: center.x + 4.5, y: apexY))
                    tri.closeSubpath()
                    ctx.fill(tri, with: .color(isInTune ? StudioTheme.inTune : StudioTheme.textMuted.opacity(0.65)))

                    // 6. Precision short luminescent indicator needle along the upper arc band
                    let needleDeg = 270.0 + clampedCents * degPerCent
                    let needleRad = needleDeg * Double.pi / 180.0
                    let tip = CGPoint(
                        x: center.x + CGFloat(cos(needleRad)) * (radius + 3),
                        y: center.y + CGFloat(sin(needleRad)) * (radius + 3)
                    )
                    let base = CGPoint(
                        x: center.x + CGFloat(cos(needleRad)) * (radius - 42),
                        y: center.y + CGFloat(sin(needleRad)) * (radius - 42)
                    )
                    var needle = Path()
                    needle.move(to: base)
                    needle.addLine(to: tip)
                    if isActive {
                        ctx.stroke(needle, with: .color(accentColor.opacity(0.32)), style: StrokeStyle(lineWidth: 7.5, lineCap: .round))
                    }
                    ctx.stroke(
                        needle,
                        with: .color(isActive ? accentColor : StudioTheme.textMuted.opacity(0.40)),
                        style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
                    )
                }
                .frame(height: 190)
                .animation(.interactiveSpring(response: 0.12, dampingFraction: 0.78), value: cents)

                // Giant Distance-Legible Note Hero nestled cleanly inside the arc
                VStack(spacing: 3) {
                    if let reading = snapshot.chromatic, isActive {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(reading.noteBaseName)
                                .font(.system(size: 66, weight: .heavy, design: .rounded))
                                .foregroundStyle(isInTune ? StudioTheme.inTune : StudioTheme.textPrimary)
                                .shadow(color: isInTune ? StudioTheme.inTune.opacity(0.38) : .clear, radius: 14)
                            if !reading.accidental.isEmpty {
                                Text(reading.accidental)
                                    .font(.system(size: 32, weight: .bold, design: .rounded))
                                    .foregroundStyle(isInTune ? StudioTheme.inTune : StudioTheme.textPrimary)
                                    .offset(y: -16)
                            }
                            Text("\(reading.octave)")
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .foregroundStyle(StudioTheme.textSecondary)
                        }
                        .frame(height: 64)

                        HStack(spacing: 8) {
                            Text(String(format: "%+.1f¢", reading.cents))
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundStyle(accentColor)
                            Text("·")
                                .foregroundStyle(StudioTheme.textMuted)
                            Text(String(format: "%.2f Hz", reading.detectedFrequencyHz))
                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                .foregroundStyle(StudioTheme.textSecondary)
                        }
                    } else {
                        Text("—")
                            .font(.system(size: 60, weight: .bold, design: .rounded))
                            .foregroundStyle(StudioTheme.textMuted.opacity(0.45))
                            .frame(height: 64)
                        Text("Play any note")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(StudioTheme.textMuted)
                    }
                }
                .padding(.bottom, 6)
            }
            .frame(height: 196)

            // Segmented LED dBFS Intensity Meter (Soundcorset signature)
            ledIntensityBar
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .studioCard(cornerRadius: 22, accentBorder: isInTune ? StudioTheme.inTune.opacity(0.50) : nil)
    }

    private var ledIntensityBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(isActive ? StudioTheme.accent : StudioTheme.textMuted)

            GeometryReader { geo in
                let segments = 24
                let normLevel = max(0.0, min(1.0, (snapshot.rmsDB + 68.0) / 62.0))
                let normFloor = max(0.0, min(1.0, (snapshot.noiseFloorDB + 68.0) / 62.0))
                let litCount = Int(round(normLevel * Double(segments)))

                ZStack(alignment: .leading) {
                    HStack(spacing: 2.5) {
                        ForEach(0..<segments, id: \.self) { i in
                            let frac = Double(i) / Double(segments)
                            let segColor: Color = frac > 0.82 ? StudioTheme.outOfTune : (frac > 0.62 ? StudioTheme.close : StudioTheme.inTune)
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(i < litCount ? segColor : Color.white.opacity(0.07))
                        }
                    }
                    .frame(height: 6)

                    // Adaptive noise floor tick
                    Rectangle()
                        .fill(Color.white.opacity(0.68))
                        .frame(width: 1.8, height: 10)
                        .offset(x: geo.size.width * CGFloat(normFloor))
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 12)

            Text(String(format: "%3.0f dB", max(-90, snapshot.rmsDB)))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(StudioTheme.textSecondary)
                .frame(width: 46, alignment: .trailing)
        }
    }
}
