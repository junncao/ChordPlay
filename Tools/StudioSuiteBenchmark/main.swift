import Foundation
import TunerCore

var failures: [String] = []
func check(_ cond: Bool, _ msg: String) {
    if !cond {
        failures.append(msg)
        print("  [FAIL] \(msg)")
    }
}

print("==========================================================================")
print("  ChordPlay Studio Practice Suite Verification (Reverse / Capo / Scales / Rhythm)")
print("==========================================================================\n")

let std = InstrumentPresets.guitarStandard

// -------------------------------------------------------------------------
// 1. Reverse Chord Analyzer (Exact Chords + Slash Inversions + Enharmonic Aliases)
// -------------------------------------------------------------------------
do {
    let cases: [(name: String, frets: [Int?], expectedTopSymbol: String)] = [
        ("Open C",          [nil, 3, 2, 0, 1, 0], "C"),
        ("Open G",          [3, 2, 0, 0, 0, 3],   "G"),
        ("Open D",          [nil, nil, 0, 2, 3, 2], "D"),
        ("Open Am",         [nil, 0, 2, 2, 1, 0], "Am"),
        ("F Barre",         [1, 3, 3, 2, 1, 1],   "F"),
        ("C/G Slash",       [3, 3, 2, 0, 1, 0],   "C/G"),
        ("D/F# Slash",      [2, 0, 0, 2, 3, 2],   "D/F#"),
        ("Am7 Open",        [nil, 0, 2, 0, 1, 0], "Am7"),
        ("Cadd9 Open",      [nil, 3, 2, 0, 3, 3], "Cadd9"),
        ("Fmaj7 Open",      [nil, nil, 3, 2, 1, 0], "Fmaj7"),
        ("E5 Power",        [0, 2, 2, nil, nil, nil], "E5"),
        ("Bm7b5",           [nil, 2, 3, 2, 3, nil], "Bm7b5")
    ]
    var passed = 0
    for c in cases {
        let matches = ReverseChordAnalyzer.analyze(frets: c.frets, preset: std)
        let top = matches.first?.displaySymbol ?? "NONE"
        let ok = top == c.expectedTopSymbol
        if ok { passed += 1 }
        else { failures.append("Reverse '\(c.name)': expected '\(c.expectedTopSymbol)', got '\(top)' (all: \(matches.map(\.displaySymbol)))") }
    }
    // Verify enharmonic alias: Am7 (A C E G) should also surface C6/A!
    let am7Matches = ReverseChordAnalyzer.analyze(frets: [nil, 0, 2, 0, 1, 0], preset: std)
    let hasC6Alias = am7Matches.contains { $0.chord == ChordDefinition(root: .c, quality: .sixth) }
    check(hasC6Alias, "Am7 should also identify enharmonic C6/A alias")
    print("[1] Reverse Chord Analyzer: \(passed)/\(cases.count) exact #1 matches + Am7/C6 alias=\(hasC6Alias ? "PASS" : "FAIL")")
}

// -------------------------------------------------------------------------
// 2. Smart Capo Transposer Verification
// -------------------------------------------------------------------------
do {
    // Sounding Eb Major + Capo 1 -> Play D Major shape; Capo 3 -> Play C Major shape!
    let ebMaj = ChordDefinition(root: .eFlat, quality: .major)
    let shape1 = ReverseChordAnalyzer.shapeChord(forSounding: ebMaj, capoFret: 1)
    let shape3 = ReverseChordAnalyzer.shapeChord(forSounding: ebMaj, capoFret: 3)
    let suggestion = ReverseChordAnalyzer.suggestedEasyCapo(forSounding: ebMaj, preset: std)

    check(shape1.symbol == "D", "Eb + Capo 1 should be D shape (got \(shape1.symbol))")
    check(shape3.symbol == "C", "Eb + Capo 3 should be C shape (got \(shape3.symbol))")
    check(suggestion?.capoFret == 1 && suggestion?.shapeChord.symbol == "D", "Smart Capo for Eb should suggest Capo 1 -> D")
    print("[2] Smart Capo Transposer: Eb+Capo1=\(shape1.symbol), Eb+Capo3=\(shape3.symbol), SmartSuggest=Capo \(suggestion?.capoFret ?? -1)->\(suggestion?.shapeChord.symbol ?? "nil")")
}

// -------------------------------------------------------------------------
// 3. Scale Fretboard & Dual-Layer Chord Target Map (10 Scales x 12 Roots x 5 Boxes)
// -------------------------------------------------------------------------
do {
    var totalBoxes = 0
    var wrongNotes = 0
    for root in PitchClass.allCases {
        for scale in ScaleType.allCases {
            let overlay = ChordDefinition(root: root, quality: scale.defaultOverlayChordQuality)
            let boxes = ScaleFretboardEngine.boxPositions(root: root, scale: scale, overlayChord: overlay, preset: std)
            check(boxes.count == 5, "\(root.displayName) \(scale.shortLabel) must have 5 boxes")
            let validSet = Set(scale.intervals)
            for box in boxes {
                totalBoxes += 1
                if box.notes.isEmpty { failures.append("Empty scale box \(root.displayName) \(scale.shortLabel) box \(box.boxNumber)") }
                for n in box.notes {
                    if !validSet.contains(n.pitchClass.intervalFrom(root)) {
                        wrongNotes += 1
                    }
                }
            }
        }
    }
    check(wrongNotes == 0, "Scale notes contained invalid degrees")
    print("[3] Scale Fretboard Engine (12 roots × 10 scales × 5 boxes): \(totalBoxes) boxes verified, wrongNotes=\(wrongNotes)")
}

// -------------------------------------------------------------------------
// 4. Sample-Accurate Rhythm, 6 Drum Grooves, Speed Trainer & Downbeat Sync
// -------------------------------------------------------------------------
do {
    let sr = 48_000.0
    let engine = RhythmAudioEngine(sampleRate: sr)

    // Test exact sample-accurate timing at 120 BPM (exactly 24,000 samples per beat!)
    var cfg = RhythmAudioEngine.Configuration()
    cfg.bpm = 120.0
    cfg.groove = .metronome
    cfg.subdivision = .quarter
    cfg.timeSignature = .fourFour
    cfg.speedTrainerEnabled = true
    cfg.speedStepBPM = 10.0
    cfg.speedBarsPerStep = 2
    cfg.speedTargetBPM = 140.0
    engine.updateConfiguration(cfg)

    final class EventBox: @unchecked Sendable {
        var beatEvents: [RhythmAudioEngine.BeatEvent] = []
        var downbeatStrums: [Int] = []
    }
    let box = EventBox()
    engine.onBeatEvent = { ev in box.beatEvents.append(ev) }
    engine.onDownbeatChordStrum = { idx in box.downbeatStrums.append(idx) }
    engine.start()

    // Render 5 seconds in 512-sample CoreAudio blocks
    let totalSamples = Int(sr * 5.0)
    var buf = [Float](repeating: 0, count: 512)
    var maxPeak: Float = 0
    var hasNaN = false
    for _ in stride(from: 0, to: totalSamples, by: 512) {
        for j in 0..<512 { buf[j] = 0 }
        buf.withUnsafeMutableBufferPointer { engine.renderAdditive(into: $0.baseAddress!, frameCount: 512) }
        for s in buf {
            if s.isNaN || s.isInfinite { hasNaN = true }
            let a = abs(s)
            if a > maxPeak { maxPeak = a }
        }
    }

    // After 2 bars (8 beats @ 120 BPM = 4.0s), Bar 2 downbeat must ramp BPM from 120 -> 130!
    let rampedEvents = box.beatEvents.filter { $0.barIndex >= 2 }
    let rampedOK = rampedEvents.first?.currentBPM == 130.0
    check(box.beatEvents.count >= 10, "Expected >= 10 beat events in 5s @ 120+ BPM, got \(box.beatEvents.count)")
    check(box.downbeatStrums.count >= 3 && box.downbeatStrums[0] == 0 && box.downbeatStrums[1] == 1 && box.downbeatStrums[2] == 2,
          "Downbeat chord looper progression indices incorrect: \(box.downbeatStrums)")
    check(rampedOK, "Speed Trainer failed to ramp BPM 120 -> 130 on Bar 2 (got \(rampedEvents.first?.currentBPM ?? -1))")
    check(!hasNaN && maxPeak > 0.1 && maxPeak <= 1.0, "Click audio output abnormal (peak=\(maxPeak), NaN=\(hasNaN))")

    // Smoke-test all 6 drum groove styles for clean non-clipping synthesis
    var groovesOK = 0
    for style in DrumGrooveStyle.allCases {
        var gCfg = RhythmAudioEngine.Configuration()
        gCfg.bpm = 105.0
        gCfg.groove = style
        engine.updateConfiguration(gCfg)
        engine.start()
        var gPeak: Float = 0
        var gNaN = false
        for _ in 0..<180 { // ~1.92 seconds
            for j in 0..<512 { buf[j] = 0 }
            buf.withUnsafeMutableBufferPointer { engine.renderAdditive(into: $0.baseAddress!, frameCount: 512) }
            for s in buf {
                if s.isNaN || s.isInfinite { gNaN = true }
                gPeak = max(gPeak, abs(s))
            }
        }
        if !gNaN && gPeak > 0.10 && gPeak <= 1.0 { groovesOK += 1 }
        else { failures.append("Groove '\(style.rawValue)' abnormal output (peak=\(gPeak), NaN=\(gNaN))") }
    }

    print(String(format: "[4] Sample-Accurate Rhythm & Speed Trainer: beats=%d, looperBars=%@, ramp120->130=%@, grooves=%d/%d, peak=%.3f",
                 box.beatEvents.count, "\(box.downbeatStrums)", rampedOK ? "PASS" : "FAIL", groovesOK, DrumGrooveStyle.allCases.count, maxPeak))
}

// -------------------------------------------------------------------------
// 5. Commercial Persistence Store Round-Trip Verification
// -------------------------------------------------------------------------
do {
    let suite = "com.chordplay.bench.\(UUID().uuidString)"
    let store = StudioPersistenceStore(suiteName: suite)
    defer { store.resetAll() }

    var s = TunerSettings()
    s.a4ReferenceHz = 442.0
    s.keepScreenAwake = false
    s.playbackEchoGuard = true
    store.saveSettings(s)
    let loadedS = store.loadSettings()
    check(loadedS.a4ReferenceHz == 442.0 && !loadedS.keepScreenAwake && loadedS.playbackEchoGuard,
          "TunerSettings persistence round-trip failed")

    let favs = [ChordDefinition(root: .g, quality: .major7), ChordDefinition(root: .a, quality: .minor9)]
    store.saveFavoriteChords(favs)
    check(store.loadFavoriteChords() == favs, "Favorite chords persistence round-trip failed")

    let rs = SavedRhythmState(bpm: 114, groove: .bossaNova, progressionKey: .g)
    store.saveRhythmState(rs)
    check(store.loadRhythmState() == rs, "Rhythm state persistence round-trip failed")

    print("[5] StudioPersistenceStore Round-Trip (Settings / Favorites / Rhythm): PASS")
}

print("\n==========================================================================")
if failures.isEmpty {
    print("  ALL STUDIO PRACTICE SUITE VERIFICATIONS PASSED (0 failures)!")
    print("==========================================================================")
    exit(0)
} else {
    print("  FAILURES (\(failures.count)):")
    for f in failures { print("   - \(f)") }
    print("==========================================================================")
    exit(1)
}
