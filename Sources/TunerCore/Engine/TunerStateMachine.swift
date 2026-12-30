import Foundation

/// User-configurable tuner settings unifying GuitarTuna & Soundcorset capabilities.
public struct TunerSettings: Codable, Equatable, Sendable {
    public var displayMode: TunerDisplayMode = .headstock
    public var a4ReferenceHz: Double = 440.0
    public var accuracyMode: TunerAccuracyMode = .pro
    public var noteNamingStyle: NoteNamingStyle = .sharp
    public var temperament: Temperament = .equal12TET
    public var transposition: TranspositionPreset = .concertC
    /// GuitarTuna Auto Mode (true) vs Manual string lock (false).
    public var isAutoStringMode: Bool = true
    /// GuitarTuna Left-handed mirrored headstock.
    public var isLeftHanded: Bool = false
    /// GuitarTuna 6-string headstock style override (3+3 vs 6-in-line).
    public var preferSixInLineForGuitar: Bool = false
    /// GuitarTuna adaptive noise suppression.
    public var adaptiveNoiseSuppression: Bool = true
    /// Play pleasant audio chime when a string locks in tune.
    public var chimeOnLock: Bool = true
    /// Trigger haptic pulse when a string locks in tune (iOS).
    public var hapticOnLock: Bool = true
    /// Show Peterson-style real-time digital strobe band inside Chromatic mode.
    public var showStrobeBand: Bool = true
    /// Keep the iOS display awake during active tuning & practice sessions.
    public var keepScreenAwake: Bool = true
    /// Gate microphone DSP briefly during speaker playback (plucks, chimes, drum grooves) to prevent echo self-triggering.
    public var playbackEchoGuard: Bool = true
    /// Selected instrument tuning preset ID.
    public var selectedPresetID: String = InstrumentPresets.guitarStandard.id

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayMode = try c.decodeIfPresent(TunerDisplayMode.self, forKey: .displayMode) ?? .headstock
        a4ReferenceHz = try c.decodeIfPresent(Double.self, forKey: .a4ReferenceHz) ?? 440.0
        accuracyMode = try c.decodeIfPresent(TunerAccuracyMode.self, forKey: .accuracyMode) ?? .pro
        noteNamingStyle = try c.decodeIfPresent(NoteNamingStyle.self, forKey: .noteNamingStyle) ?? .sharp
        temperament = try c.decodeIfPresent(Temperament.self, forKey: .temperament) ?? .equal12TET
        transposition = try c.decodeIfPresent(TranspositionPreset.self, forKey: .transposition) ?? .concertC
        isAutoStringMode = try c.decodeIfPresent(Bool.self, forKey: .isAutoStringMode) ?? true
        isLeftHanded = try c.decodeIfPresent(Bool.self, forKey: .isLeftHanded) ?? false
        preferSixInLineForGuitar = try c.decodeIfPresent(Bool.self, forKey: .preferSixInLineForGuitar) ?? false
        adaptiveNoiseSuppression = try c.decodeIfPresent(Bool.self, forKey: .adaptiveNoiseSuppression) ?? true
        chimeOnLock = try c.decodeIfPresent(Bool.self, forKey: .chimeOnLock) ?? true
        hapticOnLock = try c.decodeIfPresent(Bool.self, forKey: .hapticOnLock) ?? true
        showStrobeBand = try c.decodeIfPresent(Bool.self, forKey: .showStrobeBand) ?? true
        keepScreenAwake = try c.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? true
        playbackEchoGuard = try c.decodeIfPresent(Bool.self, forKey: .playbackEchoGuard) ?? true
        selectedPresetID = try c.decodeIfPresent(String.self, forKey: .selectedPresetID) ?? InstrumentPresets.guitarStandard.id
    }

    public var activePreset: TuningPreset {
        InstrumentPresets.all.first(where: { $0.id == selectedPresetID }) ?? InstrumentPresets.guitarStandard
    }

    public var effectiveHeadstockLayout: HeadstockLayout {
        let preset = activePreset
        if preset.category == .guitar6 {
            return preferSixInLineForGuitar ? .sixInLine : .threePlusThree
        }
        return preset.defaultHeadstock
    }
}

/// A single historical sample for the Soundcorset rolling Pitch Chart.
public struct PitchHistorySample: Identifiable, Sendable, Equatable {
    public let id: UInt64
    public let timestamp: TimeInterval
    /// Cent deviation in [-50, +50], or nil if unvoiced/silent (creates a clean gap in the chart).
    public let cents: Double?
    public let midiNote: Int?
    public let rmsDB: Double
    public let isInTune: Bool

    public init(id: UInt64, timestamp: TimeInterval, cents: Double?, midiNote: Int?, rmsDB: Double, isInTune: Bool) {
        self.id = id
        self.timestamp = timestamp
        self.cents = cents
        self.midiNote = midiNote
        self.rmsDB = rmsDB
        self.isInTune = isInTune
    }
}

/// Guidance state for GuitarTuna visual meter.
public enum TuningGuidance: Sendable, Equatable {
    case listening
    case tooLow(cents: Double)
    case tooHigh(cents: Double)
    case inTuneHold(progress: Double)
    case lockedInTune

    public var label: String {
        switch self {
        case .listening: return "Play a string"
        case .tooLow(let c):
            return c < -25 ? "Too low — Tighten" : "Slightly flat"
        case .tooHigh(let c):
            return c > 25 ? "Too high — Loosen" : "Slightly sharp"
        case .inTuneHold:
            return "Hold steady..."
        case .lockedInTune:
            return "In Tune!"
        }
    }
}

/// Complete immutable snapshot pushed to the UI at ~45–60 Hz.
public struct TunerSnapshot: Sendable, Equatable {
    public let isSignalActive: Bool
    public let rmsDB: Double
    public let noiseFloorDB: Double
    public let detectedFrequencyHz: Double?
    public let clarity: Double
    /// Estimated string stiffness / inharmonicity coefficient B (Fletcher model).
    public let inharmonicityB: Double
    /// Continuous Peterson-style strobe phase in [0, 1) advancing proportionally to (f_measured - f_target).
    public let strobePhase: Double

    /// Chromatic reading (always populated when signal is active; primary for Soundcorset mode).
    public let chromatic: ChromaticReading?

    /// GuitarTuna active string & target metrics.
    public let activeString: InstrumentString?
    public let targetStringFrequencyHz: Double?
    public let stringCents: Double?
    public let guidance: TuningGuidance
    /// Progress [0, 1] toward triggering in-tune lock confirmation.
    public let lockProgress: Double
    /// IDs of all strings in the current preset that have been tuned & locked in this session.
    public let tunedStringIDs: Set<String>
    /// Monotonically incremented counter whenever a new lock chime/haptic event occurs.
    public let lockEventNonce: UInt64

    /// Soundcorset rolling pitch timeline (last ~8 seconds).
    public let pitchHistory: [PitchHistorySample]

    public init(
        isSignalActive: Bool,
        rmsDB: Double,
        noiseFloorDB: Double,
        detectedFrequencyHz: Double?,
        clarity: Double,
        inharmonicityB: Double,
        strobePhase: Double,
        chromatic: ChromaticReading?,
        activeString: InstrumentString?,
        targetStringFrequencyHz: Double?,
        stringCents: Double?,
        guidance: TuningGuidance,
        lockProgress: Double,
        tunedStringIDs: Set<String>,
        lockEventNonce: UInt64,
        pitchHistory: [PitchHistorySample]
    ) {
        self.isSignalActive = isSignalActive
        self.rmsDB = rmsDB
        self.noiseFloorDB = noiseFloorDB
        self.detectedFrequencyHz = detectedFrequencyHz
        self.clarity = clarity
        self.inharmonicityB = inharmonicityB
        self.strobePhase = strobePhase
        self.chromatic = chromatic
        self.activeString = activeString
        self.targetStringFrequencyHz = targetStringFrequencyHz
        self.stringCents = stringCents
        self.guidance = guidance
        self.lockProgress = lockProgress
        self.tunedStringIDs = tunedStringIDs
        self.lockEventNonce = lockEventNonce
        self.pitchHistory = pitchHistory
    }

    public static let idle = TunerSnapshot(
        isSignalActive: false,
        rmsDB: -96,
        noiseFloorDB: -66,
        detectedFrequencyHz: nil,
        clarity: 0,
        inharmonicityB: 0,
        strobePhase: 0,
        chromatic: nil,
        activeString: nil,
        targetStringFrequencyHz: nil,
        stringCents: nil,
        guidance: .listening,
        lockProgress: 0,
        tunedStringIDs: [],
        lockEventNonce: 0,
        pitchHistory: []
    )
}

/// Stage 5 State Machine:
/// Unifies GuitarTuna's Auto/Manual String Snapping + Lock Confirmation with Soundcorset's
/// Chromatic Engine & Rolling Pitch History Chart.
public final class TunerStateMachine {
    public private(set) var settings: TunerSettings
    public private(set) var manualSelectedString: InstrumentString?
    public private(set) var tunedStringIDs: Set<String> = []

    private var autoLockedString: InstrumentString?
    private var inTuneStartTime: TimeInterval?
    private var hasFiredLockForCurrentHold: Bool = false
    private var lockEventNonce: UInt64 = 0
    private var strobePhase: Double = 0.0
    private var lastFrameTimestamp: TimeInterval?

    private var history: [PitchHistorySample] = []
    private var nextSampleID: UInt64 = 1
    private let historyDurationSeconds: TimeInterval = 8.0
    private let maxHistoryPoints: Int = 360

    public init(settings: TunerSettings = TunerSettings()) {
        self.settings = settings
        self.manualSelectedString = settings.activePreset.strings.first
    }

    public func updateSettings(_ newSettings: TunerSettings) {
        let presetChanged = newSettings.selectedPresetID != settings.selectedPresetID
        settings = newSettings
        if presetChanged {
            tunedStringIDs.removeAll()
            autoLockedString = nil
            manualSelectedString = newSettings.activePreset.strings.first
            resetHoldState()
        }
        if newSettings.isAutoStringMode {
            // Keep manualSelectedString remembered, but auto snaps dynamically
        } else if manualSelectedString == nil {
            manualSelectedString = newSettings.activePreset.strings.first
        }
    }

    public func selectManualString(_ string: InstrumentString) {
        settings.isAutoStringMode = false
        manualSelectedString = string
        resetHoldState()
    }

    public func setAutoMode(_ enabled: Bool) {
        settings.isAutoStringMode = enabled
        resetHoldState()
    }

    public func resetTunedSession() {
        tunedStringIDs.removeAll()
        resetHoldState()
    }

    private func resetHoldState() {
        inTuneStartTime = nil
        hasFiredLockForCurrentHold = false
    }

    /// Advance the state machine with the latest DSP frame output and timestamp.
    public func process(
        tracked: PitchTracker.TrackedPitch?,
        rmsDB: Double,
        noiseFloorDB: Double,
        timestamp: TimeInterval
    ) -> TunerSnapshot {
        let preset = settings.activePreset
        let tolerance = settings.accuracyMode.inTuneToleranceCents
        let holdRequired = settings.accuracyMode.lockHoldDuration

        guard let tracked = tracked else {
            resetHoldState()
            appendHistory(timestamp: timestamp, cents: nil, midiNote: nil, rmsDB: rmsDB, isInTune: false)
            return TunerSnapshot(
                isSignalActive: false,
                rmsDB: rmsDB,
                noiseFloorDB: noiseFloorDB,
                detectedFrequencyHz: nil,
                clarity: 0,
                inharmonicityB: 0,
                strobePhase: strobePhase,
                chromatic: nil,
                activeString: settings.isAutoStringMode ? autoLockedString : manualSelectedString,
                targetStringFrequencyHz: activeTargetHz(for: settings.isAutoStringMode ? autoLockedString : manualSelectedString),
                stringCents: nil,
                guidance: .listening,
                lockProgress: 0,
                tunedStringIDs: tunedStringIDs,
                lockEventNonce: lockEventNonce,
                pitchHistory: history
            )
        }

        // 1. Soundcorset Chromatic reading
        let chromatic = ChromaticReading.from(
            frequencyHz: tracked.frequencyHz,
            a4Hz: settings.a4ReferenceHz,
            transpositionSemitones: settings.transposition.rawValue,
            style: settings.noteNamingStyle,
            temperament: settings.temperament
        )

        // 2. GuitarTuna String matching (Auto with hysteresis OR Manual lock)
        let targetString: InstrumentString?
        if settings.isAutoStringMode {
            targetString = snapToNearestString(
                frequencyHz: tracked.frequencyHz,
                preset: preset,
                previousString: autoLockedString
            )
            if targetString?.id != autoLockedString?.id {
                resetHoldState()
            }
            autoLockedString = targetString
        } else {
            targetString = manualSelectedString ?? preset.strings.first
        }

        var stringCents: Double?
        var targetHz: Double?
        var guidance: TuningGuidance = .listening
        var lockProgress: Double = 0

        if let str = targetString {
            let tHz = str.targetFrequencyHz(a4Hz: settings.a4ReferenceHz, temperament: settings.temperament)
            let c = NoteMath.centsDeviation(measuredHz: tracked.frequencyHz, targetHz: tHz)
            targetHz = tHz
            stringCents = c

            if abs(c) <= tolerance && !tracked.isHeld {
                if let start = inTuneStartTime {
                    let elapsed = max(0, timestamp - start)
                    lockProgress = min(1.0, elapsed / holdRequired)
                    if elapsed >= holdRequired {
                        guidance = .lockedInTune
                        if !hasFiredLockForCurrentHold {
                            hasFiredLockForCurrentHold = true
                            tunedStringIDs.insert(str.id)
                            lockEventNonce &+= 1
                        }
                    } else {
                        guidance = .inTuneHold(progress: lockProgress)
                    }
                } else {
                    inTuneStartTime = timestamp
                    lockProgress = 0.05
                    guidance = .inTuneHold(progress: lockProgress)
                }
            } else {
                // Out of tolerance -> reset hold timer (with slight grace if barely outside while already locked)
                if !(hasFiredLockForCurrentHold && abs(c) <= tolerance * 1.45) {
                    resetHoldState()
                    guidance = c < 0 ? .tooLow(cents: c) : .tooHigh(cents: c)
                } else {
                    guidance = .lockedInTune
                    lockProgress = 1.0
                }
            }
        }

        // 3. Advance continuous Peterson-style digital strobe phase:
        //    Phase velocity is proportional to (f_measured - f_target), so stationary bands = locked within ±0.1¢!
        let dt = min(0.08, max(0.0, timestamp - (lastFrameTimestamp ?? timestamp)))
        lastFrameTimestamp = timestamp
        let activeCentsForStrobe = (settings.displayMode == .headstock ? stringCents : chromatic.cents) ?? chromatic.cents
        // Scale: 10 cents off = ~0.9 cycles/sec smooth visual drift; 0.0 cents = dead stationary!
        let phaseVelocity = (activeCentsForStrobe / 11.0) * dt
        strobePhase = (strobePhase + phaseVelocity).truncatingRemainder(dividingBy: 1.0)
        if strobePhase < 0 { strobePhase += 1.0 }

        // 4. Record rolling pitch history for Soundcorset Chart
        let chartCents = max(-50.0, min(50.0, chromatic.cents))
        let isChromaticInTune = abs(chromatic.cents) <= tolerance
        appendHistory(
            timestamp: timestamp,
            cents: chartCents,
            midiNote: chromatic.concertMidiNote,
            rmsDB: rmsDB,
            isInTune: isChromaticInTune
        )

        return TunerSnapshot(
            isSignalActive: true,
            rmsDB: rmsDB,
            noiseFloorDB: noiseFloorDB,
            detectedFrequencyHz: tracked.frequencyHz,
            clarity: tracked.clarity,
            inharmonicityB: tracked.inharmonicityB,
            strobePhase: strobePhase,
            chromatic: chromatic,
            activeString: targetString,
            targetStringFrequencyHz: targetHz,
            stringCents: stringCents,
            guidance: guidance,
            lockProgress: lockProgress,
            tunedStringIDs: tunedStringIDs,
            lockEventNonce: lockEventNonce,
            pitchHistory: history
        )
    }

    /// GuitarTuna intelligent auto string snapper with hysteresis to prevent midpoint flapping.
    private func snapToNearestString(
        frequencyHz: Double,
        preset: TuningPreset,
        previousString: InstrumentString?
    ) -> InstrumentString? {
        guard !preset.strings.isEmpty else { return nil }
        let detectedMidi = NoteMath.fractionalMidi(forFrequency: frequencyHz, a4Hz: settings.a4ReferenceHz)

        var bestString = preset.strings[0]
        var bestDistance = Double.infinity

        for s in preset.strings {
            let targetHz = s.targetFrequencyHz(a4Hz: settings.a4ReferenceHz, temperament: settings.temperament)
            let targetMidi = NoteMath.fractionalMidi(forFrequency: targetHz, a4Hz: settings.a4ReferenceHz)
            var dist = abs(detectedMidi - targetMidi)
            // Apply 0.45-semitone hysteresis bonus to currently focused string
            if s.id == previousString?.id {
                dist -= 0.45
            }
            if dist < bestDistance {
                bestDistance = dist
                bestString = s
            }
        }
        return bestString
    }

    private func activeTargetHz(for string: InstrumentString?) -> Double? {
        string?.targetFrequencyHz(a4Hz: settings.a4ReferenceHz, temperament: settings.temperament)
    }

    private func appendHistory(
        timestamp: TimeInterval,
        cents: Double?,
        midiNote: Int?,
        rmsDB: Double,
        isInTune: Bool
    ) {
        let sample = PitchHistorySample(
            id: nextSampleID,
            timestamp: timestamp,
            cents: cents,
            midiNote: midiNote,
            rmsDB: rmsDB,
            isInTune: isInTune
        )
        nextSampleID &+= 1
        history.append(sample)

        // Prune samples older than historyDurationSeconds or exceeding cap
        let cutoff = timestamp - historyDurationSeconds
        if history.count > maxHistoryPoints || (history.first?.timestamp ?? timestamp) < cutoff {
            history.removeAll { $0.timestamp < cutoff }
            if history.count > maxHistoryPoints {
                history.removeFirst(history.count - maxHistoryPoints)
            }
        }
    }
}
