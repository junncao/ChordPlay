import SwiftUI
import TunerCore
import TunerUI
#if os(iOS)
import UIKit
#endif

@main
struct ChordPlayTunerApp: App {
    @StateObject private var controller: AudioTunerController
    @Environment(\.scenePhase) private var scenePhase

    private static let settingsStorageKey = "com.chordplay.tuner.settings.v1"

    init() {
        let initialSettings = Self.loadSavedSettings() ?? TunerSettings()
        _controller = StateObject(wrappedValue: AudioTunerController(settings: initialSettings))
    }

    var body: some Scene {
        WindowGroup {
            MainTunerView(controller: controller)
                .onChange(of: controller.settings) { _, updated in
                    Self.saveSettings(updated)
                }
                .onChange(of: scenePhase) { _, phase in
                    handleScenePhase(phase)
                }
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = true
            #endif
            if controller.permissionState == .granted && !controller.isRunning {
                controller.start()
            }
        case .inactive, .background:
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = false
            #endif
            controller.stop()
        @unknown default:
            break
        }
    }

    private static func loadSavedSettings() -> TunerSettings? {
        guard let data = UserDefaults.standard.data(forKey: settingsStorageKey) else { return nil }
        return try? JSONDecoder().decode(TunerSettings.self, from: data)
    }

    private static func saveSettings(_ settings: TunerSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsStorageKey)
        }
    }
}
