import SwiftUI
import TunerCore
import TunerUI

/// Live macOS Desktop Preview Runner so you can test ChordPlayTuner directly on your Mac
/// with your real microphone and acoustic/electric guitar!
@main
struct ChordPlayPreviewApp: App {
    @StateObject private var controller = AudioTunerController()

    var body: some Scene {
        WindowGroup("ChordPlayTuner — Live Preview") {
            MainTunerView(controller: controller)
                .frame(minWidth: 390, idealWidth: 410, minHeight: 740, idealHeight: 820)
        }
    }
}
