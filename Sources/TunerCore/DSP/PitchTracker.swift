import Foundation

/// Stage 4 of the DSP pipeline:
/// Temporal pitch stabilization combining:
/// 1. Rolling median filter (eliminates single-frame octave spikes / transient outliers)
/// 2. Adaptive One-Euro-style low-pass smoothing (fast snap when turning tuning peg or switching strings,
///    rock-solid zero-jitter damping when near steady pitch)
/// 3. Instant reset on pluck onset or large string jump (> 1.5 semitones sustained for 2 frames)
public final class PitchTracker {
    public struct Configuration: Sendable {
        /// Rolling median window size (odd integer, e.g. 3 or 5).
        public var medianWindow: Int
        /// Base smoothing alpha at steady state (smaller = smoother needle, e.g. 0.22).
        public var minSmoothingAlpha: Double
        /// Fast smoothing alpha during rapid pitch movement / peg turning (e.g. 0.78).
        public var maxSmoothingAlpha: Double
        /// Velocity scale in cents/frame where smoothing transitions from smooth to fast.
        public var velocitySensitivityCents: Double
        /// Number of consecutive invalid frames before releasing the active note.
        public var maxHoldFrames: Int

        public init(
            medianWindow: Int = 3,
            minSmoothingAlpha: Double = 0.24,
            maxSmoothingAlpha: Double = 0.80,
            velocitySensitivityCents: Double = 14.0,
            maxHoldFrames: Int = 5
        ) {
            self.medianWindow = max(1, medianWindow)
            self.minSmoothingAlpha = minSmoothingAlpha
            self.maxSmoothingAlpha = maxSmoothingAlpha
            self.velocitySensitivityCents = velocitySensitivityCents
            self.maxHoldFrames = maxHoldFrames
        }
    }

    public struct TrackedPitch: Sendable, Equatable {
        public let frequencyHz: Double
        public let rawFrequencyHz: Double
        public let clarity: Double
        public let stabilityCents: Double
        public let inharmonicityB: Double
        public let isHeld: Bool
    }

    public var config: Configuration

    private var recentRawFreqs: [Double] = []
    private var smoothedMidi: Double?
    private var lastRawFreq: Double?
    private var lastClarity: Double = 0
    private var smoothedInharmonicityB: Double = 0
    private var missedFrames: Int = 0
    private var jumpConfirmCount: Int = 0
    private var pendingJumpMidi: Double?
    private var pendingAcquireMidi: Double?
    private var recentDeviationHistory: [Double] = []

    public init(config: Configuration = Configuration()) {
        self.config = config
    }

    public func reset() {
        recentRawFreqs.removeAll(keepingCapacity: true)
        smoothedMidi = nil
        lastRawFreq = nil
        lastClarity = 0
        smoothedInharmonicityB = 0
        missedFrames = 0
        jumpConfirmCount = 0
        pendingJumpMidi = nil
        pendingAcquireMidi = nil
        recentDeviationHistory.removeAll(keepingCapacity: true)
    }

    /// Called immediately when `SignalConditioner` detects a fresh pluck onset.
    /// Clears smoothing inertia so switching strings responds in < 50 ms.
    public func notifyOnset() {
        recentRawFreqs.removeAll(keepingCapacity: true)
        smoothedMidi = nil
        jumpConfirmCount = 0
        pendingJumpMidi = nil
        pendingAcquireMidi = nil
        recentDeviationHistory.removeAll(keepingCapacity: true)
    }

    /// Last confirmed stable frequency (used as mild continuity hint for Stage 3).
    public var currentFrequencyHz: Double? {
        guard let m = smoothedMidi else { return nil }
        return Self.midiToFrequency(m)
    }

    /// Feed a new frame's raw pitch estimate (or `nil` if gated/unvoiced).
    /// - Parameter isDecaying: True when signal RMS is falling monotonically (no fresh pluck/energy rise),
    ///   preventing late-sustain harmonic or mains-hum jumps when a string fades into room noise.
    public func update(estimate: PitchEstimate?, isDecaying: Bool = false) -> TrackedPitch? {
        guard let est = estimate else {
            missedFrames += 1
            if missedFrames > config.maxHoldFrames {
                reset()
                return nil
            }
            if let m = smoothedMidi, let raw = lastRawFreq {
                return TrackedPitch(
                    frequencyHz: Self.midiToFrequency(m),
                    rawFrequencyHz: raw,
                    clarity: lastClarity * 0.85,
                    stabilityCents: computeStabilityCents(),
                    inharmonicityB: smoothedInharmonicityB,
                    isHeld: true
                )
            }
            return nil
        }

        let incomingMidi = Self.frequencyToMidi(est.frequencyHz)

        // Decay-tail anti-glitch guard:
        // 1) While a locked string is decaying (no fresh onset), a sudden jump > 1.5 semitones is a dying-tail artifact.
        // 2) Even if noise floor ripple makes RMS briefly flat, never let a low-clarity (< 0.88) subharmonic
        //    (f0/2 = -12st, f0/3 = -19st, f0/4 = -24st) steal lock from an active note without a fresh pluck onset!
        if let currentMidi = smoothedMidi, abs(incomingMidi - currentMidi) > 1.5 {
            let drop = currentMidi - incomingMidi
            let isSubharmonicDrop = (abs(drop - 12.0) < 1.3 || abs(drop - 19.02) < 1.3 || abs(drop - 24.0) < 1.3)
                && est.clarity < 0.88
            if isDecaying || isSubharmonicDrop {
                missedFrames += 1
                if missedFrames > config.maxHoldFrames {
                    reset()
                    return nil
                }
                return TrackedPitch(
                    frequencyHz: Self.midiToFrequency(currentMidi),
                    rawFrequencyHz: lastRawFreq ?? Self.midiToFrequency(currentMidi),
                    clarity: lastClarity * 0.85,
                    stabilityCents: computeStabilityCents(),
                    inharmonicityB: smoothedInharmonicityB,
                    isHeld: true
                )
            }
        }

        missedFrames = 0

        // Note acquisition hysteresis from silence:
        // High-clarity real notes (>= 0.82) acquire immediately on Frame 1 (0 ms extra latency);
        // marginal low-clarity frames (< 0.82) require 2 consistent frames, and weak mains-hum-zone
        // detections (< 0.78 clarity in 46–64 Hz) are rejected so dying tails never re-lock onto 50/60 Hz hum.
        if smoothedMidi == nil {
            if est.frequencyHz >= 46.0 && est.frequencyHz <= 64.0 && est.clarity < 0.78 {
                pendingAcquireMidi = nil
                return nil
            }
            if est.clarity < 0.82 {
                if let pending = pendingAcquireMidi, abs(incomingMidi - pending) <= 1.0 {
                    pendingAcquireMidi = nil
                } else {
                    pendingAcquireMidi = incomingMidi
                    return nil
                }
            } else {
                pendingAcquireMidi = nil
            }
        } else {
            pendingAcquireMidi = nil
        }

        // Handle large pitch jumps (e.g., user plucked a different string without a huge RMS spike):
        // Require 2 consecutive frames in the new pitch neighborhood before snapping, preventing 1-frame glitches.
        if let currentMidi = smoothedMidi, abs(incomingMidi - currentMidi) > 1.5 {
            if let pending = pendingJumpMidi, abs(incomingMidi - pending) < 0.9 {
                jumpConfirmCount += 1
                if jumpConfirmCount >= 1 {
                    // Confirmed intentional string/note switch: snap immediately!
                    recentRawFreqs = [est.frequencyHz]
                    smoothedMidi = incomingMidi
                    pendingJumpMidi = nil
                    jumpConfirmCount = 0
                    recentDeviationHistory.removeAll(keepingCapacity: true)
                    lastRawFreq = est.frequencyHz
                    lastClarity = est.clarity
                    smoothedInharmonicityB = est.inharmonicityB
                    return TrackedPitch(
                        frequencyHz: est.frequencyHz,
                        rawFrequencyHz: est.frequencyHz,
                        clarity: est.clarity,
                        stabilityCents: 0,
                        inharmonicityB: smoothedInharmonicityB,
                        isHeld: false
                    )
                }
            } else {
                pendingJumpMidi = incomingMidi
                jumpConfirmCount = 0
            }
            // Hold current smoothed pitch for 1 frame while verifying jump
            return TrackedPitch(
                frequencyHz: Self.midiToFrequency(currentMidi),
                rawFrequencyHz: lastRawFreq ?? est.frequencyHz,
                clarity: lastClarity,
                stabilityCents: computeStabilityCents(),
                inharmonicityB: smoothedInharmonicityB,
                isHeld: true
            )
        } else {
            pendingJumpMidi = nil
            jumpConfirmCount = 0
        }

        // Rolling median filter (rejects isolated single-frame spikes)
        recentRawFreqs.append(est.frequencyHz)
        if recentRawFreqs.count > config.medianWindow {
            recentRawFreqs.removeFirst()
        }
        let sorted = recentRawFreqs.sorted()
        let medianFreq = sorted[sorted.count / 2]
        let medianMidi = Self.frequencyToMidi(medianFreq)

        // Adaptive One-Euro-style smoothing in logarithmic MIDI space (linear in cents!)
        let newSmoothedMidi: Double
        if let prev = smoothedMidi {
            let diffCents = abs(medianMidi - prev) * 100.0
            let speedFactor = min(1.0, diffCents / config.velocitySensitivityCents)
            let alpha = config.minSmoothingAlpha + (config.maxSmoothingAlpha - config.minSmoothingAlpha) * speedFactor
            newSmoothedMidi = prev + alpha * (medianMidi - prev)

            recentDeviationHistory.append(diffCents)
            if recentDeviationHistory.count > 8 {
                recentDeviationHistory.removeFirst()
            }
        } else {
            newSmoothedMidi = medianMidi
        }

        smoothedMidi = newSmoothedMidi
        lastRawFreq = est.frequencyHz
        lastClarity = est.clarity
        if est.inharmonicityB > 0 {
            smoothedInharmonicityB = smoothedInharmonicityB == 0
                ? est.inharmonicityB
                : (0.80 * smoothedInharmonicityB + 0.20 * est.inharmonicityB)
        }

        return TrackedPitch(
            frequencyHz: Self.midiToFrequency(newSmoothedMidi),
            rawFrequencyHz: est.frequencyHz,
            clarity: est.clarity,
            stabilityCents: computeStabilityCents(),
            inharmonicityB: smoothedInharmonicityB,
            isHeld: false
        )
    }

    private func computeStabilityCents() -> Double {
        guard !recentDeviationHistory.isEmpty else { return 0 }
        let sum = recentDeviationHistory.reduce(0, +)
        return sum / Double(recentDeviationHistory.count)
    }

    @inline(__always)
    public static func frequencyToMidi(_ hz: Double) -> Double {
        69.0 + 12.0 * log2(hz / 440.0)
    }

    @inline(__always)
    public static func midiToFrequency(_ midi: Double) -> Double {
        440.0 * pow(2.0, (midi - 69.0) / 12.0)
    }
}
