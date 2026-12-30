import Foundation
#if os(iOS)
import UIKit
#endif

/// Centralized iOS tactile feedback engine matching Fender Tune & GuitarTuna ergonomics.
@MainActor
public enum HapticsEngine {
    public static func selection() {
        #if os(iOS)
        let gen = UISelectionFeedbackGenerator()
        gen.prepare()
        gen.selectionChanged()
        #endif
    }

    public static func pegTap() {
        #if os(iOS)
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.prepare()
        gen.impactOccurred(intensity: 0.75)
        #endif
    }

    public static func enterInTuneZone() {
        #if os(iOS)
        let gen = UIImpactFeedbackGenerator(style: .soft)
        gen.prepare()
        gen.impactOccurred(intensity: 0.55)
        #endif
    }

    public static func lockSuccess() {
        #if os(iOS)
        let gen = UINotificationFeedbackGenerator()
        gen.prepare()
        gen.notificationOccurred(.success)
        #endif
    }
}
