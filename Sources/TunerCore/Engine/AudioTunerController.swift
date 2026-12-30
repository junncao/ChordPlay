import Foundation
import AVFoundation
import Combine
#if os(iOS)
import UIKit
#endif

/// Permission status for microphone capture.
public enum MicPermissionState: Sendable, Equatable {
    case undetermined
    case granted
    case denied
}

/// Real-time audio controller uniting `AVAudioEngine`, `AVAudioSession.Mode.measurement` (iOS),
/// our 5-stage DSP pipeline, `ReferenceToneSynth`, and `@MainActor` SwiftUI state publishing.
@MainActor
public final class AudioTunerController: ObservableObject {
    @Published public private(set) var snapshot: TunerSnapshot = .idle
    @Published public var settings: TunerSettings {
        didSet {
            applySettingsChange()
        }
    }
    @Published public private(set) var permissionState: MicPermissionState = .undetermined
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var engineErrorMessage: String?
    @Published public private(set) var isPitchForkPlaying: Bool = false
    @Published public var pitchForkMidiNote: Int = 69 // A4 default

    // MARK: - Rhythm Studio State (Sample-Accurate Metronome + Drum Grooves + Chord Looper)
    @Published public var rhythmConfig = RhythmAudioEngine.Configuration() {
        didSet {
            rhythmEngine.updateConfiguration(rhythmConfig)
            if !rhythmSnapshot.isPlaying {
                rhythmSnapshot = RhythmSnapshot(
                    isPlaying: false,
                    bpm: rhythmConfig.bpm,
                    currentBeat: 0,
                    currentBar: 0,
                    activeProgressionIndex: 0,
                    beatsPerBar: rhythmConfig.timeSignature.beatsPerBar,
                    pulseNonce: rhythmSnapshot.pulseNonce
                )
            }
            persistRhythmStateIfNeeded()
        }
    }
    @Published public var selectedProgression: ChordProgressionPreset = .popAnthem {
        didSet {
            rhythmConfig.progressionCount = selectedProgression.steps.count
            rebuildLooperFrequencies()
            persistRhythmStateIfNeeded()
        }
    }
    @Published public var progressionKey: PitchClass = .c {
        didSet {
            rebuildLooperFrequencies()
            persistRhythmStateIfNeeded()
        }
    }
    @Published public private(set) var rhythmSnapshot: RhythmSnapshot = .idle

    // MARK: - Commercial Persistence, Favorites, Custom Song Looper & Cross-Tab Navigation
    @Published public private(set) var favoriteChords: [ChordDefinition] = StudioPersistenceStore.defaultFavoriteChords
    @Published public private(set) var customProgression: ChordProgressionPreset
    @Published public var pendingChordNavigation: ChordDefinition?

    /// All built-in backing progressions plus the user's editable custom 4-bar song progression.
    public var allProgressions: [ChordProgressionPreset] {
        ChordProgressionPreset.all + [customProgression]
    }

    /// True when constructed via `.preview(...)` for SwiftUI previews or headless screenshot rendering.
    public let isPreviewInstance: Bool

    private let persistence: StudioPersistenceStore
    private let audioEngine = AVAudioEngine()
    private let synth = ReferenceToneSynth()
    private let rhythmEngine = RhythmAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let looperBank = LooperChordBank()
    private let audioGate = AudioGateController()
    private var tapTempoTimestamps: [TimeInterval] = []
    private var pulseCounter: UInt64 = 0
    private var isBootstrapping: Bool = true

    // Dedicated DSP processing queue (never runs heavy math on UI thread or CoreAudio IO thread)
    private let dspQueue = DispatchQueue(label: "com.chordplay.tuner.dsp", qos: .userInteractive)
    private let dspWorker = DSPStreamWorker()
    private var lastObservedLockNonce: UInt64 = 0
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?

    public init(
        settings: TunerSettings? = nil,
        isPreview: Bool = false,
        persistence: StudioPersistenceStore = .shared
    ) {
        self.persistence = persistence
        self.isPreviewInstance = isPreview

        let resolvedSettings = settings ?? (isPreview ? TunerSettings() : persistence.loadSettings())
        self.settings = resolvedSettings

        let savedCustomSteps = isPreview ? StudioPersistenceStore.defaultCustomSteps : persistence.loadCustomProgressionSteps()
        let customPreset = Self.makeCustomPreset(steps: savedCustomSteps)
        self.customProgression = customPreset

        if !isPreview {
            self.favoriteChords = persistence.loadFavoriteChords()
            let savedRhythm = persistence.loadRhythmState()
            var cfg = RhythmAudioEngine.Configuration()
            cfg.bpm = savedRhythm.bpm
            cfg.timeSignature = savedRhythm.timeSignature
            cfg.subdivision = savedRhythm.subdivision
            cfg.groove = savedRhythm.groove
            cfg.enableChordLooper = savedRhythm.enableChordLooper
            cfg.speedTrainerEnabled = savedRhythm.speedTrainerEnabled
            cfg.speedTargetBPM = savedRhythm.speedTargetBPM
            cfg.speedStepBPM = savedRhythm.speedStepBPM
            cfg.speedBarsPerStep = savedRhythm.speedBarsPerStep
            self.rhythmConfig = cfg
            self.progressionKey = savedRhythm.progressionKey
            let allPresets = ChordProgressionPreset.all + [customPreset]
            self.selectedProgression = allPresets.first(where: { $0.id == savedRhythm.selectedProgressionID }) ?? .popAnthem
        }

        self.isBootstrapping = false
        self.dspWorker.updateSettings(resolvedSettings)
        self.syncAudioGateState()
        self.rebuildLooperFrequencies()
        self.wireRhythmCallbacks()
        if !isPreview {
            refreshPermissionStatus()
            registerAudioSessionObservers()
        }
    }

    deinit {
        if let obs = interruptionObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = routeChangeObserver { NotificationCenter.default.removeObserver(obs) }
    }

    /// Create a pre-populated static preview controller for SwiftUI previews and visual QA screenshots.
    public static func preview(
        settings: TunerSettings,
        snapshot: TunerSnapshot,
        isRunning: Bool = true,
        isPitchForkPlaying: Bool = false,
        rhythmSnapshot: RhythmSnapshot = .idle,
        rhythmConfig: RhythmAudioEngine.Configuration = .init()
    ) -> AudioTunerController {
        let c = AudioTunerController(settings: settings, isPreview: true)
        c.snapshot = snapshot
        c.permissionState = .granted
        c.isRunning = isRunning
        c.isPitchForkPlaying = isPitchForkPlaying
        c.rhythmConfig = rhythmConfig
        c.rhythmSnapshot = rhythmSnapshot
        return c
    }

    private func registerAudioSessionObservers() {
        #if os(iOS)
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let info = notification.userInfo,
                  let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch type {
                case .began:
                    self.stop()
                case .ended:
                    let optsRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let opts = AVAudioSession.InterruptionOptions(rawValue: optsRaw)
                    if opts.contains(.shouldResume) && self.permissionState == .granted {
                        self.start()
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let info = notification.userInfo,
                  let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
            if reason == .oldDeviceUnavailable || reason == .newDeviceAvailable {
                Task { @MainActor [weak self] in
                    guard let self, self.isRunning else { return }
                    self.stop()
                    self.start()
                }
            }
        }
        #endif
    }

    public func refreshPermissionStatus() {
        #if os(iOS)
        switch AVAudioApplication.shared.recordPermission {
        case .granted: permissionState = .granted
        case .denied: permissionState = .denied
        case .undetermined: permissionState = .undetermined
        @unknown default: permissionState = .undetermined
        }
        #else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: permissionState = .granted
        case .denied, .restricted: permissionState = .denied
        case .notDetermined: permissionState = .undetermined
        @unknown default: permissionState = .undetermined
        }
        #endif
    }

    public func requestMicrophoneAndStart() {
        #if os(iOS)
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.permissionState = granted ? .granted : .denied
                if granted {
                    self.start()
                }
            }
        }
        #else
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.permissionState = granted ? .granted : .denied
                if granted {
                    self.start()
                }
            }
        }
        #endif
    }

    public func start() {
        guard !isRunning else { return }
        engineErrorMessage = nil

        do {
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            // CRITICAL FOR COMMERCIAL ACCURACY:
            // `.measurement` disables Apple's telephony AGC, high-pass voice filter, and echo canceller
            // that otherwise crush Low E2 (82.41 Hz) fundamentals and warp string decay!
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]
            )
            try session.setPreferredSampleRate(48_000)
            try session.setPreferredIOBufferDuration(0.0106) // ~512 samples @ 48kHz
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            #endif

            let inputNode = audioEngine.inputNode
            let inputFormat = inputNode.outputFormat(forBus: 0)
            let sampleRate = inputFormat.sampleRate > 8_000 ? inputFormat.sampleRate : 48_000

            synth.updateSampleRate(sampleRate)
            rhythmEngine.updateSampleRate(sampleRate)
            rhythmEngine.updateConfiguration(rhythmConfig)
            dspWorker.configure(sampleRate: sampleRate, settings: settings)

            // Attach playback source node for Karplus-Strong plucks, Pitch Fork, Lock Chime & Sample-Accurate Rhythm
            if sourceNode == nil {
                let outputFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
                let localSynth = self.synth
                let localRhythm = self.rhythmEngine
                let node = AVAudioSourceNode(format: outputFormat) { _, _, frameCount, audioBufferList -> OSStatus in
                    let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                    guard let buffer = abl.first, let mData = buffer.mData else { return noErr }
                    let ptr = mData.assumingMemoryBound(to: Float.self)
                    localSynth.render(into: ptr, frameCount: Int(frameCount))
                    localRhythm.renderAdditive(into: ptr, frameCount: Int(frameCount))
                    return noErr
                }
                audioEngine.attach(node)
                audioEngine.connect(node, to: audioEngine.mainMixerNode, format: outputFormat)
                sourceNode = node
            }

            // Install input tap (1024 frames = ~21ms hop)
            inputNode.removeTap(onBus: 0)
            let worker = self.dspWorker
            let queue = self.dspQueue
            let gate = self.audioGate
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
                let now = ProcessInfo.processInfo.systemUptime
                // Skip heavy 4096-pt FFT DSP on non-tuner tabs or during brief speaker-echo blanking windows
                guard gate.shouldProcessMicAudio(at: now) else { return }
                guard let channelData = buffer.floatChannelData?[0] else { return }
                let count = Int(buffer.frameLength)
                guard count > 0 else { return }
                let samples = Array(UnsafeBufferPointer(start: channelData, count: count))

                queue.async {
                    if let newSnapshot = worker.ingest(samples: samples, timestamp: now) {
                        Task { @MainActor [weak self] in
                            self?.handleNewSnapshot(newSnapshot)
                        }
                    }
                }
            }

            audioEngine.prepare()
            try audioEngine.start()
            isRunning = true
        } catch {
            engineErrorMessage = "Audio engine error: \(error.localizedDescription)"
            isRunning = false
        }
    }

    public func stop() {
        guard isRunning else { return }
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
        synth.stopPitchFork()
        rhythmEngine.stop()
        isPitchForkPlaying = false
        rhythmSnapshot = RhythmSnapshot(
            isPlaying: false,
            bpm: rhythmConfig.bpm,
            currentBeat: 0,
            currentBar: 0,
            activeProgressionIndex: 0,
            beatsPerBar: rhythmConfig.timeSignature.beatsPerBar,
            pulseNonce: rhythmSnapshot.pulseNonce
        )
        isRunning = false
    }

    // MARK: - User Interactions

    public func selectManualString(_ string: InstrumentString) {
        settings.isAutoStringMode = false
        dspQueue.async { [dspWorker] in
            dspWorker.selectManualString(string)
        }
        let targetHz = string.targetFrequencyHz(a4Hz: settings.a4ReferenceHz, temperament: settings.temperament)
        triggerPlaybackEchoBlanking(duration: 0.45)
        synth.playPluck(frequencyHz: targetHz)
    }

    public func toggleAutoMode() {
        settings.isAutoStringMode.toggle()
        let isAuto = settings.isAutoStringMode
        dspQueue.async { [dspWorker] in
            dspWorker.setAutoMode(isAuto)
        }
    }

    public func resetTunedStrings() {
        dspQueue.async { [dspWorker] in
            dspWorker.resetTunedSession()
        }
    }

    public func playStringReference(_ string: InstrumentString) {
        let targetHz = string.targetFrequencyHz(a4Hz: settings.a4ReferenceHz, temperament: settings.temperament)
        triggerPlaybackEchoBlanking(duration: 0.45)
        synth.playPluck(frequencyHz: targetHz)
    }

    /// Pluck any single MIDI note (e.g. tapping a fret dot on the interactive horizontal fretboard).
    public func playMidiNote(_ midiNote: Int) {
        let hz = NoteMath.frequencyForMidi(
            midiNote,
            a4Hz: settings.a4ReferenceHz,
            temperament: settings.temperament
        )
        triggerPlaybackEchoBlanking(duration: 0.35)
        synth.playPluck(frequencyHz: hz)
    }

    /// Play a realistic staggered 6-string guitar strum or arpeggio for any custom MIDI note set (e.g. Reverse Analyzer).
    public func strumMidiNotes(_ midiNotes: [Int], arpeggio: Bool = false) {
        let freqs = midiNotes.map { midi in
            NoteMath.frequencyForMidi(
                midi,
                a4Hz: settings.a4ReferenceHz,
                temperament: settings.temperament
            )
        }
        triggerPlaybackEchoBlanking(duration: 0.50)
        synth.playStrum(
            frequenciesHz: freqs,
            staggerSeconds: arpeggio ? 0.115 : 0.026,
            durationSeconds: arpeggio ? 2.6 : 2.3
        )
    }

    /// Play a realistic staggered 6-string guitar strum or arpeggio for a chord voicing (with optional Capo shift).
    public func strumChord(_ voicing: ChordVoicing, arpeggio: Bool = false, capoShift: Int = 0) {
        strumMidiNotes(voicing.soundingMidiNotes.map { $0 + capoShift }, arpeggio: arpeggio)
    }

    /// Play an ascending guitar scale sequence through a box position.
    public func playScaleNotes(_ midiNotes: [Int]) {
        let freqs = midiNotes.prefix(8).map { midi in
            NoteMath.frequencyForMidi(
                midi,
                a4Hz: settings.a4ReferenceHz,
                temperament: settings.temperament
            )
        }
        synth.playStrum(frequenciesHz: freqs, staggerSeconds: 0.145, durationSeconds: 1.6)
    }

    // MARK: - Rhythm Studio Controls (Metronome / Drum Grooves / Looper / Tap Tempo)

    public func toggleRhythmPlayback() {
        if rhythmSnapshot.isPlaying {
            stopRhythm()
        } else {
            if !isRunning && !isPreviewInstance {
                requestMicrophoneAndStart()
            }
            rebuildLooperFrequencies()
            rhythmEngine.updateConfiguration(rhythmConfig)
            rhythmEngine.start()
            rhythmSnapshot = RhythmSnapshot(
                isPlaying: true,
                bpm: rhythmConfig.bpm,
                currentBeat: 0,
                currentBar: 0,
                activeProgressionIndex: 0,
                beatsPerBar: rhythmConfig.timeSignature.beatsPerBar,
                pulseNonce: rhythmSnapshot.pulseNonce
            )
            syncAudioGateState()
        }
    }

    public func stopRhythm() {
        rhythmEngine.stop()
        rhythmSnapshot = RhythmSnapshot(
            isPlaying: false,
            bpm: rhythmConfig.bpm,
            currentBeat: 0,
            currentBar: 0,
            activeProgressionIndex: 0,
            beatsPerBar: rhythmConfig.timeSignature.beatsPerBar,
            pulseNonce: rhythmSnapshot.pulseNonce
        )
        syncAudioGateState()
    }

    public func registerTapTempo() {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = tapTempoTimestamps.last, (now - last) > 2.2 {
            tapTempoTimestamps.removeAll()
        }
        tapTempoTimestamps.append(now)
        if tapTempoTimestamps.count > 6 {
            tapTempoTimestamps.removeFirst()
        }
        guard tapTempoTimestamps.count >= 2 else { return }
        var totalDelta = 0.0
        for i in 1..<tapTempoTimestamps.count {
            totalDelta += tapTempoTimestamps[i] - tapTempoTimestamps[i - 1]
        }
        let avgSec = totalDelta / Double(tapTempoTimestamps.count - 1)
        guard avgSec > 0.2 else { return }
        let computedBPM = min(240.0, max(40.0, round(60.0 / avgSec)))
        rhythmConfig.bpm = computedBPM
    }

    public func applyProgressionPreset(_ preset: ChordProgressionPreset) {
        selectedProgression = preset
        rhythmConfig.bpm = preset.defaultBPM
        rhythmConfig.groove = preset.defaultGroove
        rhythmConfig.progressionCount = preset.steps.count
    }

    private func rebuildLooperFrequencies() {
        let chords = selectedProgression.chords(inKey: progressionKey)
        let activePreset = settings.activePreset
        let a4 = settings.a4ReferenceHz
        let temp = settings.temperament
        let freqSets: [[Double]] = chords.map { chord in
            guard let voicing = ChordVoicingEngine.voicings(for: chord, preset: activePreset).first else {
                return []
            }
            return voicing.soundingMidiNotes.map { NoteMath.frequencyForMidi($0, a4Hz: a4, temperament: temp) }
        }
        looperBank.setChords(freqSets)
    }

    private func wireRhythmCallbacks() {
        let localSynth = self.synth
        let bank = self.looperBank
        rhythmEngine.onDownbeatChordStrum = { progIdx in
            let freqs = bank.frequencies(at: progIdx)
            if !freqs.isEmpty {
                localSynth.playStrum(frequenciesHz: freqs, staggerSeconds: 0.024, durationSeconds: 2.1)
            }
        }

        rhythmEngine.onBeatEvent = { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pulseCounter &+= 1
                if abs(self.rhythmConfig.bpm - event.currentBPM) >= 0.5 {
                    self.rhythmConfig.bpm = event.currentBPM
                }
                self.rhythmSnapshot = RhythmSnapshot(
                    isPlaying: true,
                    bpm: event.currentBPM,
                    currentBeat: event.beatIndex,
                    currentBar: event.barIndex,
                    activeProgressionIndex: event.progressionIndex,
                    beatsPerBar: self.rhythmConfig.timeSignature.beatsPerBar,
                    pulseNonce: self.pulseCounter
                )
            }
        }
    }

    public func togglePitchFork(midiNote: Int? = nil) {
        if let note = midiNote {
            pitchForkMidiNote = note
        }
        if isPitchForkPlaying && midiNote == nil {
            synth.stopPitchFork()
            isPitchForkPlaying = false
        } else {
            let hz = NoteMath.frequencyForMidi(
                pitchForkMidiNote,
                a4Hz: settings.a4ReferenceHz,
                temperament: settings.temperament
            )
            synth.startPitchFork(frequencyHz: hz)
            isPitchForkPlaying = true
        }
        syncAudioGateState()
    }

    public func setPitchForkNote(_ midiNote: Int) {
        pitchForkMidiNote = midiNote
        if isPitchForkPlaying {
            let hz = NoteMath.frequencyForMidi(
                midiNote,
                a4Hz: settings.a4ReferenceHz,
                temperament: settings.temperament
            )
            synth.startPitchFork(frequencyHz: hz)
        }
    }

    public func stopPitchFork() {
        synth.stopPitchFork()
        isPitchForkPlaying = false
        syncAudioGateState()
    }

    // MARK: - Favorite Chords, Custom Progression & Cross-Tab Navigation

    public func isFavoriteChord(_ chord: ChordDefinition) -> Bool {
        favoriteChords.contains(chord)
    }

    public func toggleFavoriteChord(_ chord: ChordDefinition) {
        if let idx = favoriteChords.firstIndex(of: chord) {
            favoriteChords.remove(at: idx)
        } else {
            favoriteChords.insert(chord, at: 0)
            if favoriteChords.count > 24 {
                favoriteChords.removeLast()
            }
        }
        if !isPreviewInstance {
            persistence.saveFavoriteChords(favoriteChords)
        }
    }

    /// Update one bar (`0...3`) of the user's editable `"My Song"` 4-bar looper progression.
    public func updateCustomBar(index: Int, chord: ChordDefinition) {
        guard index >= 0 && index < 4 else { return }
        var steps = customProgression.steps
        let offset = (chord.root.rawValue - progressionKey.rawValue + 12) % 12
        steps[index] = ProgressionStep(
            id: index,
            semitoneOffset: offset,
            quality: chord.quality,
            romanLabel: "Bar \(index + 1)"
        )
        customProgression = Self.makeCustomPreset(steps: steps)
        selectedProgression = customProgression
        if !isPreviewInstance {
            persistence.saveCustomProgressionSteps(steps)
        }
    }

    /// Jump straight from any Looper bar (or shortcut) into the interactive Horizontal Fretboard focused on `chord`.
    public func openChordInFretboard(_ chord: ChordDefinition) {
        pendingChordNavigation = chord
        settings.displayMode = .chords
    }

    /// Restore all tuner & studio settings to commercial factory defaults.
    public func resetSettingsToDefaults() {
        settings = TunerSettings()
        if !isPreviewInstance {
            persistence.saveSettings(settings)
        }
    }

    private static func makeCustomPreset(steps: [ProgressionStep]) -> ChordProgressionPreset {
        ChordProgressionPreset(
            id: "custom-user",
            name: "My Song",
            styleTag: "Custom 4-Bar Progression",
            defaultBPM: 96,
            defaultGroove: .rock,
            steps: steps
        )
    }

    // MARK: - Internal

    private func triggerPlaybackEchoBlanking(duration: TimeInterval) {
        guard settings.playbackEchoGuard else { return }
        audioGate.blank(until: ProcessInfo.processInfo.systemUptime + duration)
    }

    private func syncAudioGateState() {
        let needsMicDSP = (settings.displayMode == .headstock || settings.displayMode == .chromatic)
        let continuousPlaybackBlock = settings.playbackEchoGuard && (isPitchForkPlaying || rhythmSnapshot.isPlaying)
        audioGate.setEnabled(needsMicDSP && !continuousPlaybackBlock)
    }

    private func persistRhythmStateIfNeeded() {
        guard !isPreviewInstance && !isBootstrapping else { return }
        let state = SavedRhythmState(
            bpm: rhythmConfig.bpm,
            timeSignature: rhythmConfig.timeSignature,
            subdivision: rhythmConfig.subdivision,
            groove: rhythmConfig.groove,
            enableChordLooper: rhythmConfig.enableChordLooper,
            selectedProgressionID: selectedProgression.id,
            progressionKey: progressionKey,
            speedTrainerEnabled: rhythmConfig.speedTrainerEnabled,
            speedTargetBPM: rhythmConfig.speedTargetBPM,
            speedStepBPM: rhythmConfig.speedStepBPM,
            speedBarsPerStep: rhythmConfig.speedBarsPerStep
        )
        persistence.saveRhythmState(state)
    }

    private func applySettingsChange() {
        guard !isBootstrapping else { return }
        let current = settings
        if !isPreviewInstance {
            persistence.saveSettings(current)
        }
        dspQueue.async { [dspWorker] in
            dspWorker.updateSettings(current)
        }
        if isPitchForkPlaying {
            let hz = NoteMath.frequencyForMidi(
                pitchForkMidiNote,
                a4Hz: current.a4ReferenceHz,
                temperament: current.temperament
            )
            synth.startPitchFork(frequencyHz: hz)
        }
        if current.displayMode != .pitchFork && isPitchForkPlaying {
            stopPitchFork()
        }
        syncAudioGateState()
        rebuildLooperFrequencies()
    }

    private func handleNewSnapshot(_ newSnapshot: TunerSnapshot) {
        snapshot = newSnapshot
        if newSnapshot.lockEventNonce != lastObservedLockNonce {
            lastObservedLockNonce = newSnapshot.lockEventNonce
            if settings.chimeOnLock {
                triggerPlaybackEchoBlanking(duration: 0.42)
                synth.playInTuneChime()
            }
            #if os(iOS)
            if settings.hapticOnLock {
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.success)
            }
            #endif
        }
    }
}

/// Thread-safe audio gate preventing wasted FFT CPU on non-mic tabs and suppressing speaker-to-mic echo self-triggers.
private final class AudioGateController: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled: Bool = true
    private var blankUntilUptime: TimeInterval = 0

    func setEnabled(_ isEnabled: Bool) {
        lock.lock()
        enabled = isEnabled
        lock.unlock()
    }

    func blank(until uptime: TimeInterval) {
        lock.lock()
        if uptime > blankUntilUptime {
            blankUntilUptime = uptime
        }
        lock.unlock()
    }

    func shouldProcessMicAudio(at now: TimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return enabled && now >= blankUntilUptime
    }
}

/// Thread-safe chord frequency table shared between `@MainActor` UI and real-time audio render callbacks.
private final class LooperChordBank: @unchecked Sendable {
    private let lock = NSLock()
    private var chordFreqs: [[Double]] = []

    func setChords(_ sets: [[Double]]) {
        lock.lock()
        chordFreqs = sets
        lock.unlock()
    }

    func frequencies(at index: Int) -> [Double] {
        lock.lock()
        defer { lock.unlock() }
        guard index >= 0 && index < chordFreqs.count else { return [] }
        return chordFreqs[index]
    }
}

/// Thread-safe streaming worker running exclusively on `dspQueue`.
/// Maintains a 4096-sample ring buffer and executes Stages 1–5 at 1024-sample hops (~46 Hz @ 48kHz).
public final class DSPStreamWorker: @unchecked Sendable {
    private let frameSize = 4096
    private let hopSize = 1024

    private var ringBuffer: [Float]
    private var ringWritePos: Int = 0
    private var samplesAccumulatedSinceLastHop: Int = 0
    private var totalSamplesIngested: Int = 0
    private var orderedFrame: [Float]

    private let conditioner: SignalConditioner
    private let detector: HybridPitchDetector
    private let tracker: PitchTracker
    private let stateMachine: TunerStateMachine
    private var lastFrameWasTonal: Bool = false

    public init(sampleRate: Double = 48_000, settings: TunerSettings = TunerSettings()) {
        self.ringBuffer = [Float](repeating: 0, count: frameSize)
        self.orderedFrame = [Float](repeating: 0, count: frameSize)
        self.conditioner = SignalConditioner(config: .init(sampleRate: sampleRate))
        self.detector = HybridPitchDetector(config: .init(sampleRate: sampleRate, frameSize: frameSize))
        self.tracker = PitchTracker()
        self.stateMachine = TunerStateMachine(settings: settings)
        applyBounds(for: settings)
    }

    public func configure(sampleRate: Double, settings: TunerSettings) {
        detector.updateSampleRate(sampleRate)
        detector.resetNoiseProfile()
        var condConfig = conditioner.config
        condConfig.sampleRate = sampleRate
        condConfig.adaptiveNoiseSuppression = settings.adaptiveNoiseSuppression
        conditioner.reconfigure(condConfig)
        conditioner.reset()
        tracker.reset()
        stateMachine.updateSettings(settings)
        applyBounds(for: settings)
    }

    public func updateSettings(_ settings: TunerSettings) {
        stateMachine.updateSettings(settings)
        var condConfig = conditioner.config
        condConfig.adaptiveNoiseSuppression = settings.adaptiveNoiseSuppression
        conditioner.reconfigure(condConfig)
        applyBounds(for: settings)
    }

    public func selectManualString(_ string: InstrumentString) {
        stateMachine.selectManualString(string)
    }

    public func setAutoMode(_ enabled: Bool) {
        stateMachine.setAutoMode(enabled)
    }

    public func resetTunedSession() {
        stateMachine.resetTunedSession()
    }

    private func applyBounds(for settings: TunerSettings) {
        if settings.displayMode == .chromatic {
            detector.updateFrequencyBounds(minHz: 30.0, maxHz: 2_200.0)
            var cond = conditioner.config
            cond.highPassHz = 28.0
            cond.lowPassHz = 4_000.0
            conditioner.reconfigure(cond)
        } else {
            let preset = settings.activePreset
            detector.updateFrequencyBounds(minHz: preset.minDetectHz, maxHz: preset.maxDetectHz)
            var cond = conditioner.config
            cond.highPassHz = max(24.0, preset.minDetectHz * 0.72)
            cond.lowPassHz = min(4_000.0, preset.maxDetectHz * 2.4)
            conditioner.reconfigure(cond)
        }
    }

    /// Ingest incoming PCM chunk; returns a `TunerSnapshot` each time a full hop completes.
    public func ingest(samples: [Float], timestamp: TimeInterval) -> TunerSnapshot? {
        guard !samples.isEmpty else { return nil }

        var filtered = samples
        filtered.withUnsafeMutableBufferPointer { buf in
            if let base = buf.baseAddress {
                conditioner.filterStream(base, count: buf.count)
            }
        }

        var latestSnapshot: TunerSnapshot?
        for s in filtered {
            ringBuffer[ringWritePos] = s
            ringWritePos = (ringWritePos + 1) % frameSize
            totalSamplesIngested += 1
            samplesAccumulatedSinceLastHop += 1

            if totalSamplesIngested >= frameSize && samplesAccumulatedSinceLastHop >= hopSize {
                samplesAccumulatedSinceLastHop = 0
                latestSnapshot = runAnalysisFrame(timestamp: timestamp)
            }
        }
        return latestSnapshot
    }

    private func runAnalysisFrame(timestamp: TimeInterval) -> TunerSnapshot {
        // Linearize circular ring buffer oldest -> newest
        let firstPartCount = frameSize - ringWritePos
        for i in 0..<firstPartCount {
            orderedFrame[i] = ringBuffer[ringWritePos + i]
        }
        for i in 0..<ringWritePos {
            orderedFrame[firstPartCount + i] = ringBuffer[i]
        }

        // Stage 1 & 2: Conditioning, Adaptive Noise Gate & Pluck Onset
        let info = conditioner.analyzeFrame(
            orderedFrame,
            recentHopCount: hopSize,
            lastFrameWasTonal: lastFrameWasTonal
        )

        if info.isOnset {
            tracker.notifyOnset()
        }

        // Stage 3 & 4: Pitch Detection & Temporal Tracking
        let tracked: PitchTracker.TrackedPitch?
        if info.passesGate && !info.isInTransientBlanking {
            let estimate = detector.detectPitch(
                frame: orderedFrame,
                previousFrequencyHz: info.isOnset ? nil : tracker.currentFrequencyHz,
                isDecaying: info.isDecaying
            )
            if estimate == nil && !info.isOnset {
                // Non-tonal frame clearing energy gate (e.g., loud room AC/chatter/hum) -> learn ambient noise spectrum!
                detector.updateAmbientNoiseProfile(frame: orderedFrame)
            }
            lastFrameWasTonal = (estimate != nil)
            tracked = tracker.update(estimate: estimate, isDecaying: info.isDecaying)
        } else if info.isInTransientBlanking {
            // Brief pick-attack blanking (~21ms): hold clean state without polluting median filter
            tracked = nil
        } else {
            // Gate closed -> learn room ambient noise floor spectrum for Wiener denoising
            detector.updateAmbientNoiseProfile(frame: orderedFrame)
            lastFrameWasTonal = false
            tracked = tracker.update(estimate: nil)
        }

        // Stage 5: GuitarTuna + Soundcorset State Machine
        return stateMachine.process(
            tracked: tracked,
            rmsDB: info.rmsDB,
            noiseFloorDB: info.noiseFloorDB,
            timestamp: timestamp
        )
    }
}
