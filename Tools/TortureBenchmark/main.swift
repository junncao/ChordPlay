import Foundation
import TunerCore

// Brutal SOTA Torture Benchmark (Before vs. After A/B Audit)
// Tests the hardest real-world failure modes identified from classic papers & commercial tuners:
// 1. Stiff steel-string inharmonicity bias (B = 0.00018 .. 0.00040)
// 2. High-register sub-cent precision (C5 .. C7, 523 Hz .. 2093 Hz)
// 3. Extreme low-SNR noisy environment (3 dB & 0 dB SNR pink noise + 50/60 Hz hum after ambient learning)
// 4. Sympathetic open-string bleed (target string + neighboring ringing string at -10 dB)
// 5. Long acoustic decay tail (0.25s .. 1.8s) octave stability
// 6. Real-time CPU budget

let sr = 48_000.0
let hop = 1024

print("==========================================================================")
print("  SOTA Torture Benchmark — Commercial Gap Audit")
print("==========================================================================\n")

// -------------------------------------------------------------------------
// BENCH A: Stiff Steel-String Inharmonicity Bias (Fletcher / IpDFT Regression)
// -------------------------------------------------------------------------
do {
    let detector = HybridPitchDetector(config: .init(sampleRate: sr, frameSize: 4096, minFrequencyHz: 50, maxFrequencyHz: 1400))
    let strings: [(String, Double, Double)] = [
        ("E2 (Acoustic B=0.00018)", 82.4069, 0.00018),
        ("A2 (Acoustic B=0.00022)", 110.000, 0.00022),
        ("D3 (Stiff B=0.00030)",    146.832, 0.00030),
        ("G3 (Plain B=0.00038)",    195.998, 0.00038),
        ("B3 (Plain B=0.00028)",    246.942, 0.00028),
        ("E4 (High B=0.00020)",     329.628, 0.00020)
    ]
    var errs: [Double] = []
    var signedBias: [Double] = []
    for (label, f0, B) in strings {
        let sig = SyntheticGuitarGenerator.harmonicTone(
            fundamentalHz: f0,
            harmonicAmplitudes: [0.22, 1.00, 0.72, 0.50, 0.34, 0.22],
            inharmonicityB: B,
            durationSeconds: 0.20
        )
        let frame = Array(sig[1024..<(1024 + 4096)])
        if let est = detector.detectPitch(frame: frame) {
            let signed = NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: f0)
            signedBias.append(signed)
            errs.append(abs(signed))
            print(String(format: "  [Inharm] %-24@ true=%.2fHz est=%.2fHz err=%+.3f¢", label, f0, est.frequencyHz, signed))
        } else {
            errs.append(999)
            print("  [Inharm] \(label) MISSED")
        }
    }
    let rms = sqrt(errs.map { $0 * $0 }.reduce(0, +) / Double(errs.count))
    let meanBias = signedBias.reduce(0, +) / Double(max(1, signedBias.count))
    print(String(format: "=> [A] Inharmonicity Bias: RMS=%.3f¢, MeanSignedBias=%+.3f¢, Max=%.3f¢\n", rms, meanBias, errs.max() ?? 999))
}

// -------------------------------------------------------------------------
// BENCH B: High-Register Precision (C5 523 Hz -> C7 2093 Hz, 25 semitones)
// -------------------------------------------------------------------------
do {
    let detector = HybridPitchDetector(config: .init(sampleRate: sr, frameSize: 4096, minFrequencyHz: 30, maxFrequencyHz: 2200))
    var errs: [Double] = []
    for midi in 72...96 {
        let f0 = NoteMath.frequencyForMidi(midi, a4Hz: 440.0)
        let sig = SyntheticGuitarGenerator.harmonicTone(
            fundamentalHz: f0,
            harmonicAmplitudes: [0.85, 1.0, 0.55, 0.30, 0.15],
            durationSeconds: 0.15
        )
        let frame = Array(sig[1024..<(1024 + 4096)])
        if let est = detector.detectPitch(frame: frame) {
            errs.append(abs(NoteMath.centsDeviation(measuredHz: est.frequencyHz, targetHz: f0)))
        } else {
            errs.append(999)
        }
    }
    let rms = sqrt(errs.map { $0 * $0 }.reduce(0, +) / Double(errs.count))
    print(String(format: "=> [B] High Register C5-C7 (25 notes): RMS=%.3f¢, Max=%.3f¢\n", rms, errs.max() ?? 999))
}

// -------------------------------------------------------------------------
// BENCH C: Extreme Low-SNR Stage/Room Noise (3 dB & 0 dB SNR after 0.6s ambient warmup)
// -------------------------------------------------------------------------
for snr in [3.0, 0.0] {
    var settings = TunerSettings()
    settings.displayMode = .headstock
    settings.adaptiveNoiseSuppression = true

    var totalSteady = 0
    var accurateWithin5c = 0
    var octaveErrs = 0
    var steadyErrs: [Double] = []

    for (idx, trueHz) in [82.41, 110.0, 146.83, 196.0, 246.94, 329.63].enumerated() {
        let worker = DSPStreamWorker(sampleRate: sr, settings: settings)
        // 0.6s pure ambient noise warmup (simulates real room before plucking)
        let cleanTone = SyntheticGuitarGenerator.harmonicTone(
            fundamentalHz: trueHz,
            harmonicAmplitudes: [0.40, 1.0, 0.70, 0.45, 0.25],
            durationSeconds: 0.70,
            seed: UInt64(500 + idx)
        )
        let sigPower = cleanTone.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(cleanTone.count)
        let noiseRMS = Float(sqrt(sigPower / pow(10.0, snr / 10.0)))

        let warmupNoise = SyntheticGuitarGenerator.addMainsHum(
            to: SyntheticGuitarGenerator.pinkNoise(count: Int(0.6 * sr), rmsTarget: noiseRMS, seed: UInt64(700 + idx)),
            humHz: 50.0, humAmplitude: noiseRMS * 0.25
        )
        let toneNoise = SyntheticGuitarGenerator.addMainsHum(
            to: SyntheticGuitarGenerator.pinkNoise(count: cleanTone.count, rmsTarget: noiseRMS, seed: UInt64(900 + idx)),
            humHz: 50.0, humAmplitude: noiseRMS * 0.25
        )
        let noisyTone = zip(cleanTone, toneNoise).map { $0 + $1 }
        let stream = warmupNoise + noisyTone

        var pos = 0
        while pos + hop <= stream.count {
            let t = Double(pos) / sr
            if let snap = worker.ingest(samples: Array(stream[pos..<(pos + hop)]), timestamp: t) {
                if t >= 0.78 && t <= 1.25 {
                    totalSteady += 1
                    if let f = snap.detectedFrequencyHz {
                        let err = abs(NoteMath.centsDeviation(measuredHz: f, targetHz: trueHz))
                        steadyErrs.append(err)
                        if err <= 5.0 { accurateWithin5c += 1 }
                        if err > 50.0 { octaveErrs += 1 }
                    }
                }
            }
            pos += hop
        }
    }
    let hitRate = 100.0 * Double(accurateWithin5c) / Double(max(1, totalSteady))
    let rms = sqrt(steadyErrs.map { $0 * $0 }.reduce(0, +) / Double(max(1, steadyErrs.count)))
    print(String(format: "=> [C] Extreme %.0f dB SNR Pink+50Hz Hum: hit(±5¢)=%.1f%% (%d/%d), octaveErr=%d, RMS=%.2f¢",
                 snr, hitRate, accurateWithin5c, totalSteady, octaveErrs, rms))
}
print("")

// -------------------------------------------------------------------------
// BENCH D: Sympathetic Neighboring String Bleed (Target A2=110Hz + Bleed E2=82.41Hz @ -10dB)
// -------------------------------------------------------------------------
do {
    var settings = TunerSettings()
    settings.displayMode = .chromatic
    let pairs: [(String, Double, Double)] = [
        ("A2 over E2 bleed", 110.00, 82.41),
        ("D3 over A2 bleed", 146.83, 110.00),
        ("G3 over D3 bleed", 196.00, 146.83),
        ("B3 over G3 bleed", 246.94, 196.00),
        ("E4 over B3 bleed", 329.63, 246.94)
    ]
    var total = 0
    var ok = 0
    for (name, targetHz, bleedHz) in pairs {
        let worker = DSPStreamWorker(sampleRate: sr, settings: settings)
        let mainSig = SyntheticGuitarGenerator.realisticAcousticPluck(fundamentalHz: targetHz, durationSeconds: 0.70, weakFundamentalDB: -8.0)
        let bleedSig = SyntheticGuitarGenerator.realisticAcousticPluck(fundamentalHz: bleedHz, durationSeconds: 0.70, weakFundamentalDB: -8.0)
        let bleedScale: Float = 0.316 // -10 dB
        let mix = zip(mainSig, bleedSig).map { $0 + $1 * bleedScale }

        var pairOk = 0, pairTotal = 0
        var pos = 0
        while pos + hop <= mix.count {
            let t = Double(pos) / sr
            if let snap = worker.ingest(samples: Array(mix[pos..<(pos + hop)]), timestamp: t), t >= 0.20 && t <= 0.60 {
                pairTotal += 1
                total += 1
                if let f = snap.detectedFrequencyHz, abs(NoteMath.centsDeviation(measuredHz: f, targetHz: targetHz)) < 5.0 {
                    pairOk += 1
                    ok += 1
                }
            }
            pos += hop
        }
        print(String(format: "  [Bleed] %-20@ %d/%d frames within ±5¢", name, pairOk, pairTotal))
    }
    print(String(format: "=> [D] Sympathetic Bleed (-10 dB neighbor): %.1f%% (%d/%d)\n", 100.0 * Double(ok) / Double(max(1, total)), ok, total))
}

// -------------------------------------------------------------------------
// BENCH E: Long Decay Tail Octave Stability (0.25s .. 1.85s sustain tail)
// -------------------------------------------------------------------------
do {
    var settings = TunerSettings()
    settings.displayMode = .chromatic
    var totalVoiced = 0
    var octaveErrs = 0
    var errs: [Double] = []

    for trueHz in [82.41, 110.0, 146.83, 196.0, 246.94, 329.63] {
        let worker = DSPStreamWorker(sampleRate: sr, settings: settings)
        let pluck = SyntheticGuitarGenerator.realisticAcousticPluck(
            fundamentalHz: trueHz, durationSeconds: 2.0, weakFundamentalDB: -10.0, inharmonicityB: 0.00020
        )
        let noisy = SyntheticGuitarGenerator.addMainsHum(
            to: SyntheticGuitarGenerator.addPinkNoise(to: pluck, snrDB: 18.0),
            humHz: 50.0, humAmplitude: 0.012
        )
        var pos = 0
        while pos + hop <= noisy.count {
            let t = Double(pos) / sr
            if let snap = worker.ingest(samples: Array(noisy[pos..<(pos + hop)]), timestamp: t),
               t >= 0.25 && t <= 1.85, let f = snap.detectedFrequencyHz {
                totalVoiced += 1
                let err = abs(NoteMath.centsDeviation(measuredHz: f, targetHz: trueHz))
                errs.append(err)
                if err > 30.0 { octaveErrs += 1 }
            }
            pos += hop
        }
    }
    let rms = sqrt(errs.map { $0 * $0 }.reduce(0, +) / Double(max(1, errs.count)))
    print(String(format: "=> [E] Long Sustain Decay Tail (0.25s–1.85s): voicedFrames=%d, octaveErr=%d, RMS=%.2f¢, Max=%.2f¢\n",
                 totalVoiced, octaveErrs, rms, errs.max() ?? 999))
}

// -------------------------------------------------------------------------
// BENCH F: CPU Latency
// -------------------------------------------------------------------------
do {
    let detector = HybridPitchDetector(config: .init(sampleRate: sr, frameSize: 4096))
    let sig = SyntheticGuitarGenerator.harmonicTone(fundamentalHz: 82.41, harmonicAmplitudes: [0.3, 1.0, 0.7, 0.4, 0.2], durationSeconds: 0.15)
    let frame = Array(sig[0..<4096])
    for _ in 0..<20 { _ = detector.detectPitch(frame: frame) }
    let iters = 400
    let t0 = CFAbsoluteTimeGetCurrent()
    for _ in 0..<iters { _ = detector.detectPitch(frame: frame) }
    let avgMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0 / Double(iters)
    print(String(format: "=> [F] CPU Latency (-O): %.3f ms/frame (%.2f%% of 21.3ms budget)", avgMs, avgMs / 21.333 * 100.0))
}
