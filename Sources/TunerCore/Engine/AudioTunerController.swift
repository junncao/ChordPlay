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
    /// True when constructed via `.preview(...)` for SwiftUI previews or headless screenshot rendering.
    public let isPreviewInstance: Bool

    private let audioEngine = AVAudioEngine()
    private let synth = ReferenceToneSynth()
    private var sourceNode: AVAudioSourceNode?

    // Dedicated DSP processing queue (never runs heavy math on UI thread or CoreAudio IO thread)
    private let dspQueue = DispatchQueue(label: "com.chordplay.tuner.dsp", qos: .userInteractive)
    private let dspWorker = DSPStreamWorker()
    private var lastObservedLockNonce: UInt64 = 0
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?

    public init(settings: TunerSettings = TunerSettings(), isPreview: Bool = false) {
        self.settings = settings
        self.isPreviewInstance = isPreview
        self.dspWorker.updateSettings(settings)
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
        isPitchForkPlaying: Bool = false
    ) -> AudioTunerController {
        let c = AudioTunerController(settings: settings, isPreview: true)
        c.snapshot = snapshot
        c.permissionState = .granted
        c.isRunning = isRunning
        c.isPitchForkPlaying = isPitchForkPlaying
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
            dspWorker.configure(sampleRate: sampleRate, settings: settings)

            // Attach playback source node for Karplus-Strong plucks, Pitch Fork & Lock Chime
            if sourceNode == nil {
                let outputFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
                let localSynth = self.synth
                let node = AVAudioSourceNode(format: outputFormat) { _, _, frameCount, audioBufferList -> OSStatus in
                    let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                    guard let buffer = abl.first, let mData = buffer.mData else { return noErr }
                    let ptr = mData.assumingMemoryBound(to: Float.self)
                    localSynth.render(into: ptr, frameCount: Int(frameCount))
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
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
                guard let channelData = buffer.floatChannelData?[0] else { return }
                let count = Int(buffer.frameLength)
                guard count > 0 else { return }
                let samples = Array(UnsafeBufferPointer(start: channelData, count: count))
                let now = ProcessInfo.processInfo.systemUptime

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
        isPitchForkPlaying = false
        isRunning = false
    }

    // MARK: - User Interactions

    public func selectManualString(_ string: InstrumentString) {
        settings.isAutoStringMode = false
        dspQueue.async { [dspWorker] in
            dspWorker.selectManualString(string)
        }
        let targetHz = string.targetFrequencyHz(a4Hz: settings.a4ReferenceHz, temperament: settings.temperament)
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
        synth.playPluck(frequencyHz: targetHz)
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
    }

    // MARK: - Internal

    private func applySettingsChange() {
        let current = settings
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
    }

    private func handleNewSnapshot(_ newSnapshot: TunerSnapshot) {
        snapshot = newSnapshot
        if newSnapshot.lockEventNonce != lastObservedLockNonce {
            lastObservedLockNonce = newSnapshot.lockEventNonce
            if settings.chimeOnLock {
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
            tracked = tracker.update(estimate: estimate)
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
