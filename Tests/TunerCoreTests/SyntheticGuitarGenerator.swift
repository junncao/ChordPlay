import Foundation

/// Deterministic PRNG (Xoshiro256** / SplitMix64) so acoustic benchmarks are 100% reproducible.
struct SeededRNG {
    private var state: UInt64

    init(seed: UInt64 = 0xC0FFEE_1234_5678) {
        self.state = seed
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func nextUniform() -> Double {
        Double(nextUInt64() >> 11) / Double(1 << 53)
    }

    mutating func nextSigned() -> Float {
        Float(nextUniform() * 2.0 - 1.0)
    }

    mutating func nextGaussian() -> Float {
        let u1 = max(1e-12, nextUniform())
        let u2 = nextUniform()
        return Float(sqrt(-2.0 * log(u1)) * cos(2.0 * Double.pi * u2))
    }
}

/// Physics-inspired synthetic guitar & musical test signal generator.
enum SyntheticGuitarGenerator {
    static let defaultSampleRate: Double = 48_000.0

    /// Pure sine tone.
    static func sine(
        frequencyHz: Double,
        durationSeconds: Double = 0.25,
        amplitude: Float = 0.5,
        sampleRate: Double = defaultSampleRate
    ) -> [Float] {
        let count = Int(durationSeconds * sampleRate)
        let twoPi = 2.0 * Double.pi
        return (0..<count).map { i in
            let t = Double(i) / sampleRate
            return amplitude * Float(sin(twoPi * frequencyHz * t))
        }
    }

    /// Harmonic-rich tone with arbitrary per-harmonic linear amplitudes and optional string inharmonicity `B`.
    /// Partial frequency formula for real stiff steel guitar strings: `f_n = n * f0 * sqrt(1 + B * n^2)`.
    static func harmonicTone(
        fundamentalHz: Double,
        harmonicAmplitudes: [Double],
        inharmonicityB: Double = 0.0,
        durationSeconds: Double = 0.35,
        sampleRate: Double = defaultSampleRate,
        seed: UInt64 = 42
    ) -> [Float] {
        let count = Int(durationSeconds * sampleRate)
        let twoPi = 2.0 * Double.pi
        var rng = SeededRNG(seed: seed)
        let phases = (0..<harmonicAmplitudes.count).map { _ in rng.nextUniform() * twoPi }

        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / sampleRate
            var val = 0.0
            for (idx, amp) in harmonicAmplitudes.enumerated() where amp != 0 {
                let n = Double(idx + 1)
                let fn = n * fundamentalHz * sqrt(1.0 + inharmonicityB * n * n)
                if fn < sampleRate * 0.46 {
                    val += amp * sin(twoPi * fn * t + phases[idx])
                }
            }
            out[i] = Float(val)
        }
        return normalizePeak(out, peak: 0.65)
    }

    /// Realistic plucked acoustic guitar note with:
    /// - Weak fundamental (typical of acoustic guitar Low E / travel guitar body resonance + iPhone mic roll-off)
    /// - Wideband pick-attack transient burst (first 22 ms)
    /// - Physical pluck pitch drop (starts +9 cents sharp, settles exponentially in ~70 ms)
    /// - Realistic steel-string inharmonicity (B = 0.00018)
    /// - Differential harmonic decay (higher harmonics decay faster than lower harmonics)
    static func realisticAcousticPluck(
        fundamentalHz: Double,
        durationSeconds: Double = 1.2,
        weakFundamentalDB: Double = -8.0,
        pickNoiseLevel: Double = 0.35,
        inharmonicityB: Double = 0.00018,
        sampleRate: Double = defaultSampleRate,
        seed: UInt64 = 101
    ) -> [Float] {
        let count = Int(durationSeconds * sampleRate)
        let twoPi = 2.0 * Double.pi
        var rng = SeededRNG(seed: seed)

        // Fundamental attenuated relative to 2nd harmonic
        let f0Gain = pow(10.0, weakFundamentalDB / 20.0)
        let harmonicWeights: [Double] = [
            f0Gain, // 1st (fundamental - attenuated!)
            1.00,   // 2nd (dominant)
            0.72,   // 3rd
            0.48,   // 4th
            0.30,   // 5th
            0.18,   // 6th
            0.10,   // 7th
            0.06    // 8th
        ]
        var phases = [Double](repeating: 0, count: harmonicWeights.count)
        for k in 0..<phases.count { phases[k] = rng.nextUniform() * twoPi }

        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / sampleRate
            // Pluck pitch drop: starts +9 cents sharp and decays to 0 cents with tau = 0.055s
            let pluckDropCents = 9.0 * exp(-t / 0.055)
            let instF0 = fundamentalHz * pow(2.0, pluckDropCents / 1200.0)

            // Smooth 4ms attack envelope
            let attack = min(1.0, t / 0.004)
            var sample = 0.0

            for k in 0..<harmonicWeights.count {
                let n = Double(k + 1)
                let fn = n * instF0 * sqrt(1.0 + inharmonicityB * n * n)
                if fn < sampleRate * 0.45 {
                    phases[k] += twoPi * fn / sampleRate
                    // Higher harmonics decay faster
                    let decayRate = 1.15 + 0.48 * n
                    let env = attack * exp(-t * decayRate)
                    sample += harmonicWeights[k] * env * sin(phases[k])
                }
            }

            // Pick strike wideband transient (first ~22 ms)
            if t < 0.035 {
                let pickEnv = exp(-t / 0.007)
                sample += pickNoiseLevel * pickEnv * Double(rng.nextGaussian())
            }

            out[i] = Float(sample)
        }
        return normalizePeak(out, peak: 0.72)
    }

    /// Add white Gaussian noise at a specified Signal-to-Noise Ratio (dB).
    static func addWhiteNoise(to signal: [Float], snrDB: Double, seed: UInt64 = 777) -> [Float] {
        var rng = SeededRNG(seed: seed)
        let sigPower = signal.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(1, signal.count))
        let noisePower = sigPower / pow(10.0, snrDB / 10.0)
        let noiseStd = Float(sqrt(noisePower))
        return signal.map { $0 + noiseStd * rng.nextGaussian() }
    }

    /// Add realistic 1/f Pink room noise (Paul Kellet filter) at a specified SNR (dB).
    static func addPinkNoise(to signal: [Float], snrDB: Double, seed: UInt64 = 888) -> [Float] {
        let pink = pinkNoise(count: signal.count, rmsTarget: 1.0, seed: seed)
        let sigPower = signal.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(1, signal.count))
        let noiseRMS = Float(sqrt(sigPower / pow(10.0, snrDB / 10.0)))
        return zip(signal, pink).map { $0 + $1 * noiseRMS }
    }

    /// Generate standalone pink ambient noise (for false-positive rejection testing).
    static func pinkNoise(count: Int, rmsTarget: Float, seed: UInt64 = 999) -> [Float] {
        var rng = SeededRNG(seed: seed)
        var b0: Float = 0, b1: Float = 0, b2: Float = 0
        var b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0
        var out = [Float](repeating: 0, count: count)
        var sumSq: Double = 0
        for i in 0..<count {
            let white = rng.nextGaussian()
            b0 = 0.99886 * b0 + white * 0.0555179
            b1 = 0.99332 * b1 + white * 0.0750759
            b2 = 0.96900 * b2 + white * 0.1538520
            b3 = 0.86650 * b3 + white * 0.3104856
            b4 = 0.55000 * b4 + white * 0.5329522
            b5 = -0.7616 * b5 - white * 0.0168980
            let val = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
            b6 = white * 0.115926
            out[i] = val
            sumSq += Double(val) * Double(val)
        }
        let rms = Float(sqrt(sumSq / Double(max(1, count))))
        guard rms > 1e-8 else { return out }
        let scale = rmsTarget / rms
        return out.map { $0 * scale }
    }

    /// Add 50Hz or 60Hz electrical mains hum.
    static func addMainsHum(to signal: [Float], humHz: Double = 60.0, humAmplitude: Float = 0.04, sampleRate: Double = defaultSampleRate) -> [Float] {
        let twoPi = 2.0 * Double.pi
        return signal.enumerated().map { idx, s in
            let t = Double(idx) / sampleRate
            return s + humAmplitude * Float(sin(twoPi * humHz * t))
        }
    }

    /// Continuous tuning-peg sweep (e.g., tightening Low E from -60 cents up to 0 cents and holding).
    static func pegSweep(
        targetHz: Double,
        startCents: Double,
        sweepDuration: Double,
        holdDuration: Double,
        sampleRate: Double = defaultSampleRate
    ) -> [Float] {
        let totalSamples = Int((sweepDuration + holdDuration) * sampleRate)
        let twoPi = 2.0 * Double.pi
        var phase1 = 0.0, phase2 = 0.0, phase3 = 0.0
        var out = [Float](repeating: 0, count: totalSamples)
        for i in 0..<totalSamples {
            let t = Double(i) / sampleRate
            let frac = min(1.0, t / max(0.01, sweepDuration))
            // Smooth ease-out curve mimicking hand turning a tuning peg
            let eased = 1.0 - pow(1.0 - frac, 2.0)
            let cents = startCents * (1.0 - eased)
            let f = targetHz * pow(2.0, cents / 1200.0)
            phase1 += twoPi * f / sampleRate
            phase2 += twoPi * (2.0 * f) / sampleRate
            phase3 += twoPi * (3.0 * f) / sampleRate
            out[i] = Float(0.35 * sin(phase1) + 0.55 * sin(phase2) + 0.30 * sin(phase3))
        }
        return normalizePeak(out, peak: 0.65)
    }

    private static func normalizePeak(_ samples: [Float], peak: Float) -> [Float] {
        guard let maxVal = samples.map({ abs($0) }).max(), maxVal > 1e-8 else { return samples }
        let s = peak / maxVal
        return samples.map { $0 * s }
    }
}
