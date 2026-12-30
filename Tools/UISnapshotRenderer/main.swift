import Foundation
import SwiftUI
import AppKit
import TunerCore
import TunerUI

@MainActor
func renderView<V: View>(_ view: V, to url: URL, width: CGFloat = 393, height: CGFloat = 852) {
    let framed = view
        .frame(width: width, height: height)
        .background(StudioTheme.background)
        .environment(\.colorScheme, .dark)

    let renderer = ImageRenderer(content: framed)
    renderer.scale = 2.0
    guard let cgImage = renderer.cgImage else {
        fputs("Failed to render \(url.lastPathComponent)\n", stderr)
        exit(1)
    }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode PNG for \(url.lastPathComponent)\n", stderr)
        exit(1)
    }
    try! data.write(to: url)
    print("Rendered \(url.path) (\(cgImage.width)x\(cgImage.height))")
}

func makeRealisticHistory(latestTimestamp: TimeInterval) -> [PitchHistorySample] {
    var samples: [PitchHistorySample] = []
    let count = 180
    for i in 0..<count {
        let frac = Double(i) / Double(count - 1)
        let t = latestTimestamp - 8.0 * (1.0 - frac)
        // Simulate 2 plucked notes with a clean silence gap in between, showing realistic pluck pitch-drop & stabilization!
        if frac < 0.36 {
            let local = frac / 0.36
            let c = 18.0 * exp(-local * 4.5) - 6.0 + 1.8 * sin(local * 14.0)
            samples.append(PitchHistorySample(id: UInt64(i + 1), timestamp: t, cents: c, midiNote: 40, rmsDB: -18, isInTune: abs(c) <= 2.0))
        } else if frac < 0.45 {
            samples.append(PitchHistorySample(id: UInt64(i + 1), timestamp: t, cents: nil, midiNote: nil, rmsDB: -60, isInTune: false))
        } else {
            let local = (frac - 0.45) / 0.55
            // Pluck starts +14 cents sharp, settles smoothly right into the green zone (~ -1.2¢) with tiny natural vibrato
            let c = 15.0 * exp(-local * 5.2) - 1.1 + 0.9 * sin(local * 18.0) * (1.0 - local * 0.5)
            samples.append(PitchHistorySample(id: UInt64(i + 1), timestamp: t, cents: c, midiNote: 45, rmsDB: -16, isInTune: abs(c) <= 2.0))
        }
    }
    return samples
}

@MainActor
@main
struct SnapshotMain {
    static func main() {
        // Initialize NSApplication offscreen so AppKit/SwiftUI font & image rendering works cleanly
        _ = NSApplication.shared

        let outDirPath = CommandLine.arguments.count > 1
            ? CommandLine.arguments[1]
            : "/tmp/chordplay_screenshots"
        let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
        try! FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let std = InstrumentPresets.guitarStandard
        let e2 = std.strings[0]
        let a2 = std.strings[1]
        let d3 = std.strings[2]
        let g3 = std.strings[3]
        let b3 = std.strings[4]
        let e4 = std.strings[5]

        // 1. GuitarTuna 3+3 Active Flat (-16.4¢ on Low E2, 2 strings already tuned)
        do {
            var s = TunerSettings()
            s.displayMode = .headstock
            s.accuracyMode = .pro
            let reading = ChromaticReading.from(frequencyHz: 81.63)
            let snap = TunerSnapshot(
                isSignalActive: true,
                rmsDB: -15.4,
                noiseFloorDB: -58.0,
                detectedFrequencyHz: 81.63,
                clarity: 0.97,
                inharmonicityB: 0.00019,
                strobePhase: 0.32,
                chromatic: reading,
                activeString: e2,
                targetStringFrequencyHz: 82.41,
                stringCents: -16.4,
                guidance: .tooLow(cents: -16.4),
                lockProgress: 0,
                tunedStringIDs: [d3.id, g3.id],
                lockEventNonce: 2,
                pitchHistory: []
            )
            let ctrl = AudioTunerController.preview(settings: s, snapshot: snap)
            renderView(MainTunerView(controller: ctrl), to: outDir.appendingPathComponent("01_guitar_flat.png"))
        }

        // 2. GuitarTuna 3+3 Locked In Tune (A2 = 110.00 Hz, 5/6 strings green, emerald stage glow!)
        do {
            var s = TunerSettings()
            s.displayMode = .headstock
            s.accuracyMode = .pro
            let reading = ChromaticReading.from(frequencyHz: 110.01)
            let snap = TunerSnapshot(
                isSignalActive: true,
                rmsDB: -14.2,
                noiseFloorDB: -60.0,
                detectedFrequencyHz: 110.01,
                clarity: 0.99,
                inharmonicityB: 0.00021,
                strobePhase: 0.50,
                chromatic: reading,
                activeString: a2,
                targetStringFrequencyHz: 110.00,
                stringCents: 0.2,
                guidance: .lockedInTune,
                lockProgress: 1.0,
                tunedStringIDs: [e2.id, a2.id, d3.id, g3.id, b3.id],
                lockEventNonce: 5,
                pitchHistory: []
            )
            let ctrl = AudioTunerController.preview(settings: s, snapshot: snap)
            renderView(MainTunerView(controller: ctrl), to: outDir.appendingPathComponent("02_guitar_locked.png"))
        }

        // 3. Fender Strat 6-in-Line Headstock — All 6 Strings Tuned Celebration!
        do {
            var s = TunerSettings()
            s.displayMode = .headstock
            s.preferSixInLineForGuitar = true
            let reading = ChromaticReading.from(frequencyHz: 329.63)
            let snap = TunerSnapshot(
                isSignalActive: true,
                rmsDB: -17.0,
                noiseFloorDB: -60.0,
                detectedFrequencyHz: 329.63,
                clarity: 0.99,
                inharmonicityB: 0.00018,
                strobePhase: 0.25,
                chromatic: reading,
                activeString: e4,
                targetStringFrequencyHz: 329.63,
                stringCents: 0.0,
                guidance: .lockedInTune,
                lockProgress: 1.0,
                tunedStringIDs: Set(std.strings.map { $0.id }),
                lockEventNonce: 6,
                pitchHistory: []
            )
            let ctrl = AudioTunerController.preview(settings: s, snapshot: snap)
            renderView(MainTunerView(controller: ctrl), to: outDir.appendingPathComponent("03_guitar_6inline.png"))
        }

        // 4. Soundcorset × Peterson Chromatic + Strobe + Pitch History Ribbon (A2 In-Tune)
        do {
            var s = TunerSettings()
            s.displayMode = .chromatic
            s.accuracyMode = .pro
            s.showStrobeBand = true
            let reading = ChromaticReading.from(frequencyHz: 109.93)
            let snap = TunerSnapshot(
                isSignalActive: true,
                rmsDB: -16.0,
                noiseFloorDB: -54.0,
                detectedFrequencyHz: 109.93,
                clarity: 0.98,
                inharmonicityB: 0.00021,
                strobePhase: 0.42,
                chromatic: reading,
                activeString: a2,
                targetStringFrequencyHz: 110.00,
                stringCents: -1.1,
                guidance: .lockedInTune,
                lockProgress: 1.0,
                tunedStringIDs: [],
                lockEventNonce: 0,
                pitchHistory: makeRealisticHistory(latestTimestamp: 100.0)
            )
            let ctrl = AudioTunerController.preview(settings: s, snapshot: snap)
            renderView(MainTunerView(controller: ctrl), to: outDir.appendingPathComponent("04_chromatic_soundcorset.png"))
        }

        // 5. Soundcorset Pitch Fork Active Resonator Stage
        do {
            var s = TunerSettings()
            s.displayMode = .pitchFork
            let ctrl = AudioTunerController.preview(settings: s, snapshot: .idle, isRunning: true, isPitchForkPlaying: true)
            renderView(MainTunerView(controller: ctrl), to: outDir.appendingPathComponent("05_pitch_fork.png"))
        }

        // 6. Chords Fretboard Map: C Major — Pos 1 Open (Frets 0-4, Finger Numbers + Ghost Map)
        do {
            var s = TunerSettings()
            s.displayMode = .chords
            let ctrl = AudioTunerController.preview(settings: s, snapshot: .idle, isRunning: true)
            renderView(
                MainTunerView(controller: ctrl, initialChordRoot: .c, initialChordQuality: .major, initialChordVoicingIndex: 0, initialChordLabelMode: .fingers),
                to: outDir.appendingPathComponent("06_chords_c_open.png")
            )
        }

        // 7. Chords Fretboard Map: C Major — Swiped Left to Pos 4 (E-Shape Barre, Frets 8-10)
        do {
            var s = TunerSettings()
            s.displayMode = .chords
            let ctrl = AudioTunerController.preview(settings: s, snapshot: .idle, isRunning: true)
            renderView(
                MainTunerView(controller: ctrl, initialChordRoot: .c, initialChordQuality: .major, initialChordVoicingIndex: 3, initialChordLabelMode: .fingers),
                to: outDir.appendingPathComponent("07_chords_c_barre_pos4.png")
            )
        }

        // 8. Chords Fretboard Map: F Major — Pos 1 (1st-Fret Full Barre, Notes Mode)
        do {
            var s = TunerSettings()
            s.displayMode = .chords
            let ctrl = AudioTunerController.preview(settings: s, snapshot: .idle, isRunning: true)
            renderView(
                MainTunerView(controller: ctrl, initialChordRoot: .f, initialChordQuality: .major, initialChordVoicingIndex: 0, initialChordLabelMode: .notes),
                to: outDir.appendingPathComponent("08_chords_f_barre_notes.png")
            )
        }

        // 9. Chords Fretboard Map: Am7 — Pos 2 (5th-Fret Em7 Barre, Intervals Mode)
        do {
            var s = TunerSettings()
            s.displayMode = .chords
            let ctrl = AudioTunerController.preview(settings: s, snapshot: .idle, isRunning: true)
            renderView(
                MainTunerView(controller: ctrl, initialChordRoot: .a, initialChordQuality: .minor7, initialChordVoicingIndex: 1, initialChordLabelMode: .intervals),
                to: outDir.appendingPathComponent("09_chords_am7_intervals.png")
            )
        }

        // 10. Chords + Smart Capo: Eb Major with Capo 1 → Play D Shape (Metallic Capo Clamp on Fret 1)
        do {
            var s = TunerSettings()
            s.displayMode = .chords
            let ctrl = AudioTunerController.preview(settings: s, snapshot: .idle, isRunning: true)
            renderView(
                MainTunerView(
                    controller: ctrl,
                    initialChordSubMode: .library,
                    initialChordRoot: .eFlat,
                    initialChordQuality: .major,
                    initialChordVoicingIndex: 0,
                    initialChordLabelMode: .fingers,
                    initialChordCapoFret: 1
                ),
                to: outDir.appendingPathComponent("10_chords_capo.png")
            )
        }

        // 11. Reverse Chord Analyzer: Tap-Any-Fret Decoding C/G (332010) + Enharmonic Aliases
        do {
            var s = TunerSettings()
            s.displayMode = .chords
            let ctrl = AudioTunerController.preview(settings: s, snapshot: .idle, isRunning: true)
            renderView(
                MainTunerView(
                    controller: ctrl,
                    initialChordSubMode: .reverse,
                    initialChordRoot: .c,
                    initialChordQuality: .major
                ),
                to: outDir.appendingPathComponent("11_chords_reverse.png")
            )
        }

        // 12. Dual-Layer Scale + Chord-Tone Map: A Minor Pentatonic Box 1 + Am7 Target Tones
        do {
            var s = TunerSettings()
            s.displayMode = .chords
            let ctrl = AudioTunerController.preview(settings: s, snapshot: .idle, isRunning: true)
            renderView(
                MainTunerView(
                    controller: ctrl,
                    initialChordSubMode: .scales,
                    initialChordRoot: .a,
                    initialChordQuality: .minor
                ),
                to: outDir.appendingPathComponent("12_chords_scales.png")
            )
        }

        // 13. Rhythm Studio: Active 100 BPM Rock Groove + Pop Anthem 4-Bar Looper + Speed Trainer
        do {
            var s = TunerSettings()
            s.displayMode = .rhythm
            var rCfg = RhythmAudioEngine.Configuration()
            rCfg.bpm = 100
            rCfg.groove = .rock
            rCfg.timeSignature = .fourFour
            rCfg.subdivision = .eighth
            rCfg.enableChordLooper = true
            rCfg.speedTrainerEnabled = true
            rCfg.speedStepBPM = 5
            rCfg.speedBarsPerStep = 4
            rCfg.speedTargetBPM = 130
            let rSnap = RhythmSnapshot(
                isPlaying: true,
                bpm: 100,
                currentBeat: 0,
                currentBar: 0,
                activeProgressionIndex: 0,
                beatsPerBar: 4,
                pulseNonce: 1
            )
            let ctrl = AudioTunerController.preview(
                settings: s,
                snapshot: .idle,
                isRunning: true,
                rhythmSnapshot: rSnap,
                rhythmConfig: rCfg
            )
            renderView(
                MainTunerView(controller: ctrl),
                to: outDir.appendingPathComponent("13_rhythm_studio.png")
            )
        }
    }
}
