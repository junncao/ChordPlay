import Foundation
import AVFoundation

/// Real-time audio synthesizer providing:
/// 1. Karplus-Strong realistic acoustic guitar pluck (GuitarTuna manual peg tap)
/// 2. Warm harmonic Pitch Fork / Tone Generator (Soundcorset continuous reference tone)
/// 3. Pleasant bell-like In-Tune Lock Chime (GuitarTuna confirmation sound)
public final class ReferenceToneSynth: @unchecked Sendable {
    private let lock = NSLock()
    private var sampleRate: Double = 48_000

    // Pitch Fork continuous oscillator state
    private var pitchForkActive: Bool = false
    private var pitchForkTargetFreq: Double = 440.0
    private var pitchForkPhase: Double = 0.0
    private var pitchForkGain: Double = 0.0

    // Karplus-Strong plucked string delay line
    private var ksBuffer: [Float] = []
    private var ksIndex: Int = 0
    private var ksActiveSamplesRemaining: Int = 0
    private var ksDamping: Float = 0.996

    // In-Tune Chime state (dual harmonic bell ping: E5 + B5 / A5 shimmer)
    private var chimeSamplesElapsed: Int = 0
    private var chimeTotalSamples: Int = 0
    private var chimeActive: Bool = false

    public init(sampleRate: Double = 48_000) {
        self.sampleRate = sampleRate
    }

    public func updateSampleRate(_ sr: Double) {
        lock.lock()
        defer { lock.unlock() }
        sampleRate = max(8_000, sr)
    }

    /// Start or update the continuous Soundcorset Pitch Fork tone.
    public func startPitchFork(frequencyHz: Double) {
        lock.lock()
        defer { lock.unlock() }
        pitchForkTargetFreq = max(25.0, min(4_000.0, frequencyHz))
        pitchForkActive = true
    }

    /// Smoothly stop the continuous Pitch Fork tone.
    public func stopPitchFork() {
        lock.lock()
        defer { lock.unlock() }
        pitchForkActive = false
    }

    /// Trigger a realistic Karplus-Strong plucked string reference sound (GuitarTuna peg tap).
    public func playPluck(frequencyHz: Double, durationSeconds: Double = 2.0) {
        lock.lock()
        defer { lock.unlock() }

        let freq = max(35.0, min(2_000.0, frequencyHz))
        let delayLen = max(16, Int(round(sampleRate / freq)))
        var buf = [Float](repeating: 0, count: delayLen)

        // Warm acoustic pluck excitation: filtered noise burst + subtle fundamental sine seed
        var prev: Float = 0
        for i in 0..<delayLen {
            let white = Float.random(in: -1.0...1.0)
            let filtered = 0.55 * white + 0.45 * prev
            prev = filtered
            let phase = 2.0 * Double.pi * Double(i) / Double(delayLen)
            buf[i] = 0.65 * filtered + 0.35 * Float(sin(phase))
        }
        // Remove DC from excitation burst
        let mean = buf.reduce(0, +) / Float(delayLen)
        for i in 0..<delayLen { buf[i] -= mean }

        ksBuffer = buf
        ksIndex = 0
        ksActiveSamplesRemaining = Int(sampleRate * durationSeconds)
        ksDamping = freq < 140 ? 0.9975 : 0.9955
    }

    /// Trigger the GuitarTuna-style pleasant "In Tune!" confirmation chime.
    public func playInTuneChime() {
        lock.lock()
        defer { lock.unlock() }
        chimeSamplesElapsed = 0
        chimeTotalSamples = Int(sampleRate * 0.42)
        chimeActive = true
    }

    /// Render interleaved/mono float frames on the real-time audio render thread.
    public func render(into output: UnsafeMutablePointer<Float>, frameCount: Int) {
        lock.lock()
        defer { lock.unlock() }

        let sr = sampleRate
        let twoPi = 2.0 * Double.pi

        for i in 0..<frameCount {
            var sample: Double = 0.0

            // 1. Pitch Fork continuous warm tone (fundamental + gentle 2nd & 3rd partials)
            let targetGain = pitchForkActive ? 0.24 : 0.0
            pitchForkGain += (targetGain - pitchForkGain) * 0.0025
            if pitchForkGain > 0.0001 {
                let inc = twoPi * pitchForkTargetFreq / sr
                pitchForkPhase += inc
                if pitchForkPhase >= twoPi { pitchForkPhase -= twoPi }
                let tone = 0.78 * sin(pitchForkPhase)
                    + 0.16 * sin(2.0 * pitchForkPhase)
                    + 0.06 * sin(3.0 * pitchForkPhase)
                sample += tone * pitchForkGain
            }

            // 2. Karplus-Strong plucked string decay
            if ksActiveSamplesRemaining > 0 && !ksBuffer.isEmpty {
                let len = ksBuffer.count
                let nextIdx = (ksIndex + 1) % len
                let cur = ksBuffer[ksIndex]
                let nxt = ksBuffer[nextIdx]
                let filtered = ksDamping * 0.5 * (cur + nxt)
                ksBuffer[ksIndex] = filtered
                ksIndex = nextIdx
                ksActiveSamplesRemaining -= 1

                let fadeOut = ksActiveSamplesRemaining < 2000
                    ? Double(ksActiveSamplesRemaining) / 2000.0
                    : 1.0
                sample += Double(cur) * 0.42 * fadeOut
            }

            // 3. In-Tune confirmation chime (warm major triad harmonic ping)
            if chimeActive {
                let t = Double(chimeSamplesElapsed) / sr
                let env1 = exp(-t * 10.5) * min(1.0, t / 0.006)
                let env2 = t > 0.065 ? exp(-(t - 0.065) * 9.0) * min(1.0, (t - 0.065) / 0.006) : 0.0
                let ping1 = sin(twoPi * 880.0 * t) * 0.65 + sin(twoPi * 1760.0 * t) * 0.20
                let ping2 = sin(twoPi * 1318.51 * t) * 0.65 + sin(twoPi * 2637.02 * t) * 0.18
                sample += (ping1 * env1 + ping2 * env2) * 0.22

                chimeSamplesElapsed += 1
                if chimeSamplesElapsed >= chimeTotalSamples {
                    chimeActive = false
                }
            }

            // Soft clip safety
            output[i] = Float(tanh(sample))
        }
    }
}
