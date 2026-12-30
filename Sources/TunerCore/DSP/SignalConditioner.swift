import Foundation
import Accelerate

/// Output metrics of pre-conditioning an audio frame.
public struct ConditionedFrameInfo: Sendable {
    /// Linear RMS amplitude of the conditioned frame.
    public let rms: Float
    /// Signal level in dBFS (typically -96 dB to 0 dB).
    public let rmsDB: Double
    /// Current adaptive ambient noise floor in dBFS.
    public let noiseFloorDB: Double
    /// True if signal passes the adaptive noise gate.
    public let passesGate: Bool
    /// True if a sharp pluck/note attack onset was just detected.
    public let isOnset: Bool
    /// True during the brief post-onset transient blanking window (pick strike chaos).
    public let isInTransientBlanking: Bool
    /// True when short-term signal energy is smoothly decaying (helps causal pYIN reject decay-tail hum jumps).
    public let isDecaying: Bool
}

/// Stage 1 & 2 of the DSP pipeline:
/// - Band-limiting (Butterworth HPF + LPF) to strip DC/rumble and pick-scratch hiss
/// - RMS & dBFS metering via Accelerate (`vDSP_rmsqv`)
/// - Adaptive noise floor tracking (GuitarTuna-style background noise rejection)
/// - Pluck onset & transient blanking detection
public final class SignalConditioner {
    public struct Configuration: Sendable {
        public var sampleRate: Double
        public var highPassHz: Double
        public var lowPassHz: Double
        /// Minimum fixed gate in dBFS (quiet studio room).
        public var baseGateDB: Double
        /// Margin above estimated ambient noise floor required to open gate (dB).
        public var adaptiveMarginDB: Double
        /// Enable adaptive ambient noise floor tracking.
        public var adaptiveNoiseSuppression: Bool
        /// Ratio of current RMS to previous RMS that triggers a new pluck onset.
        public var onsetEnergyRatio: Float
        /// Duration (in frames) to blank chaotic pick-strike transient right after onset.
        public var transientBlankingFrames: Int

        public init(
            sampleRate: Double = 48_000,
            highPassHz: Double = 32.0,
            lowPassHz: Double = 3_600.0,
            baseGateDB: Double = -54.0,
            adaptiveMarginDB: Double = 2.2,
            adaptiveNoiseSuppression: Bool = true,
            onsetEnergyRatio: Float = 2.35,
            transientBlankingFrames: Int = 1
        ) {
            self.sampleRate = sampleRate
            self.highPassHz = highPassHz
            self.lowPassHz = lowPassHz
            self.baseGateDB = baseGateDB
            self.adaptiveMarginDB = adaptiveMarginDB
            self.adaptiveNoiseSuppression = adaptiveNoiseSuppression
            self.onsetEnergyRatio = onsetEnergyRatio
            self.transientBlankingFrames = transientBlankingFrames
        }
    }

    public private(set) var config: Configuration
    private var hpf: BiquadFilter
    private var lpf: BiquadFilter

    private var noiseFloorRMS: Double = 0.0005 // ~ -66 dBFS initial
    private var previousRMS: Float = 0.0
    private var smoothedRMS: Float = 0.0
    private var blankingCountdown: Int = 0
    private var consecutiveQuietFrames: Int = 0

    public init(config: Configuration = Configuration()) {
        self.config = config
        self.hpf = BiquadFilter.highPass(cutoffHz: config.highPassHz, sampleRate: config.sampleRate)
        self.lpf = BiquadFilter.lowPass(cutoffHz: config.lowPassHz, sampleRate: config.sampleRate)
    }

    public func reconfigure(_ newConfig: Configuration) {
        let filterChanged = newConfig.sampleRate != config.sampleRate
            || newConfig.highPassHz != config.highPassHz
            || newConfig.lowPassHz != config.lowPassHz
        config = newConfig
        if filterChanged {
            hpf = BiquadFilter.highPass(cutoffHz: config.highPassHz, sampleRate: config.sampleRate)
            lpf = BiquadFilter.lowPass(cutoffHz: config.lowPassHz, sampleRate: config.sampleRate)
        }
    }

    public func reset() {
        hpf.reset()
        lpf.reset()
        noiseFloorRMS = 0.0005
        previousRMS = 0.0
        smoothedRMS = 0.0
        blankingCountdown = 0
        consecutiveQuietFrames = 0
    }

    /// Filter a continuous chunk of incoming samples in-place (for ring buffer ingestion).
    public func filterStream(_ samples: UnsafeMutablePointer<Float>, count: Int) {
        guard count > 0 else { return }
        hpf.processBuffer(input: samples, output: samples, count: count)
        lpf.processBuffer(input: samples, output: samples, count: count)
    }

    /// Analyze a conditioned window (or recent hop slice) for RMS, adaptive gate, and pluck onset.
    /// - Parameters:
    ///   - window: Full analysis frame (e.g. 4096 samples)
    ///   - recentHopCount: Number of newest samples at the end of `window` used for fast onset detection (e.g. 512 or 1024)
    ///   - lastFrameWasTonal: Feedback from pitch detector so sustained musical tones never inflate the ambient noise floor.
    public func analyzeFrame(
        _ window: [Float],
        recentHopCount: Int = 1024,
        lastFrameWasTonal: Bool = false
    ) -> ConditionedFrameInfo {
        let count = window.count
        guard count > 0 else {
            return ConditionedFrameInfo(
                rms: 0,
                rmsDB: -96,
                noiseFloorDB: -66,
                passesGate: false,
                isOnset: false,
                isInTransientBlanking: false,
                isDecaying: false
            )
        }

        // Compute overall window RMS using Accelerate
        var fullRMS: Float = 0
        vDSP_rmsqv(window, 1, &fullRMS, vDSP_Length(count))

        // Compute recent-hop RMS for crisp onset detection
        let hopLen = min(max(recentHopCount, 128), count)
        var hopRMS: Float = 0
        window.withUnsafeBufferPointer { ptr in
            if let base = ptr.baseAddress {
                vDSP_rmsqv(base.advanced(by: count - hopLen), 1, &hopRMS, vDSP_Length(hopLen))
            }
        }

        let effectiveRMS = max(fullRMS, hopRMS * 0.85)
        let rmsDB = Self.amplitudeToDB(Double(effectiveRMS))

        // Detect sharp pluck onset when recent hop jumps significantly above previous hop
        let minOnsetAmplitude: Float = 0.0035 // ~ -49 dBFS
        let isOnset: Bool
        if hopRMS > minOnsetAmplitude && previousRMS > 0 && hopRMS > previousRMS * config.onsetEnergyRatio {
            isOnset = true
            blankingCountdown = config.transientBlankingFrames
        } else if hopRMS > minOnsetAmplitude && previousRMS < 0.0008 {
            isOnset = true
            blankingCountdown = config.transientBlankingFrames
        } else {
            isOnset = false
        }

        let inBlanking = blankingCountdown > 0
        if blankingCountdown > 0 {
            blankingCountdown -= 1
        }

        // Adaptive noise floor tracking:
        // Only adapt upward when signal is non-tonal (room chatter/AC fan) and steady;
        // always allow downward relaxation when room becomes quieter.
        if config.adaptiveNoiseSuppression {
            let currentD = Double(hopRMS)
            if !lastFrameWasTonal && !isOnset {
                consecutiveQuietFrames += 1
                if currentD < noiseFloorRMS {
                    // Fast decay toward quieter floor
                    noiseFloorRMS = 0.88 * noiseFloorRMS + 0.12 * currentD
                } else if consecutiveQuietFrames > 6 {
                    // Slow rise toward persistent ambient noise floor, capped at -22 dBFS
                    let capped = min(currentD, 0.08)
                    noiseFloorRMS = 0.96 * noiseFloorRMS + 0.04 * capped
                }
            } else {
                consecutiveQuietFrames = 0
                if currentD < noiseFloorRMS {
                    noiseFloorRMS = 0.95 * noiseFloorRMS + 0.05 * currentD
                }
            }
        }

        let noiseFloorDB = Self.amplitudeToDB(noiseFloorRMS)
        let effectiveGateDB: Double
        if config.adaptiveNoiseSuppression {
            // Require signal to clear both fixed floor and adaptive floor + margin
            // Cap adaptive threshold so very loud room noise still lets a close guitar pluck through
            let adaptiveGate = min(noiseFloorDB + config.adaptiveMarginDB, -18.0)
            effectiveGateDB = max(config.baseGateDB, adaptiveGate)
        } else {
            effectiveGateDB = config.baseGateDB
        }

        // True when energy is falling OR sitting flat on the noise floor (not a fresh rising pluck)
        let isDecaying = !isOnset && smoothedRMS > 0 && hopRMS <= smoothedRMS * 1.04
        smoothedRMS = smoothedRMS == 0 ? hopRMS : (0.75 * smoothedRMS + 0.25 * hopRMS)
        previousRMS = hopRMS

        return ConditionedFrameInfo(
            rms: effectiveRMS,
            rmsDB: rmsDB,
            noiseFloorDB: noiseFloorDB,
            passesGate: rmsDB >= effectiveGateDB,
            isOnset: isOnset,
            isInTransientBlanking: inBlanking,
            isDecaying: isDecaying
        )
    }

    @inline(__always)
    public static func amplitudeToDB(_ amplitude: Double) -> Double {
        guard amplitude > 1e-6 else { return -96.0 }
        return max(-96.0, 20.0 * log10(amplitude))
    }
}
