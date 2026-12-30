import XCTest
@testable import TunerCore

final class StudioPracticeSuiteTests: XCTestCase {

    func testReverseChordAnalyzerExactAndSlashChords() {
        let std = InstrumentPresets.guitarStandard
        let cases: [([Int?], String)] = [
            ([nil, 3, 2, 0, 1, 0], "C"),
            ([3, 2, 0, 0, 0, 3], "G"),
            ([nil, nil, 0, 2, 3, 2], "D"),
            ([nil, 0, 2, 2, 1, 0], "Am"),
            ([1, 3, 3, 2, 1, 1], "F"),
            ([3, 3, 2, 0, 1, 0], "C/G"),
            ([2, 0, 0, 2, 3, 2], "D/F#"),
            ([nil, 0, 2, 0, 1, 0], "Am7"),
            ([nil, 3, 2, 0, 3, 3], "Cadd9"),
            ([nil, nil, 3, 2, 1, 0], "Fmaj7"),
            ([0, 2, 2, nil, nil, nil], "E5"),
            ([nil, 2, 3, 2, 3, nil], "Bm7b5")
        ]

        for (frets, expected) in cases {
            let matches = ReverseChordAnalyzer.analyze(frets: frets, preset: std)
            XCTAssertEqual(matches.first?.displaySymbol, expected, "Failed reverse match for \(frets)")
        }

        // Enharmonic alias test: Am7 should include C6/A
        let am7Matches = ReverseChordAnalyzer.analyze(frets: [nil, 0, 2, 0, 1, 0], preset: std)
        XCTAssertTrue(am7Matches.contains { $0.displaySymbol.hasPrefix("C6") })
    }

    func testSmartCapoTransposer() {
        let std = InstrumentPresets.guitarStandard
        let ebMaj = ChordDefinition(root: .eFlat, quality: .major)
        XCTAssertEqual(ReverseChordAnalyzer.shapeChord(forSounding: ebMaj, capoFret: 1).symbol, "D")
        XCTAssertEqual(ReverseChordAnalyzer.shapeChord(forSounding: ebMaj, capoFret: 3).symbol, "C")

        let suggestion = ReverseChordAnalyzer.suggestedEasyCapo(forSounding: ebMaj, preset: std)
        XCTAssertNotNil(suggestion)
        XCTAssertEqual(suggestion?.capoFret, 1)
        XCTAssertEqual(suggestion?.shapeChord.symbol, "D")
    }

    func testScaleFretboardEngine600Boxes() {
        let std = InstrumentPresets.guitarStandard
        var count = 0
        for root in PitchClass.allCases {
            for scale in ScaleType.allCases {
                let overlay = ChordDefinition(root: root, quality: scale.defaultOverlayChordQuality)
                let boxes = ScaleFretboardEngine.boxPositions(root: root, scale: scale, overlayChord: overlay, preset: std)
                XCTAssertEqual(boxes.count, 5, "Expected 5 CAGED boxes for \(root.displayName) \(scale.rawValue)")
                for box in boxes {
                    count += 1
                    XCTAssertFalse(box.notes.isEmpty)
                    for n in box.notes {
                        let iv = (n.pitchClass.rawValue - root.rawValue + 12) % 12
                        XCTAssertTrue(scale.intervals.contains(iv))
                    }
                }
            }
        }
        XCTAssertEqual(count, 600)
    }

    func testSampleAccurateRhythmEngineAndSpeedTrainer() {
        let sr = 48_000.0
        let engine = RhythmAudioEngine(sampleRate: sr)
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

        final class Collector: @unchecked Sendable {
            var beats: [RhythmAudioEngine.BeatEvent] = []
            var strums: [Int] = []
        }
        let col = Collector()
        engine.onBeatEvent = { col.beats.append($0) }
        engine.onDownbeatChordStrum = { col.strums.append($0) }
        engine.start()

        var buf = [Float](repeating: 0, count: 512)
        for _ in stride(from: 0, to: Int(sr * 5.0), by: 512) {
            for j in 0..<512 { buf[j] = 0 }
            buf.withUnsafeMutableBufferPointer { engine.renderAdditive(into: $0.baseAddress!, frameCount: 512) }
            for s in buf {
                XCTAssertFalse(s.isNaN || s.isInfinite)
                XCTAssertLessThanOrEqual(abs(s), 1.0)
            }
        }

        XCTAssertGreaterThanOrEqual(col.beats.count, 10)
        XCTAssertEqual(col.beats.first(where: { $0.barIndex >= 2 })?.currentBPM, 130.0)
        XCTAssertGreaterThanOrEqual(col.strums.count, 3)
        XCTAssertEqual(Array(col.strums.prefix(3)), [0, 1, 2])
    }

    func testPersistenceStoreRoundTrip() {
        let suite = "com.chordplay.tests.\(UUID().uuidString)"
        let store = StudioPersistenceStore(suiteName: suite)
        defer { store.resetAll() }

        var settings = TunerSettings()
        settings.a4ReferenceHz = 442.0
        settings.keepScreenAwake = false
        settings.playbackEchoGuard = false
        store.saveSettings(settings)
        let loaded = store.loadSettings()
        XCTAssertEqual(loaded.a4ReferenceHz, 442.0)
        XCTAssertFalse(loaded.keepScreenAwake)
        XCTAssertFalse(loaded.playbackEchoGuard)

        let favs = [ChordDefinition(root: .d, quality: .major7), ChordDefinition(root: .fSharp, quality: .minor7)]
        store.saveFavoriteChords(favs)
        XCTAssertEqual(store.loadFavoriteChords(), favs)

        let savedRhythm = SavedRhythmState(bpm: 118, groove: .funk, progressionKey: .e)
        store.saveRhythmState(savedRhythm)
        XCTAssertEqual(store.loadRhythmState(), savedRhythm)
    }
}
