import Foundation
import TunerCore

// Standalone high-speed commercial accuracy benchmark harness for TunerCore.
// Runs in release (-O) mode so CPU latency numbers reflect real iOS/Apple Silicon performance.

var failures: [String] = []

func check(_ condition: Bool, _ message: String) {
    if !condition {
        failures.append(message)
        print("  [FAIL] \(message)")
    }
}

print("====================================================================")
print("  ChordPlayTuner Commercial-Grade DSP Accuracy Benchmark Suite")
print("====================================================================\n")

// ---------------------------------------------------------------------
// TEST 1: Full Chromatic Range C1 (32.7 Hz) -> C7 (2093 Hz), 73 notes
// ---------------------------------------------------------------------
do {
    let detector = HybridPitchDetector(config: .init(
        sampleRate: 48_000, frameSize: 4096, minFrequencyHz: 30.0, maxFrequencyHz: 2_200.0
    ))
    var centErrors: [Double] = []
    var octaveErrors = 0
    var missed = 0

    for midi in 24...96 {
        let trueHz = NoteMath.frequencyForMidi(midi, a4Hz: 440.0)
        let sig = SyntheticGuitarGenerator.harmonicTone(
            fundamentalHz: trueHz,
            harmonicAmplitudes: [0.85, 1.0, 0.55, 0.35, 0.20],
            durationSeconds: 0.15
        )
        let frame = Array(sig[1024..<(1024 + 4096)])
        guard let est = detector.detectPitch(frame: frame) else {
            missed += 1
            failures.append("T1 Missed MIDI \(midi) (\(String(format: "%.2f", trueHz)) Hz)")
            continue
        }
        let err = abs(NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: trueHz))
        if err > 50.0 {
            octaveErrors += 1
            failures.append("T1 Octave/Gross error MIDI \(midi): true=\(String(format: "%.2f", trueHz))Hz got=\(String(format: "%.2f", est.frequencyHz))Hz (\(String(format: "%.1f", err))¢)")
        }
        centErrors.append(err)
    }

    let rms = sqrt(centErrors.map { $0 * $0 }.reduce(0, +) / Double(max(1, centErrors.count)))
    let maxErr = centErrors.max() ?? 999
    print(String(format: "[1] Full Chromatic C1-C7 (73 notes): missed=%d, octaveErr=%d, RMS=%.3f¢, Max=%.3f¢", missed, octaveErrors, rms, maxErr))
    check(missed == 0 && octaveErrors == 0 && rms < 0.5 && maxErr < 1.5,
          "Full chromatic accuracy threshold missed (RMS=\(rms)¢, Max=\(maxErr)¢)")
}

// ---------------------------------------------------------------------
// TEST 2: Weak-Fundamental & Missing-Fundamental Guitar Torture Test
// ---------------------------------------------------------------------
do {
    let detector = HybridPitchDetector(config: .init(
        sampleRate: 48_000, frameSize: 4096, minFrequencyHz: 50.0, maxFrequencyHz: 1_400.0
    ))
    let notes: [(String, Double)] = [
        ("D2", 73.42), ("E2", 82.41), ("A2", 110.00),
        ("D3", 146.83), ("G3", 196.00), ("B3", 246.94), ("E4", 329.63)
    ]
    let profiles: [(String, [Double])] = [
        ("Weak f0 (-12 dB)         ", [0.25, 1.00, 0.70, 0.45, 0.25, 0.15]),
        ("Severe Weak f0 (-18 dB)  ", [0.125, 1.00, 0.65, 0.40, 0.28, 0.14]),
        ("Missing f0 (0.0)         ", [0.00, 1.00, 0.65, 0.45, 0.25, 0.15]),
        ("3rd Harmonic Dominant    ", [0.20, 0.45, 1.00, 0.50, 0.30, 0.15])
    ]

    for (name, harmonics) in profiles {
        var maxErr = 0.0
        var errs = 0
        for (noteName, trueHz) in notes {
            let sig = SyntheticGuitarGenerator.harmonicTone(
                fundamentalHz: trueHz,
                harmonicAmplitudes: harmonics,
                inharmonicityB: 0.00015,
                durationSeconds: 0.18
            )
            let frame = Array(sig[1024..<(1024 + 4096)])
            guard let est = detector.detectPitch(frame: frame) else {
                errs += 1
                failures.append("T2 [\(name)] Missed \(noteName)")
                continue
            }
            let err = abs(NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: trueHz))
            maxErr = max(maxErr, err)
            if err >= 2.5 {
                errs += 1
                failures.append("T2 [\(name)] \(noteName): true=\(trueHz)Hz got=\(String(format: "%.2f", est.frequencyHz))Hz (err=\(String(format: "%.2f", err))¢)")
            }
        }
        print(String(format: "[2] %@: passed=%d/%d, maxErr=%.3f¢", name, notes.count - errs, notes.count, maxErr))
        check(errs == 0, "Weak/missing fundamental profile '\(name)' failed")
    }
}

// ---------------------------------------------------------------------
// TEST 3: Pure Higher Notes Must NEVER Drop an Octave
// ---------------------------------------------------------------------
do {
    let detector = HybridPitchDetector(config: .init(
        sampleRate: 48_000, frameSize: 4096, minFrequencyHz: 50.0, maxFrequencyHz: 1_500.0
    ))
    let freqs = [164.81, 220.0, 293.66, 329.63, 440.0, 587.33, 659.25, 880.0, 1174.66]
    var maxErr = 0.0
    var errs = 0
    for hz in freqs {
        let pure = SyntheticGuitarGenerator.sine(frequencyHz: hz, durationSeconds: 0.15)
        let frame = Array(pure[1024..<(1024 + 4096)])
        guard let est = detector.detectPitch(frame: frame) else {
            errs += 1
            failures.append("T3 Missed pure sine \(hz) Hz")
            continue
        }
        let err = abs(NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: hz))
        maxErr = max(maxErr, err)
        if err >= 1.0 {
            errs += 1
            failures.append("T3 Pure sine \(hz)Hz got \(String(format: "%.2f", est.frequencyHz))Hz (err=\(String(format: "%.2f", err))¢)")
        }
    }
    print(String(format: "[3] Pure High Sine Octave-Drop Guard (%d notes): passed=%d/%d, maxErr=%.3f¢", freqs.count, freqs.count - errs, freqs.count, maxErr))
    check(errs == 0, "Pure sine guard failed")
}

// ---------------------------------------------------------------------
// TEST 4: End-to-End Realistic Acoustic Guitar Pluck Streaming Pipeline
// ---------------------------------------------------------------------
do {
    let strings: [(String, Double)] = [
        ("E2", 82.41), ("A2", 110.00), ("D3", 146.83),
        ("G3", 196.00), ("B3", 246.94), ("E4", 329.63)
    ]
    var allErrs: [Double] = []
    var octaveErrs = 0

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
                if t >= 0.28 && t <= 0.80, let f = snap.detectedFrequencyHz {
                    let err = abs(NoteMath.centsDeviation(measuredHz: f, targetHz: trueHz))
                    if err > 30.0 {
                        octaveErrs += 1
                        failures.append("T4 Octave error \(label) @ t=\(String(format: "%.2f", t))s: got \(String(format: "%.2f", f))Hz")
                    }
                    allErrs.append(err)
                }
            }
            pos += hop
        }
    }

    let rms = sqrt(allErrs.map { $0 * $0 }.reduce(0, +) / Double(max(1, allErrs.count)))
    let maxE = allErrs.max() ?? 999
    print(String(format: "[4] Realistic Acoustic Pluck Stream (6 strings, -10dB f0, transient, 18dB pink+60Hz): frames=%d, octaveErr=%d, RMS=%.2f¢, Max=%.2f¢", allErrs.count, octaveErrs, rms, maxE))
    check(allErrs.count > 100 && octaveErrs == 0 && rms < 2.5, "Acoustic pluck stream accuracy failed")
}

// ---------------------------------------------------------------------
// TEST 5: Harsh Noise (8 dB SNR Pink Noise + Pure Noise False Positives)
// ---------------------------------------------------------------------
do {
    let detector = HybridPitchDetector(config: .init(
        sampleRate: 48_000, frameSize: 4096, minFrequencyHz: 55.0, maxFrequencyHz: 1_200.0
    ))

    let roomNoise = SyntheticGuitarGenerator.pinkNoise(count: 48_000 * 3, rmsTarget: 0.05)
    var fp = 0
    var total = 0
    for start in stride(from: 0, to: roomNoise.count - 4096, by: 2048) {
        total += 1
        if detector.detectPitch(frame: Array(roomNoise[start..<(start + 4096)])) != nil {
            fp += 1
        }
    }
    print("[5a] Ambient Pink Noise False Positives: \(fp)/\(total)")
    check(fp == 0, "False positive rate on ambient pink noise > 0")

    let testFreqs = [82.41, 110.0, 146.83, 196.0, 246.94, 329.63]
    var maxErr = 0.0
    var errs = 0
    for hz in testFreqs {
        let clean = SyntheticGuitarGenerator.harmonicTone(
            fundamentalHz: hz,
            harmonicAmplitudes: [0.45, 1.0, 0.70, 0.45, 0.25],
            durationSeconds: 0.25
        )
        let noisy = SyntheticGuitarGenerator.addPinkNoise(to: clean, snrDB: 8.0)
        let frame = Array(noisy[2048..<(2048 + 4096)])
        guard let est = detector.detectPitch(frame: frame) else {
            errs += 1
            failures.append("T5b Missed \(hz) Hz at 8dB SNR")
            continue
        }
        let err = abs(NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: hz))
        maxErr = max(maxErr, err)
        if err >= 3.5 {
            errs += 1
            failures.append("T5b 8dB SNR \(hz)Hz got \(String(format: "%.2f", est.frequencyHz))Hz (\(String(format: "%.2f", err))¢)")
        }
    }
    print(String(format: "[5b] Harsh 8 dB SNR Pink Noise (6 guitar strings): passed=%d/%d, maxErr=%.2f¢", testFreqs.count - errs, testFreqs.count, maxErr))
    check(errs == 0, "8 dB SNR pink noise test failed")
}

// ---------------------------------------------------------------------
// TEST 6: GuitarTuna Peg Sweep -> Auto-Snap -> Lock & Chime + Rapid Switch
// ---------------------------------------------------------------------
do {
    var settings = TunerSettings()
    settings.displayMode = .headstock
    settings.isAutoStringMode = true
    settings.accuracyMode = .pro
    let worker = DSPStreamWorker(sampleRate: 48_000, settings: settings)

    let sweep = SyntheticGuitarGenerator.pegSweep(
        targetHz: 82.4069, startCents: -45.0, sweepDuration: 0.45, holdDuration: 0.65
    )
    var sawTooLow = false
    var sawLocked = false
    var lastSnap: TunerSnapshot = .idle
    var pos = 0
    while pos + 1024 <= sweep.count {
        let t = Double(pos) / 48_000.0
        if let snap = worker.ingest(samples: Array(sweep[pos..<(pos + 1024)]), timestamp: t) {
            lastSnap = snap
            if case .tooLow = snap.guidance { sawTooLow = true }
            if case .lockedInTune = snap.guidance { sawLocked = true }
        }
        pos += 1024
    }
    print("[6a] GuitarTuna Peg Sweep Lock: sawTooLow=\(sawTooLow), sawLocked=\(sawLocked), string=#\(lastSnap.activeString?.stringNumber ?? -1), chimes=\(lastSnap.lockEventNonce)")
    check(sawTooLow && sawLocked && lastSnap.activeString?.stringNumber == 6 && lastSnap.lockEventNonce == 1,
          "GuitarTuna peg sweep lock failed")

    // Rapid string switch E2 -> B3
    let worker2 = DSPStreamWorker(sampleRate: 48_000, settings: settings)
    let combo = SyntheticGuitarGenerator.realisticAcousticPluck(fundamentalHz: 82.41, durationSeconds: 0.35)
        + SyntheticGuitarGenerator.realisticAcousticPluck(fundamentalHz: 246.94, durationSeconds: 0.35)
    var firstB3: Double?
    pos = 0
    while pos + 1024 <= combo.count {
        let t = Double(pos) / 48_000.0
        if let snap = worker2.ingest(samples: Array(combo[pos..<(pos + 1024)]), timestamp: t) {
            if t >= 0.35 && snap.activeString?.stringNumber == 2 && firstB3 == nil {
                firstB3 = t
            }
        }
        pos += 1024
    }
    let switchMs = ((firstB3 ?? 9.9) - 0.35) * 1000.0
    print(String(format: "[6b] Rapid String Switch E2 -> B3 latency: %.1f ms", switchMs))
    check(firstB3 != nil && switchMs < 140.0, "Rapid string switch too slow (\(switchMs) ms)")
}

// ---------------------------------------------------------------------
// TEST 7: Soundcorset Theory (A4=442, Bb Transpose, Solfege, Just Intonation)
// ---------------------------------------------------------------------
do {
    let r442 = ChromaticReading.from(frequencyHz: 442.0, a4Hz: 442.0)
    let rBb = ChromaticReading.from(
        frequencyHz: NoteMath.frequencyForMidi(58, a4Hz: 440.0),
        a4Hz: 440.0,
        transpositionSemitones: TranspositionPreset.bFlat.rawValue,
        style: .sharp
    )
    let rSol = ChromaticReading.from(
        frequencyHz: NoteMath.frequencyForMidi(60, a4Hz: 440.0),
        style: .solfegeSharp
    )
    let justE4 = NoteMath.frequencyForMidi(64, a4Hz: 440.0, temperament: .justIntonation)

    let ok = r442.fullNoteName == "A4" && abs(r442.cents) < 0.01
        && rBb.fullNoteName == "C4" && abs(rBb.cents) < 0.01
        && rSol.noteBaseName == "Do" && rSol.octave == 4
        && abs(justE4 - 330.0) < 0.05
    print("[7] Soundcorset Calibration/Transposition/Solfege/Temperament: \(ok ? "PASS" : "FAIL")")
    check(ok, "Soundcorset theory check failed")
}

// ---------------------------------------------------------------------
// TEST 8: Bass B0 (30.87 Hz) / E1 (41.20 Hz), 44.1 kHz Sample Rate & 50 Hz Hum + Detuned Auto-Snap
// ---------------------------------------------------------------------
do {
    // 8a. 44.1 kHz sample rate + 50 Hz mains hum (Singapore / Europe / Asia) + detuned strings (-35¢ / +30¢)
    var settings = TunerSettings()
    settings.displayMode = .headstock
    settings.isAutoStringMode = true
    let worker44 = DSPStreamWorker(sampleRate: 44_100, settings: settings)

    let detunedTarget = 82.4069 * pow(2.0, -35.0 / 1200.0) // Low E2 flat by 35 cents
    let pluck44 = SyntheticGuitarGenerator.realisticAcousticPluck(
        fundamentalHz: detunedTarget,
        durationSeconds: 0.75,
        weakFundamentalDB: -10.0,
        sampleRate: 44_100
    )
    let noisy50Hz = SyntheticGuitarGenerator.addMainsHum(
        to: SyntheticGuitarGenerator.addPinkNoise(to: pluck44, snrDB: 14.0),
        humHz: 50.0,
        humAmplitude: 0.02,
        sampleRate: 44_100
    )

    var measuredCents: [Double] = []
    var snappedStr6 = 0
    var pos = 0
    while pos + 1024 <= noisy50Hz.count {
        let t = Double(pos) / 44_100.0
        if let snap = worker44.ingest(samples: Array(noisy50Hz[pos..<(pos + 1024)]), timestamp: t) {
            if t >= 0.25 && t <= 0.65, let sc = snap.stringCents {
                measuredCents.append(sc)
                if snap.activeString?.stringNumber == 6 { snappedStr6 += 1 }
            }
        }
        pos += 1024
    }
    let avgCents = measuredCents.reduce(0, +) / Double(max(1, measuredCents.count))
    let centsErr = abs(avgCents - (-35.0))
    print(String(format: "[8a] 44.1kHz + 50Hz Hum + Detuned E2 (-35.0¢): avg=%.2f¢ (err=%.2f¢), snappedStr6=%d/%d", avgCents, centsErr, snappedStr6, measuredCents.count))
    check(measuredCents.count >= 10 && snappedStr6 == measuredCents.count && centsErr < 2.5,
          "44.1kHz + 50Hz hum detuned E2 failed (avg=\(avgCents)¢)")

    // 8b. 5-String Bass Low B0 (30.87 Hz) & E1 (41.20 Hz) with weak fundamental
    let bassDetector = HybridPitchDetector(config: .init(
        sampleRate: 48_000, frameSize: 4096, minFrequencyHz: 26.0, maxFrequencyHz: 500.0
    ))
    var bassOk = true
    for (name, hz) in [("B0", 30.8677), ("E1", 41.2034), ("A1", 55.0), ("D2", 73.4162), ("G2", 97.9989)] {
        let sig = SyntheticGuitarGenerator.harmonicTone(
            fundamentalHz: hz,
            harmonicAmplitudes: [0.30, 1.0, 0.70, 0.45, 0.25],
            durationSeconds: 0.20
        )
        let frame = Array(sig[1024..<(1024 + 4096)])
        guard let est = bassDetector.detectPitch(frame: frame) else {
            bassOk = false
            failures.append("T8b Missed Bass \(name) (\(hz)Hz)")
            continue
        }
        let err = abs(NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: hz))
        if err >= 2.0 {
            bassOk = false
            failures.append("T8b Bass \(name): true=\(hz)Hz got=\(String(format: "%.2f", est.frequencyHz))Hz (\(String(format: "%.2f", err))¢)")
        }
    }
    print("[8b] 5-String Bass Low B0 (30.87Hz) -> G2 (98Hz) Weak f0: \(bassOk ? "PASS (5/5)" : "FAIL")")
    check(bassOk, "Bass B0-G2 weak fundamental test failed")
}

// ---------------------------------------------------------------------
// TEST 9: Real-Time CPU Latency Benchmark (-O Release build)
// ---------------------------------------------------------------------
do {
    let detector = HybridPitchDetector(config: .init(sampleRate: 48_000, frameSize: 4096))
    let sig = SyntheticGuitarGenerator.harmonicTone(
        fundamentalHz: 82.41, harmonicAmplitudes: [0.3, 1.0, 0.7, 0.4, 0.2], durationSeconds: 0.15
    )
    let frame = Array(sig[0..<4096])
    for _ in 0..<20 { _ = detector.detectPitch(frame: frame) }

    let iters = 500
    let start = CFAbsoluteTimeGetCurrent()
    for _ in 0..<iters { _ = detector.detectPitch(frame: frame) }
    let avgMs = ((CFAbsoluteTimeGetCurrent() - start) * 1000.0) / Double(iters)
    print(String(format: "[9] Real-Time DSP Latency (-O): %.3f ms/frame (budget = 21.3 ms -> %.2f%% CPU)", avgMs, (avgMs / 21.333) * 100.0))
    check(avgMs < 1.0, "Release CPU latency exceeded 1.0 ms/frame")
}

print("\n====================================================================")
if failures.isEmpty {
    print("  ALL COMMERCIAL-GRADE BENCHMARKS PASSED (0 failures)!")
    print("====================================================================")
    exit(0)
} else {
    print("  BENCHMARK FAILURES (\(failures.count)):")
    for f in failures { print("   - \(f)") }
    print("====================================================================")
    exit(1)
}
