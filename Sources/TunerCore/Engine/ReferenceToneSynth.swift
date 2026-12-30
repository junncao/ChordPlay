import Foundation
import AVFoundation

/// Real-time audio synthesizer providing:
/// 1. 6-Voice Polyphonic Karplus-Strong acoustic guitar engine (single plucks, realistic staggered chord strums & arpeggios!)
/// 2. Warm harmonic Pitch Fork / Tone Generator (Soundcorset continuous reference tone)
/// 3. Pleasant bell-like In-Tune Lock Chime (GuitarTuna confirmation sound)
public final class ReferenceToneSynth: @unchecked Sendable {
    private struct PluckVoice {
        var buffer: [Float] = []
        var index: Int = 0
        var delaySamplesBeforeStart: Int = 0
        var activeSamplesRemaining: Int = 0
        var damping: Float = 0.996
        var gain: Double = 0.36
    }

    private let lock = NSLock()
    private var sampleRate: Double = 48_000

    // Pitch Fork continuous oscillator state
    private var pitchForkActive: Bool = false
    private var pitchForkTargetFreq: Double = 440.0
    private var pitchForkPhase: Double = 0.0
    private var pitchForkGain: Double = 0.0

    // Polyphonic Karplus-Strong voices (up to 8 concurrent strings for smooth chord strums & overlapping taps)
    private var voices: [PluckVoice] = []
    private let maxVoices = 8

    // In-Tune Chime state (dual harmonic bell ping)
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

    /// Trigger a single realistic Karplus-Strong plucked string note (GuitarTuna peg tap or fretboard dot tap).
    public func playPluck(frequencyHz: Double, durationSeconds: Double = 2.0) {
        lock.lock()
        defer { lock.unlock() }
        let v = makeVoice(frequencyHz: frequencyHz, delaySeconds: 0.0, durationSeconds: durationSeconds, gain: 0.42)
        appendVoice(v)
    }

    /// Trigger a realistic multi-string acoustic guitar strum or arpeggio!
    /// - Parameters:
    ///   - frequenciesHz: Sounding string frequencies ordered bass -> treble.
    ///   - staggerSeconds: Inter-string delay (~0.026s for natural downstroke strum, ~0.115s for arpeggio).
    public func playStrum(
        frequenciesHz: [Double],
        staggerSeconds: Double = 0.026,
        durationSeconds: Double = 2.4
    ) {
        guard !frequenciesHz.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }

        // Clear older chord voices cleanly so rapid re-strums never muddy together
        voices.removeAll(keepingCapacity: true)
        let perVoiceGain = min(0.32, 0.78 / sqrt(Double(frequenciesHz.count)))
        for (idx, hz) in frequenciesHz.prefix(maxVoices).enumerated() {
            let v = makeVoice(
                frequencyHz: hz,
                delaySeconds: Double(idx) * staggerSeconds,
                durationSeconds: durationSeconds,
                gain: perVoiceGain
            )
            voices.append(v)
        }
    }

    /// Trigger the GuitarTuna-style pleasant "In Tune!" confirmation chime.
    public func playInTuneChime() {
        lock.lock()
        defer { lock.unlock() }
        chimeSamplesElapsed = 0
        chimeTotalSamples = Int(sampleRate * 0.42)
        chimeActive = true
    }

    /// Render mono float frames on the real-time audio render thread.
    public func render(into output: UnsafeMutablePointer<Float>, frameCount: Int) {
        lock.lock()
        defer { lock.unlock() }

        let sr = sampleRate
        let twoPi = 2.0 * Double.pi

        for i in 0..<frameCount {
            var sample: Double = 0.0

            // 1. Pitch Fork continuous warm tone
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

            // 2. Polyphonic Karplus-Strong guitar voices
            for vIdx in voices.indices {
                if voices[vIdx].delaySamplesBeforeStart > 0 {
                    voices[vIdx].delaySamplesBeforeStart -= 1
                    continue
                }
                guard voices[vIdx].activeSamplesRemaining > 0 && !voices[vIdx].buffer.isEmpty else {
                    continue
                }
                let len = voices[vIdx].buffer.count
                let curIdx = voices[vIdx].index
                let nextIdx = (curIdx + 1) % len
                let cur = voices[vIdx].buffer[curIdx]
                let nxt = voices[vIdx].buffer[nextIdx]
                let filtered = voices[vIdx].damping * 0.5 * (cur + nxt)
                voices[vIdx].buffer[curIdx] = filtered
                voices[vIdx].index = nextIdx
                voices[vIdx].activeSamplesRemaining -= 1

                let rem = voices[vIdx].activeSamplesRemaining
                let fadeOut = rem < 2400 ? Double(rem) / 2400.0 : 1.0
                sample += Double(cur) * voices[vIdx].gain * fadeOut
            }

            // 3. In-Tune confirmation chime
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

            // Soft limiter preventing clipping during full 6-string strums
            output[i] = Float(tanh(sample))
        }

        // Prune finished voices outside sample loop
        if voices.contains(where: { $0.delaySamplesBeforeStart == 0 && $0.activeSamplesRemaining == 0 }) {
            voices.removeAll { $0.delaySamplesBeforeStart == 0 && $0.activeSamplesRemaining == 0 }
        }
    }

    // MARK: - Helpers

    private func makeVoice(
        frequencyHz: Double,
        delaySeconds: Double,
        durationSeconds: Double,
        gain: Double
    ) -> PluckVoice {
        let freq = max(35.0, min(2_200.0, frequencyHz))
        let delayLen = max(16, Int(round(sampleRate / freq)))
        var buf = [Float](repeating: 0, count: delayLen)

        // Warm phosphor-bronze acoustic string excitation: low-passed burst + subtle fundamental seed
        var prev: Float = 0
        for i in 0..<delayLen {
            let white = Float.random(in: -1.0...1.0)
            let filtered = 0.50 * white + 0.50 * prev
            prev = filtered
            let phase = 2.0 * Double.pi * Double(i) / Double(delayLen)
            buf[i] = 0.62 * filtered + 0.38 * Float(sin(phase))
        }
        let mean = buf.reduce(0, +) / Float(delayLen)
        for i in 0..<delayLen { buf[i] -= mean }

        let damping: Float = freq < 140 ? 0.9978 : (freq < 260 ? 0.9964 : 0.9952)
        return PluckVoice(
            buffer: buf,
            index: 0,
            delaySamplesBeforeStart: max(0, Int(sampleRate * delaySeconds)),
            activeSamplesRemaining: Int(sampleRate * durationSeconds),
            damping: damping,
            gain: gain
        )
    }

    private func appendVoice(_ voice: PluckVoice) {
        if voices.count >= maxVoices {
            voices.removeFirst()
        }
        voices.append(voice)
    }
}
