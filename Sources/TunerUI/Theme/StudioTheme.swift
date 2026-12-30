import SwiftUI
import TunerCore

/// Commercial-grade OLED Studio Design System inspired by Fender Tune, GuitarTuna, Tunable & Peterson.
public enum StudioTheme {
    // MARK: - Core OLED Surfaces
    public static let background = Color(red: 0.027, green: 0.033, blue: 0.051)       // #07080D Pure Studio Black
    public static let surface = Color(red: 0.067, green: 0.080, blue: 0.114)          // #11141D Anodized Chassis
    public static let surfaceElevated = Color(red: 0.102, green: 0.122, blue: 0.169)  // #1A1F2B Elevated Control
    public static let surfaceRecessed = Color(red: 0.043, green: 0.051, blue: 0.075)  // #0B0D13 Optical Well
    public static let border = Color.white.opacity(0.08)
    public static let borderHighlight = Color.white.opacity(0.16)

    // MARK: - Typography Ink
    public static let textPrimary = Color(red: 0.96, green: 0.97, blue: 0.99)
    public static let textSecondary = Color(red: 0.60, green: 0.66, blue: 0.76)
    public static let textMuted = Color(red: 0.38, green: 0.43, blue: 0.53)

    // MARK: - Semantic Acoustic Colors (Color-blind friendly paired with directional cues)
    public static let inTune = Color(red: 0.11, green: 0.90, blue: 0.53)              // #1CE687 Vivid Emerald
    public static let close = Color(red: 0.98, green: 0.68, blue: 0.18)               // #FAAD2E Warm Amber
    public static let flatColor = Color(red: 0.99, green: 0.36, blue: 0.40)           // #FC5C66 Crisp Coral
    public static let sharpColor = Color(red: 0.99, green: 0.44, blue: 0.28)          // #FD7047 Warm Vermilion
    public static let outOfTune = Color(red: 0.99, green: 0.34, blue: 0.38)           // #FC5761
    public static let accent = Color(red: 0.24, green: 0.76, blue: 0.98)              // #3DC2FA Studio Cyan

    // MARK: - Sculpted Guitar Headstock Palette (Rosewood / Mahogany / Chrome)
    public static let woodDark = Color(red: 0.11, green: 0.075, blue: 0.058)
    public static let woodMid = Color(red: 0.19, green: 0.125, blue: 0.092)
    public static let woodHighlight = Color(red: 0.28, green: 0.185, blue: 0.130)
    public static let chromeLight = Color(red: 0.86, green: 0.89, blue: 0.93)
    public static let chromeMid = Color(red: 0.54, green: 0.58, blue: 0.65)
    public static let chromeDark = Color(red: 0.24, green: 0.27, blue: 0.33)
    public static let ivoryNut = Color(red: 0.92, green: 0.89, blue: 0.82)

    /// Directional semantic color for pitch deviation.
    public static func pitchColor(cents: Double?, tolerance: Double) -> Color {
        guard let c = cents else { return textMuted }
        let absC = abs(c)
        if absC <= tolerance {
            return inTune
        } else if absC <= 14.0 {
            return close
        } else {
            return c < 0 ? flatColor : sharpColor
        }
    }

    /// Top-specular hardware card border gradient (anodized studio gear aesthetic).
    public static var hardwareStroke: LinearGradient {
        LinearGradient(
            colors: [Color.white.opacity(0.15), Color.white.opacity(0.04), Color.white.opacity(0.02)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Peripheral-vision stage ambient glow color (Tunable / Fender Tune inspired).
    public static func ambientGlowColor(cents: Double?, tolerance: Double, isActive: Bool, isLocked: Bool) -> Color {
        guard isActive else { return accent.opacity(0.08) }
        if isLocked { return inTune.opacity(0.32) }
        guard let c = cents else { return accent.opacity(0.08) }
        if abs(c) <= tolerance { return inTune.opacity(0.24) }
        if abs(c) <= 14.0 { return close.opacity(0.14) }
        return (c < 0 ? flatColor : sharpColor).opacity(0.14)
    }
}

/// Reusable studio hardware panel modifier with anodized top specular rim.
public struct StudioCardModifier: ViewModifier {
    public var cornerRadius: CGFloat
    public var accentBorder: Color?

    public func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(StudioTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(
                                accentBorder.map { AnyShapeStyle($0) } ?? AnyShapeStyle(StudioTheme.hardwareStroke),
                                lineWidth: accentBorder != nil ? 1.25 : 1.0
                            )
                    )
            )
    }
}

public extension View {
    func studioCard(cornerRadius: CGFloat = 18, accentBorder: Color? = nil) -> some View {
        modifier(StudioCardModifier(cornerRadius: cornerRadius, accentBorder: accentBorder))
    }
}
