import XCTest
@testable import TunerCore

final class TunerStateMachineTests: XCTestCase {

    // MARK: - GuitarTuna Auto String Snap + Peg Sweep + In-Tune Lock + Chime Event

    func testGuitarTunaPegSweepTriggersLockAndChime() {
        var settings = TunerSettings()
        settings.displayMode = .headstock
        settings.isAutoStringMode = true
        settings.accuracyMode = .pro // ±2 cents for 0.36s
        let worker = DSPStreamWorker(sampleRate: 48_000, settings: settings)

        // Sweep Low E2 from -45 cents up to 0 cents over 0.45s, then hold steady for 0.65s
        let audio = SyntheticGuitarGenerator.pegSweep(
            targetHz: 82.4069,
            startCents: -45.0,
            sweepDuration: 0.45,
            holdDuration: 0.65
        )

        let hop = 1024
        var sawTooLow = false
        var sawLocked = false
        var finalSnapshot: TunerSnapshot = .idle

        var pos = 0
        while pos + hop <= audio.count {
            let chunk = Array(audio[pos..<(pos + hop)])
            let t = Double(pos) / 48_000.0
            if let snap = worker.ingest(samples: chunk, timestamp: t) {
                finalSnapshot = snap
                if case .tooLow = snap.guidance { sawTooLow = true }
                if case .lockedInTune = snap.guidance { sawLocked = true }
            }
            pos += hop
        }

        XCTAssertTrue(sawTooLow, "Should report Too Low while sweeping from -45 cents")
        XCTAssertTrue(sawLocked, "Should lock In Tune once stabilized at 0 cents")
        XCTAssertEqual(finalSnapshot.activeString?.stringNumber, 6, "Should auto-snap to String 6 (Low E)")
        XCTAssertEqual(finalSnapshot.lockEventNonce, 1, "Should fire exactly one chime/haptic lock event per hold")
        XCTAssertTrue(finalSnapshot.tunedStringIDs.contains(InstrumentPresets.guitarStandard.strings[0].id))
    }

    // MARK: - Soundcorset A4 Calibration, Transposition, Solfege & Temperament

    func testSoundcorsetCalibrationTranspositionAndSolfege() {
        // 1. A4 = 442 Hz calibration
        let reading442 = ChromaticReading.from(frequencyHz: 442.0, a4Hz: 442.0)
        XCTAssertEqual(reading442.fullNoteName, "A4")
        XCTAssertEqual(reading442.cents, 0.0, accuracy: 0.01)

        // 2. Bb transposing instrument (concert Bb3 = MIDI 58 should display as C4!)
        let concertBb3Hz = NoteMath.frequencyForMidi(58, a4Hz: 440.0)
        let readingBb = ChromaticReading.from(
            frequencyHz: concertBb3Hz,
            a4Hz: 440.0,
            transpositionSemitones: TranspositionPreset.bFlat.rawValue,
            style: .sharp
        )
        XCTAssertEqual(readingBb.fullNoteName, "C4")
        XCTAssertEqual(readingBb.cents, 0.0, accuracy: 0.01)

        // 3. Solfege notation
        let readingSolfege = ChromaticReading.from(
            frequencyHz: NoteMath.frequencyForMidi(60, a4Hz: 440.0), // Middle C4
            style: .solfegeSharp
        )
        XCTAssertEqual(readingSolfege.noteBaseName, "Do")
        XCTAssertEqual(readingSolfege.octave, 4)

        // 4. Just Intonation vs Equal Temperament: Major third (E relative to C) is ~13.7 cents flatter in Just Intonation
        let equalE4 = NoteMath.frequencyForMidi(64, a4Hz: 440.0, temperament: .equal12TET)
        let justE4 = NoteMath.frequencyForMidi(64, a4Hz: 440.0, temperament: .justIntonation)
        let diffCents = NoteMath.centsDeviation(measuredHz: justE4, targetHz: equalE4)
        // Because A4 is anchored at 440Hz, Just E4 / Just A4 = (5/4)/(5/3) = 3/4 -> exact perfect fourth below A4 (330.0 Hz vs 329.63 Hz = +1.96 cents!)
        XCTAssertEqual(justE4, 330.0, accuracy: 0.05)
        XCTAssertEqual(diffCents, 1.96, accuracy: 0.1)
    }

    // MARK: - Rapid String Switching Latency Test

    func testRapidStringSwitchRespondsQuickly() {
        var settings = TunerSettings()
        settings.displayMode = .headstock
        settings.isAutoStringMode = true
        let worker = DSPStreamWorker(sampleRate: 48_000, settings: settings)

        // Play E2 (82.41 Hz) for 0.35s then abruptly switch to B3 (246.94 Hz) for 0.35s
        let e2 = SyntheticGuitarGenerator.realisticAcousticPluck(fundamentalHz: 82.41, durationSeconds: 0.35)
        let b3 = SyntheticGuitarGenerator.realisticAcousticPluck(fundamentalHz: 246.94, durationSeconds: 0.35)
        let combined = e2 + b3

        let hop = 1024
        var firstDetectedB3Time: Double?
        var pos = 0
        while pos + hop <= combined.count {
            let chunk = Array(combined[pos..<(pos + hop)])
            let t = Double(pos) / 48_000.0
            if let snap = worker.ingest(samples: chunk, timestamp: t) {
                if t >= 0.35 && snap.activeString?.stringNumber == 2 && firstDetectedB3Time == nil {
                    firstDetectedB3Time = t
                }
            }
            pos += hop
        }

        XCTAssertNotNil(firstDetectedB3Time, "Should switch to B3 string after E2")
        if let switchTime = firstDetectedB3Time {
            let latencyMs = (switchTime - 0.35) * 1000.0
            print("[Benchmark] String switch E2 -> B3 response latency: \(String(format: "%.1f", latencyMs)) ms")
            XCTAssertLessThan(latencyMs, 140.0, "String switch should settle within < 140 ms (including 85ms window fill)")
        }
    }
}
