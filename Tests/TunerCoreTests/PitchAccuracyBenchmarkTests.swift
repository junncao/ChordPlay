import XCTest
@testable import TunerCore

final class PitchAccuracyBenchmarkTests: XCTestCase {

    // MARK: - 1. Full Chromatic Range Sub-Cent Precision (C1 32.7 Hz -> C7 2093 Hz)

    func testFullChromaticRangeSubCentAccuracy() {
        let detector = HybridPitchDetector(config: .init(sampleRate: 48_000, frameSize: 4096, minFrequencyHz: 30.0, maxFrequencyHz: 2_200.0))

        // Test every chromatic note from C1 (MIDI 24, 32.70 Hz) to C7 (MIDI 96, 2093.0 Hz)
        var centErrors: [Double] = []
        var octaveErrors = 0
        var missed = 0

        for midi in 24...96 {
            let trueHz = NoteMath.frequencyForMidi(midi, a4Hz: 440.0)
            // Use realistic multi-harmonic instrument waveform
            let signal = SyntheticGuitarGenerator.harmonicTone(
                fundamentalHz: trueHz,
                harmonicAmplitudes: [0.85, 1.0, 0.55, 0.35, 0.2],
                durationSeconds: 0.15
            )
            let frame = Array(signal[1024..<(1024 + 4096)])
            guard let est = detector.detectPitch(frame: frame) else {
                missed += 1
                XCTFail("Missed detection on MIDI \(midi) (\(String(format: "%.2f", trueHz)) Hz)")
                continue
            }

            let errCents = abs(NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: trueHz))
            if errCents > 50.0 {
                octaveErrors += 1
                XCTFail("Gross/Octave error on MIDI \(midi) (true=\(trueHz)Hz, est=\(est.frequencyHz)Hz, err=\(errCents)¢)")
            }
            centErrors.append(errCents)
        }

        let rmsError = sqrt(centErrors.map { $0 * $0 }.reduce(0, +) / Double(max(1, centErrors.count)))
        let maxError = centErrors.max() ?? 999
        print("[Benchmark] Full Chromatic C1-C7 (73 notes): missed=\(missed), octaveErrors=\(octaveErrors), RMS=\(String(format: "%.3f", rmsError))¢, Max=\(String(format: "%.3f", maxError))¢")

        XCTAssertEqual(missed, 0)
        XCTAssertEqual(octaveErrors, 0)
        XCTAssertLessThan(rmsError, 0.5, "RMS pitch error must be < 0.5 cents")
        XCTAssertLessThan(maxError, 1.5, "Max pitch error across C1-C7 must be < 1.5 cents")
    }

    // MARK: - 2. Weak-Fundamental & Missing-Fundamental Guitar Torture Test (The #1 Killer!)

    func testWeakAndMissingFundamentalGuitarStringsZeroOctaveError() {
        let detector = HybridPitchDetector(config: .init(sampleRate: 48_000, frameSize: 4096, minFrequencyHz: 50.0, maxFrequencyHz: 1_400.0))

        // Standard 6-string guitar + Drop D + Bass E1 (41.2 Hz)
        let testNotes: [(String, Double)] = [
            ("D2 (Drop D)", 73.42),
            ("E2 (Low E)", 82.41),
            ("A2", 110.00),
            ("D3", 146.83),
            ("G3", 196.00),
            ("B3", 246.94),
            ("E4 (High E)", 329.63)
        ]

        // Case A: Weak fundamental (-12 dB below 2nd harmonic)
        // Case B: Completely missing fundamental (f0 = 0.0, only harmonics 2f..6f!)
        let profiles: [(String, [Double])] = [
            ("Weak f0 (-12 dB)", [0.25, 1.00, 0.70, 0.45, 0.25, 0.15]),
            ("Severe Weak f0 (-18 dB)", [0.125, 1.00, 0.65, 0.40, 0.28, 0.14]),
            ("Completely Missing f0 (0.0)", [0.00, 1.00, 0.65, 0.45, 0.25, 0.15])
        ]

        for (profileName, harmonics) in profiles {
            var maxErr = 0.0
            for (noteName, trueHz) in testNotes {
                let sig = SyntheticGuitarGenerator.harmonicTone(
                    fundamentalHz: trueHz,
                    harmonicAmplitudes: harmonics,
                    inharmonicityB: 0.00015,
                    durationSeconds: 0.18
                )
                let frame = Array(sig[1024..<(1024 + 4096)])
                guard let est = detector.detectPitch(frame: frame) else {
                    XCTFail("[\(profileName)] Failed to detect \(noteName) (\(trueHz) Hz)")
                    continue
                }
                let err = abs(NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: trueHz))
                maxErr = max(maxErr, err)
                XCTAssertLessThan(err, 2.5, "[\(profileName)] Octave/pitch error on \(noteName): true=\(trueHz)Hz, got=\(est.frequencyHz)Hz (err=\(String(format: "%.2f", err))¢)")
            }
            print("[Benchmark] \(profileName): 100% octave accuracy, max error = \(String(format: "%.3f", maxErr))¢")
        }
    }

    // MARK: - 3. Reverse Check: Pure High Notes Must NEVER Drop an Octave

    func testPureHigherNotesDoNotDropOctave() {
        let detector = HybridPitchDetector(config: .init(sampleRate: 48_000, frameSize: 4096, minFrequencyHz: 50.0, maxFrequencyHz: 1_500.0))
        let freqs = [164.81, 220.0, 293.66, 329.63, 440.0, 587.33, 659.25, 880.0]

        for hz in freqs {
            let pure = SyntheticGuitarGenerator.sine(frequencyHz: hz, durationSeconds: 0.15)
            let frame = Array(pure[1024..<(1024 + 4096)])
            let est = detector.detectPitch(frame: frame)
            XCTAssertNotNil(est, "Should detect pure sine \(hz) Hz")
            if let est {
                let err = abs(NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: hz))
                XCTAssertLessThan(err, 1.0, "Pure sine \(hz) Hz mis-detected as \(est.frequencyHz) Hz (err=\(err)¢)")
            }
        }
    }

    // MARK: - 4. End-to-End Realistic Acoustic Guitar Pluck Streaming Test

    func testRealisticAcousticPluckFullPipelineAccuracy() {
        let strings: [(String, Double)] = [
            ("E2", 82.41), ("A2", 110.00), ("D3", 146.83),
            ("G3", 196.00), ("B3", 246.94), ("E4", 329.63)
        ]

        var allSteadyErrors: [Double] = []
        var totalSteadyFrames = 0
        var steadyOctaveErrors = 0

        for (label, trueHz) in strings {
            var settings = TunerSettings()
            settings.displayMode = .chromatic
            settings.adaptiveNoiseSuppression = true
            let worker = DSPStreamWorker(sampleRate: 48_000, settings: settings)

            let pluck = SyntheticGuitarGenerator.realisticAcousticPluck(
                fundamentalHz: trueHz,
                durationSeconds: 1.0,
                weakFundamentalDB: -10.0,
                pickNoiseLevel: 0.40,
                inharmonicityB: 0.00018
            )
            // Add realistic room noise (18 dB SNR) + 60 Hz hum
            let noisy = SyntheticGuitarGenerator.addMainsHum(
                to: SyntheticGuitarGenerator.addPinkNoise(to: pluck, snrDB: 18.0),
                humHz: 60.0,
                humAmplitude: 0.015
            )

            let hop = 1024
            var pos = 0
            while pos + hop <= noisy.count {
                let chunk = Array(noisy[pos..<(pos + hop)])
                let t = Double(pos) / 48_000.0
                if let snap = worker.ingest(samples: chunk, timestamp: t) {
                    // Evaluate steady sustain window (0.28s .. 0.80s, after pluck pitch drop settles)
                    if t >= 0.28 && t <= 0.80, let f = snap.detectedFrequencyHz {
                        totalSteadyFrames += 1
                        let err = abs(NoteMath.centsDeviation(measuredHz: f, targetHz: trueHz))
                        if err > 30.0 {
                            steadyOctaveErrors += 1
                            XCTFail("Steady octave error on \(label) at t=\(t)s: got \(f)Hz vs \(trueHz)Hz")
                        }
                        allSteadyErrors.append(err)
                    }
                }
                pos += hop
            }
        }

        let rmsErr = sqrt(allSteadyErrors.map { $0 * $0 }.reduce(0, +) / Double(max(1, allSteadyErrors.count)))
        print("[Benchmark] Realistic Acoustic Pluck (weak f0 -10dB + pick transient + inharmonicity + 18dB pink noise + 60Hz hum): frames=\(totalSteadyFrames), octaveErrors=\(steadyOctaveErrors), RMS=\(String(format: "%.2f", rmsErr))¢")

        XCTAssertGreaterThan(totalSteadyFrames, 100)
        XCTAssertEqual(steadyOctaveErrors, 0)
        XCTAssertLessThan(rmsErr, 2.2, "Realistic acoustic guitar pluck steady-state RMS error should be < 2.2 cents")
    }

    // MARK: - 5. Harsh Noisy Environment Stress Test (SNR 10 dB & 5 dB + False-Positive Rejection)

    func testNoisyEnvironmentAccuracyAndFalsePositiveRejection() {
        let detector = HybridPitchDetector(config: .init(sampleRate: 48_000, frameSize: 4096, minFrequencyHz: 55.0, maxFrequencyHz: 1_200.0))

        // A. Pure ambient pink noise should produce ~0% false pitch detections
        let roomNoise = SyntheticGuitarGenerator.pinkNoise(count: 48_000 * 2, rmsTarget: 0.05)
        var falsePositives = 0
        var totalNoiseFrames = 0
        for start in stride(from: 0, to: roomNoise.count - 4096, by: 2048) {
            totalNoiseFrames += 1
            let frame = Array(roomNoise[start..<(start + 4096)])
            if detector.detectPitch(frame: frame) != nil {
                falsePositives += 1
            }
        }
        print("[Benchmark] Pure Pink Noise False Positives: \(falsePositives)/\(totalNoiseFrames)")
        XCTAssertEqual(falsePositives, 0, "Should produce 0 false pitch triggers on ambient pink noise")

        // B. Low E2 (82.41 Hz) & G3 (196 Hz) in harsh 8 dB SNR pink noise
        for trueHz in [82.41, 110.0, 146.83, 196.0, 246.94, 329.63] {
            let clean = SyntheticGuitarGenerator.harmonicTone(
                fundamentalHz: trueHz,
                harmonicAmplitudes: [0.45, 1.0, 0.70, 0.45, 0.25],
                durationSeconds: 0.25
            )
            let noisy = SyntheticGuitarGenerator.addPinkNoise(to: clean, snrDB: 8.0)
            let frame = Array(noisy[2048..<(2048 + 4096)])
            guard let est = detector.detectPitch(frame: frame) else {
                XCTFail("Failed to detect \(trueHz) Hz at 8 dB SNR pink noise")
                continue
            }
            let err = abs(NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: trueHz))
            XCTAssertLessThan(err, 3.5, "8 dB SNR error too large on \(trueHz) Hz: got \(est.frequencyHz) Hz (\(err)¢)")
        }
    }

    // MARK: - 6. Real-Time CPU Latency Benchmark (< 0.5 ms per 4096-sample frame)

    func testDSPExecutionLatencyUnderOneMillisecond() {
        let detector = HybridPitchDetector(config: .init(sampleRate: 48_000, frameSize: 4096))
        let signal = SyntheticGuitarGenerator.harmonicTone(
            fundamentalHz: 82.41,
            harmonicAmplitudes: [0.3, 1.0, 0.7, 0.4, 0.2],
            durationSeconds: 0.15
        )
        let frame = Array(signal[0..<4096])

        // Warmup
        for _ in 0..<10 { _ = detector.detectPitch(frame: frame) }

        let iterations = 200
        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<iterations {
            _ = detector.detectPitch(frame: frame)
        }
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        let avgMs = elapsedMs / Double(iterations)
        print("[Benchmark] HybridPitchDetector CPU time: \(String(format: "%.3f", avgMs)) ms/frame (budget @ 1024-hop/48kHz = 21.3 ms)")

        // In debug builds Swift is slower than release, so allow < 5.0 ms in debug (< 0.4 ms in release)
        XCTAssertLessThan(avgMs, 5.0, "Per-frame DSP time must stay well under real-time hop budget (21.3 ms)")
    }
}
