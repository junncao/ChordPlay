import SwiftUI
import TunerCore
import TunerUI
#if os(iOS)
import UIKit
#endif

@main
struct ChordPlayTunerApp: App {
    @StateObject private var controller = AudioTunerController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainTunerView(controller: controller)
                .onChange(of: scenePhase) { _, phase in
                    handleScenePhase(phase)
                }
                .onChange(of: controller.settings.keepScreenAwake) { _, keepAwake in
                    #if os(iOS)
                    if scenePhase == .active {
                        UIApplication.shared.isIdleTimerDisabled = keepAwake
                    }
                    #endif
                }
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = controller.settings.keepScreenAwake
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
}
