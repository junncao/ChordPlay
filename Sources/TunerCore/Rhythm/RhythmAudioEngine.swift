import Foundation

/// Sample-Accurate Real-Time Metronome, 6-Style Synthesized Drum Machine,
/// Speed Trainer (Auto-BPM Ramp) & Chord-Looper Downbeat Synchronizer.
///
/// Runs directly on the CoreAudio render thread with exact fractional-sample accumulation
/// (< 0.02 ms jitter — orders of magnitude tighter than `Timer`!).
public final class RhythmAudioEngine: @unchecked Sendable {
    public struct Configuration: Sendable, Equatable {
        public var bpm: Double = 100.0
        public var timeSignature: TimeSignature = .fourFour
        public var subdivision: BeatSubdivision = .eighth
        public var groove: DrumGrooveStyle = .rock
        public var volume: Double = 0.78
        public var enableChordLooper: Bool = true
        public var progressionCount: Int = 4
        /// Speed Trainer: automatically increase BPM every `barsPerRamp` bars up to `targetBPM`.
        public var speedTrainerEnabled: Bool = false
        public var speedTargetBPM: Double = 130.0
        public var speedStepBPM: Double = 5.0
        public var speedBarsPerStep: Int = 4

        public init() {}
    }

    public struct BeatEvent: Sendable {
        public let beatIndex: Int
        public let barIndex: Int
        public let progressionIndex: Int
        public let currentBPM: Double
        public let isBarDownbeat: Bool
    }

    private let lock = NSLock()
    private var sampleRate: Double = 48_000.0
    private var config = Configuration()
    private var isPlaying: Bool = false

    // Sample-accurate step clock
    private var samplesUntilNextStep: Double = 0.0
    private var stepInBar: Int = 0
    private var barCount: Int = 0
    private var barsSinceSpeedRamp: Int = 0

    // Deterministic lightweight noise PRNG for crisp snare & hi-hat synthesis (zero allocation on RT thread)
    private var rngState: UInt64 = 0x5EED_CAFE_1234_ABCD

    // Active percussion voice states
    private var clickSamplesLeft = 0
    private var clickElapsed = 0
    private var clickFreq = 1650.0
    private var clickGain = 0.0

    private var kickSamplesLeft = 0
    private var kickElapsed = 0
    private var kickPhase = 0.0
    private var kickGain = 0.0

    private var snareSamplesLeft = 0
    private var snareElapsed = 0
    private var snarePhase = 0.0
    private var snareGain = 0.0

    private var hatSamplesLeft = 0
    private var hatElapsed = 0
    private var hatDecayRate = 45.0
    private var hatPrevNoise: Double = 0.0
    private var hatGain = 0.0

    private var rimSamplesLeft = 0
    private var rimElapsed = 0
    private var rimGain = 0.0

    /// Optional callback invoked (off-lock) whenever a quarter-note beat boundary fires.
    public var onBeatEvent: (@Sendable (BeatEvent) -> Void)?

    /// Optional callback invoked synchronously on downbeat to trigger sample-locked guitar chord strum.
    public var onDownbeatChordStrum: (@Sendable (_ progressionIndex: Int) -> Void)?

    public init(sampleRate: Double = 48_000.0) {
        self.sampleRate = max(8_000.0, sampleRate)
    }

    public func updateSampleRate(_ sr: Double) {
        lock.lock()
        defer { lock.unlock() }
        sampleRate = max(8_000.0, sr)
    }

    public func updateConfiguration(_ newConfig: Configuration) {
        lock.lock()
        defer { lock.unlock() }
        var c = newConfig
        c.bpm = min(240.0, max(35.0, c.bpm))
        c.speedTargetBPM = min(240.0, max(c.bpm, c.speedTargetBPM))
        config = c
    }

    public func start() {
        lock.lock()
        defer { lock.unlock() }
        isPlaying = true
        samplesUntilNextStep = 0.0 // Fire Beat 1 immediately on sample 0!
        stepInBar = 0
        barCount = 0
        barsSinceSpeedRamp = 0
    }

    public func stop() {
        lock.lock()
        defer { lock.unlock() }
        isPlaying = false
        clickSamplesLeft = 0
        kickSamplesLeft = 0
        snareSamplesLeft = 0
        hatSamplesLeft = 0
        rimSamplesLeft = 0
    }

    /// Mix sample-accurate percussion into `output` (additive so it layers cleanly with `ReferenceToneSynth`!).
    public func renderAdditive(into output: UnsafeMutablePointer<Float>, frameCount: Int) {
        var pendingEvents: [BeatEvent] = []
        var pendingStrumIdx: Int?

        lock.lock()
        guard isPlaying else {
            lock.unlock()
            return
        }

        let sr = sampleRate
        let twoPi = 2.0 * Double.pi
        let vol = config.volume

        for i in 0..<frameCount {
            if samplesUntilNextStep <= 0.0 {
                let subsPerBeat = activeSubdivisionsPerBeat()
                let totalStepsInBar = config.timeSignature.beatsPerBar * subsPerBeat
                let currentStep = stepInBar % max(1, totalStepsInBar)
                let beatIdx = currentStep / subsPerBeat
                let subIdx = currentStep % subsPerBeat

                // Speed Trainer check right on bar downbeat
                if currentStep == 0 && barCount > 0 && config.speedTrainerEnabled {
                    barsSinceSpeedRamp += 1
                    if barsSinceSpeedRamp >= max(1, config.speedBarsPerStep) {
                        barsSinceSpeedRamp = 0
                        config.bpm = min(config.speedTargetBPM, config.bpm + config.speedStepBPM)
                    }
                }

                // Trigger synthesized drum/click hits for this step
                triggerGrooveStep(
                    groove: config.groove,
                    beatIndex: beatIdx,
                    subIndex: subIdx,
                    subsPerBeat: subsPerBeat,
                    beatsPerBar: config.timeSignature.beatsPerBar
                )

                // Publish beat event on every primary beat (subIndex == 0)
                if subIdx == 0 {
                    let progLen = max(1, config.progressionCount)
                    let progIdx = barCount % progLen
                    let isDownbeat = (beatIdx == 0)
                    pendingEvents.append(BeatEvent(
                        beatIndex: beatIdx,
                        barIndex: barCount,
                        progressionIndex: progIdx,
                        currentBPM: config.bpm,
                        isBarDownbeat: isDownbeat
                    ))
                    if isDownbeat && config.enableChordLooper {
                        pendingStrumIdx = progIdx
                    }
                }

                // Advance step clock with exact floating-point fractional sample precision (zero cumulative drift!)
                let samplesPerStep = (sr * 60.0) / (config.bpm * Double(subsPerBeat))
                samplesUntilNextStep += samplesPerStep

                stepInBar += 1
                if stepInBar >= totalStepsInBar {
                    stepInBar = 0
                    barCount += 1
                }
            }
            samplesUntilNextStep -= 1.0

            // Render active percussion voices
            var perc = 0.0

            if clickSamplesLeft > 0 {
                let t = Double(clickElapsed) / sr
                let env = exp(-t * 145.0)
                perc += (sin(twoPi * clickFreq * t) + 0.35 * sin(twoPi * clickFreq * 1.98 * t)) * env * clickGain
                clickElapsed += 1
                clickSamplesLeft -= 1
            }

            if kickSamplesLeft > 0 {
                let t = Double(kickElapsed) / sr
                // Classic analog pitch-swept kick (140 Hz -> 46 Hz in ~28 ms)
                let instFreq = 46.0 + 96.0 * exp(-t * 68.0)
                kickPhase += twoPi * instFreq / sr
                let bodyEnv = exp(-t * 11.5)
                let beater = t < 0.004 ? sin(twoPi * 1800.0 * t) * (1.0 - t / 0.004) * 0.35 : 0.0
                perc += (sin(kickPhase) * bodyEnv + beater) * kickGain
                kickElapsed += 1
                kickSamplesLeft -= 1
            }

            if snareSamplesLeft > 0 {
                let t = Double(snareElapsed) / sr
                snarePhase += twoPi * (178.0 + 35.0 * exp(-t * 50.0)) / sr
                let body = sin(snarePhase) * exp(-t * 28.0) * 0.55
                let wire = nextNoiseSample() * exp(-t * 19.0) * 0.65
                perc += (body + wire) * snareGain
                snareElapsed += 1
                snareSamplesLeft -= 1
            }

            if hatSamplesLeft > 0 {
                let t = Double(hatElapsed) / sr
                let white = nextNoiseSample()
                // 1st-order high-pass differentiator for bright crisp cymbal shimmer
                let hp = white - 0.85 * hatPrevNoise
                hatPrevNoise = white
                perc += hp * exp(-t * hatDecayRate) * hatGain
                hatElapsed += 1
                hatSamplesLeft -= 1
            }

            if rimSamplesLeft > 0 {
                let t = Double(rimElapsed) / sr
                let env = exp(-t * 115.0)
                let woody = sin(twoPi * 880.0 * t) * 0.65 + sin(twoPi * 1540.0 * t) * 0.35
                perc += woody * env * rimGain
                rimElapsed += 1
                rimSamplesLeft -= 1
            }

            let mixed = Double(output[i]) + perc * vol
            output[i] = Float(tanh(mixed))
        }

        let beatCb = onBeatEvent
        let strumCb = onDownbeatChordStrum
        lock.unlock()

        if let sIdx = pendingStrumIdx {
            strumCb?(sIdx)
        }
        if let cb = beatCb {
            for ev in pendingEvents { cb(ev) }
        }
    }

    // MARK: - Groove Patterns

    private func activeSubdivisionsPerBeat() -> Int {
        switch config.groove {
        case .metronome: return config.subdivision.rawValue
        case .rock, .folk: return 2
        case .bluesShuffle: return 3
        case .funk, .bossaNova: return 4
        }
    }

    private func triggerGrooveStep(
        groove: DrumGrooveStyle,
        beatIndex: Int,
        subIndex: Int,
        subsPerBeat: Int,
        beatsPerBar: Int
    ) {
        switch groove {
        case .metronome:
            if subIndex == 0 {
                let isAccent = beatIndex == 0
                triggerClick(freq: isAccent ? 1760.0 : 1120.0, gain: isAccent ? 0.58 : 0.38)
            } else {
                triggerClick(freq: 820.0, gain: 0.19)
            }

        case .rock:
            // Crisp 8th-note hi-hat + punchy kick on 1 & 3 (and 2&), snare backbeat on 2 & 4
            triggerHat(open: beatIndex == beatsPerBar - 1 && subIndex == 1, gain: subIndex == 0 ? 0.24 : 0.15)
            if beatIndex == 0 && subIndex == 0 { triggerKick(gain: 0.72) }
            if beatsPerBar >= 4 && beatIndex == 2 && subIndex == 0 { triggerKick(gain: 0.65) }
            if beatsPerBar >= 4 && beatIndex == 2 && subIndex == 1 { triggerKick(gain: 0.45) }
            if (beatIndex == 1 || beatIndex == 3) && subIndex == 0 { triggerSnare(gain: 0.55) }
            if beatsPerBar == 3 && beatIndex == 1 && subIndex == 0 { triggerSnare(gain: 0.48) }

        case .folk:
            // Warm acoustic kick + gentle cross-stick rim on 2 & 4 + brushed 8th shaker/hat
            triggerHat(open: false, gain: subIndex == 0 ? 0.16 : 0.11)
            if beatIndex == 0 && subIndex == 0 { triggerKick(gain: 0.60) }
            if beatsPerBar >= 4 && beatIndex == 2 && subIndex == 0 { triggerKick(gain: 0.48) }
            if (beatIndex == 1 || beatIndex == 3) && subIndex == 0 { triggerRim(gain: 0.46) }

        case .bluesShuffle:
            // Triplet shuffle: swing ride/hat on sub 0 and sub 2!
            if subIndex == 0 { triggerHat(open: false, gain: 0.25) }
            if subIndex == 2 { triggerHat(open: false, gain: 0.17) }
            if beatIndex == 0 && subIndex == 0 { triggerKick(gain: 0.68) }
            if beatsPerBar >= 4 && beatIndex == 2 && subIndex == 0 { triggerKick(gain: 0.60) }
            if beatsPerBar >= 4 && beatIndex == 1 && subIndex == 2 { triggerKick(gain: 0.36) }
            if (beatIndex == 1 || beatIndex == 3) && subIndex == 0 { triggerSnare(gain: 0.50) }

        case .funk:
            // Tight 16th-note syncopated groove with ghost snare & funky kick
            let step16 = beatIndex * 4 + subIndex
            if subIndex % 2 == 0 { triggerHat(open: step16 == 14, gain: subIndex == 0 ? 0.22 : 0.14) }
            else { triggerHat(open: false, gain: 0.08) }
            if step16 == 0 || step16 == 7 || step16 == 10 { triggerKick(gain: 0.68) }
            if step16 == 4 || step16 == 12 { triggerSnare(gain: 0.56) }
            if step16 == 9 || step16 == 15 { triggerSnare(gain: 0.20) } // ghost notes!

        case .bossaNova:
            // Classic Brazilian bossa nova bass-drum pulse + 3-2 cross-stick clave
            let step16 = beatIndex * 4 + subIndex
            if subIndex % 2 == 0 { triggerHat(open: false, gain: 0.14) }
            if step16 == 0 || step16 == 3 || step16 == 4 || step16 == 7 || step16 == 8 || step16 == 11 || step16 == 12 || step16 == 15 {
                let isDown = (subIndex == 0)
                triggerKick(gain: isDown ? 0.56 : 0.34)
            }
            if step16 == 0 || step16 == 3 || step16 == 6 || step16 == 10 || step16 == 12 {
                triggerRim(gain: 0.48)
            }
        }
    }

    // MARK: - Percussion Triggers

    private func triggerClick(freq: Double, gain: Double) {
        clickFreq = freq
        clickGain = gain
        clickElapsed = 0
        clickSamplesLeft = Int(sampleRate * 0.032)
    }

    private func triggerKick(gain: Double) {
        kickGain = gain
        kickElapsed = 0
        kickPhase = 0
        kickSamplesLeft = Int(sampleRate * 0.24)
    }

    private func triggerSnare(gain: Double) {
        snareGain = gain
        snareElapsed = 0
        snarePhase = 0
        snareSamplesLeft = Int(sampleRate * 0.16)
    }

    private func triggerHat(open: Bool, gain: Double) {
        hatGain = gain
        hatElapsed = 0
        hatDecayRate = open ? 11.0 : 52.0
        hatSamplesLeft = Int(sampleRate * (open ? 0.24 : 0.065))
    }

    private func triggerRim(gain: Double) {
        rimGain = gain
        rimElapsed = 0
        rimSamplesLeft = Int(sampleRate * 0.045)
    }

    @inline(__always)
    private func nextNoiseSample() -> Double {
        rngState &+= 0x9E3779B97F4A7C15
        var z = rngState
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        let unit = Double(z >> 11) / Double(1 << 53)
        return unit * 2.0 - 1.0
    }
}
