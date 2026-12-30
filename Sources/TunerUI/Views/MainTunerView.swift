import SwiftUI
import TunerCore

/// Commercial-grade Zero-Scroll Studio Tuner Interface fusing:
/// - GuitarTuna × Fender Tune (Horizon Meter + Sculpted Rosewood Headstock + Vibrating Strings + Celebration Banner)
/// - Soundcorset × Tunable × Peterson (Precision Analog Dial + Dual-Track Optical Strobe + Pitch Timeline)
/// - Thumb-reachable Bottom Floating Glass Dock & Peripheral-Vision Stage Glow
public struct MainTunerView: View {
    @ObservedObject public var controller: AudioTunerController
    private let initialChordSubMode: ChordStudioSubMode
    private let initialChordRoot: PitchClass
    private let initialChordQuality: ChordQuality
    private let initialChordVoicingIndex: Int
    private let initialChordLabelMode: FretLabelMode
    private let initialChordCapoFret: Int
    @State private var showInstrumentPicker = false
    @State private var showSettings = false
    @State private var wasInTuneZone = false
    @Namespace private var dockNamespace

    public init(
        controller: AudioTunerController,
        initialChordSubMode: ChordStudioSubMode = .library,
        initialChordRoot: PitchClass = .c,
        initialChordQuality: ChordQuality = .major,
        initialChordVoicingIndex: Int = 0,
        initialChordLabelMode: FretLabelMode = .fingers,
        initialChordCapoFret: Int = 0
    ) {
        self.controller = controller
        self.initialChordSubMode = initialChordSubMode
        self.initialChordRoot = initialChordRoot
        self.initialChordQuality = initialChordQuality
        self.initialChordVoicingIndex = initialChordVoicingIndex
        self.initialChordLabelMode = initialChordLabelMode
        self.initialChordCapoFret = initialChordCapoFret
    }

    private var activeCentsForGlow: Double? {
        switch controller.settings.displayMode {
        case .headstock: return controller.snapshot.stringCents
        case .chromatic: return controller.snapshot.chromatic?.cents
        case .chords, .rhythm, .pitchFork: return nil
        }
    }

    private var isLockedNow: Bool {
        if controller.settings.displayMode == .headstock, case .lockedInTune = controller.snapshot.guidance {
            return true
        }
        if controller.settings.displayMode == .chromatic,
           controller.snapshot.isSignalActive,
           let c = controller.snapshot.chromatic?.cents,
           abs(c) <= controller.settings.accuracyMode.inTuneToleranceCents {
            return true
        }
        return false
    }

    private var allStringsTuned: Bool {
        let total = controller.settings.activePreset.strings.count
        return total > 0 && controller.snapshot.tunedStringIDs.count >= total
    }

    public var body: some View {
        ZStack {
            // 1. Deep OLED Carbon Stage + Peripheral-Vision Ambient Glow (Tunable / Fender Tune signature)
            StudioTheme.background.ignoresSafeArea()

            RadialGradient(
                colors: [
                    StudioTheme.ambientGlowColor(
                        cents: activeCentsForGlow,
                        tolerance: controller.settings.accuracyMode.inTuneToleranceCents,
                        isActive: controller.snapshot.isSignalActive,
                        isLocked: isLockedNow
                    ),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.08),
                startRadius: 10,
                endRadius: 380
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.28), value: isLockedNow)
            .animation(.easeInOut(duration: 0.20), value: controller.snapshot.isSignalActive)

            // 2. Zero-Scroll Balanced Full-Viewport Layout
            VStack(spacing: 0) {
                topStudioHeader
                    .padding(.top, 6)
                    .padding(.bottom, 10)

                if controller.permissionState == .denied {
                    permissionDeniedBanner
                        .padding(.bottom, 8)
                } else if let err = controller.engineErrorMessage {
                    errorBanner(err)
                        .padding(.bottom, 8)
                }

                // Active Stage Content (edge-to-edge, zero scrolling)
                Group {
                    switch controller.settings.displayMode {
                    case .headstock:
                        guitarStage
                    case .chromatic:
                        chromaticStage
                    case .chords:
                        ChordMapView(
                            controller: controller,
                            initialSubMode: initialChordSubMode,
                            initialRoot: initialChordRoot,
                            initialQuality: initialChordQuality,
                            initialVoicingIndex: initialChordVoicingIndex,
                            initialLabelMode: initialChordLabelMode,
                            initialCapoFret: initialChordCapoFret
                        )
                    case .rhythm:
                        RhythmStudioView(controller: controller)
                    case .pitchFork:
                        PitchForkView(controller: controller)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // 3. Thumb-Reachable Floating Glass Mode Dock
                bottomGlassDock
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            guard !controller.isPreviewInstance else { return }
            controller.refreshPermissionStatus()
            if controller.permissionState == .granted {
                controller.start()
            } else if controller.permissionState == .undetermined {
                controller.requestMicrophoneAndStart()
            }
        }
        .onChange(of: isLockedNow) { _, newInZone in
            if newInZone && !wasInTuneZone && controller.settings.hapticOnLock {
                HapticsEngine.enterInTuneZone()
            }
            wasInTuneZone = newInZone
        }
        .sheet(isPresented: $showInstrumentPicker) {
            InstrumentPickerSheet(selectedPresetID: $controller.settings.selectedPresetID)
        }
        .sheet(isPresented: $showSettings) {
            TunerSettingsSheet(settings: $controller.settings)
        }
    }

    // MARK: - Minimal Studio Top Header

    private var topStudioHeader: some View {
        HStack(spacing: 10) {
            Button {
                HapticsEngine.selection()
                showInstrumentPicker = true
            } label: {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(StudioTheme.accent.opacity(0.16))
                            .frame(width: 30, height: 30)
                        Image(systemName: "guitars.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(StudioTheme.accent)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(controller.settings.activePreset.name)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(StudioTheme.textPrimary)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(StudioTheme.textMuted)
                        }
                        Text(controller.settings.activePreset.notesSummary)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(StudioTheme.textSecondary)
                    }
                }
                .padding(.leading, 6)
                .padding(.trailing, 12)
                .padding(.vertical, 6)
                .studioCard(cornerRadius: 13)
            }
            .buttonStyle(.plain)

            Spacer()

            // Live Mic Indicator / Pause Button
            Button {
                HapticsEngine.selection()
                if controller.isRunning {
                    controller.stop()
                } else {
                    controller.requestMicrophoneAndStart()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(StudioTheme.surface)
                        .overlay(Circle().stroke(StudioTheme.hardwareStroke, lineWidth: 1))
                        .frame(width: 38, height: 38)
                    Image(systemName: controller.isRunning ? "mic.fill" : "mic.slash.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(controller.isRunning ? StudioTheme.inTune : StudioTheme.outOfTune)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(controller.isRunning ? "Pause microphone" : "Start microphone")

            // Settings Button
            Button {
                HapticsEngine.selection()
                showSettings = true
            } label: {
                ZStack {
                    Circle()
                        .fill(StudioTheme.surface)
                        .overlay(Circle().stroke(StudioTheme.hardwareStroke, lineWidth: 1))
                        .frame(width: 38, height: 38)
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(StudioTheme.textPrimary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tuner settings")
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Stage 1: GuitarTuna × Fender Tune Headstock Stage

    private var guitarStage: some View {
        VStack(spacing: 10) {
            GuitarTunaMeterView(
                snapshot: controller.snapshot,
                accuracyMode: controller.settings.accuracyMode,
                preset: controller.settings.activePreset
            )

            // Celebration banner when all strings are locked in tune, or subtle progress hint
            if allStringsTuned {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(StudioTheme.inTune)
                    Text("All \(controller.settings.activePreset.strings.count) Strings In Tune!")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(StudioTheme.inTune)
                    Spacer()
                    Button {
                        HapticsEngine.selection()
                        controller.resetTunedStrings()
                    } label: {
                        Text("Tune Again")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(StudioTheme.inTune))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(StudioTheme.inTune.opacity(0.14))
                        .overlay(Capsule().stroke(StudioTheme.inTune.opacity(0.45), lineWidth: 1))
                )
                .padding(.horizontal, 16)
                .transition(.scale.combined(with: .opacity))
            }

            Spacer(minLength: 2)

            // Sculpted Interactive Guitar Headstock + Vibrating Strings
            HeadstockView(
                preset: controller.settings.activePreset,
                layout: controller.settings.effectiveHeadstockLayout,
                isLeftHanded: controller.settings.isLeftHanded,
                snapshot: controller.snapshot,
                isAutoMode: controller.settings.isAutoStringMode,
                toleranceCents: controller.settings.accuracyMode.inTuneToleranceCents,
                onSelectString: { str in
                    controller.selectManualString(str)
                }
            )
            .padding(.horizontal, 8)

            Spacer(minLength: 2)

            // Compact Ergonomic Action Strip (AUTO / MANUAL · 3+3/6L · Progress · A4)
            HStack(spacing: 8) {
                // AUTO / MANUAL Segmented Pill (GuitarTuna signature)
                Button {
                    HapticsEngine.selection()
                    controller.toggleAutoMode()
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(controller.settings.isAutoStringMode ? StudioTheme.inTune : StudioTheme.close)
                            .frame(width: 7, height: 7)
                            .shadow(color: (controller.settings.isAutoStringMode ? StudioTheme.inTune : StudioTheme.close).opacity(0.8), radius: 4)
                        Text(controller.settings.isAutoStringMode ? "AUTO" : "MANUAL")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .tracking(0.5)
                            .foregroundStyle(controller.settings.isAutoStringMode ? StudioTheme.inTune : StudioTheme.close)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        Capsule()
                            .fill((controller.settings.isAutoStringMode ? StudioTheme.inTune : StudioTheme.close).opacity(0.14))
                            .overlay(
                                Capsule().stroke(
                                    (controller.settings.isAutoStringMode ? StudioTheme.inTune : StudioTheme.close).opacity(0.42),
                                    lineWidth: 1
                                )
                            )
                    )
                }
                .buttonStyle(.plain)

                // Quick 3+3 vs 6-in-Line toggle for 6-string guitars
                if controller.settings.activePreset.category == .guitar6 {
                    Button {
                        HapticsEngine.selection()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            controller.settings.preferSixInLineForGuitar.toggle()
                        }
                    } label: {
                        Text(controller.settings.preferSixInLineForGuitar ? "6-Line" : "3+3")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(StudioTheme.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(StudioTheme.surface))
                            .overlay(Capsule().stroke(StudioTheme.hardwareStroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if !controller.snapshot.tunedStringIDs.isEmpty && !allStringsTuned {
                    Button {
                        HapticsEngine.selection()
                        controller.resetTunedStrings()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10, weight: .bold))
                            Text("\(controller.snapshot.tunedStringIDs.count)/\(controller.settings.activePreset.strings.count)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                        }
                        .foregroundStyle(StudioTheme.inTune)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(StudioTheme.surface))
                        .overlay(Capsule().stroke(StudioTheme.inTune.opacity(0.35), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                // Quick A4 calibration chip
                specPill(title: "A4", value: String(format: "%.0f", controller.settings.a4ReferenceHz))
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Stage 2: Soundcorset × Peterson Chromatic Stage

    private var chromaticStage: some View {
        VStack(spacing: 10) {
            SoundcorsetGaugeView(
                snapshot: controller.snapshot,
                accuracyMode: controller.settings.accuracyMode
            )
            .padding(.horizontal, 16)

            if controller.settings.showStrobeBand {
                StrobeBandView(
                    snapshot: controller.snapshot,
                    toleranceCents: controller.settings.accuracyMode.inTuneToleranceCents
                )
                .padding(.horizontal, 16)
            }

            PitchHistoryChartView(
                samples: controller.snapshot.pitchHistory,
                toleranceCents: controller.settings.accuracyMode.inTuneToleranceCents
            )
            .padding(.horizontal, 16)

            // Soundcorset Quick Telemetry Pills
            HStack(spacing: 8) {
                specPill(title: "A4", value: String(format: "%.0fHz", controller.settings.a4ReferenceHz))
                specPill(title: "KEY", value: controller.settings.transposition.shortLabel)
                specPill(title: "TOL", value: controller.settings.accuracyMode == .pro ? "±2¢" : "±4¢")
                if controller.settings.temperament != .equal12TET {
                    specPill(title: "TEMP", value: "Custom")
                }
                Spacer()
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Floating Bottom Glass Tab Dock (5-Tab Thumb-Reachable Studio Ergonomics)

    private var bottomGlassDock: some View {
        HStack(spacing: 3) {
            ForEach(TunerDisplayMode.allCases) { mode in
                let isSelected = controller.settings.displayMode == mode
                Button {
                    HapticsEngine.selection()
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                        controller.settings.displayMode = mode
                    }
                } label: {
                    VStack(spacing: 2.5) {
                        Image(systemName: dockIcon(for: mode))
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(mode.rawValue)
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(StudioTheme.surfaceElevated)
                                .overlay(
                                    Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1)
                                )
                                .matchedGeometryEffect(id: "dockPill", in: dockNamespace)
                        }
                    }
                    .foregroundStyle(isSelected ? StudioTheme.textPrimary : StudioTheme.textMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            Capsule()
                .fill(StudioTheme.surface.opacity(0.95))
                .overlay(Capsule().stroke(StudioTheme.hardwareStroke, lineWidth: 1))
                .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
        )
        .padding(.horizontal, 14)
    }

    private func dockIcon(for mode: TunerDisplayMode) -> String {
        switch mode {
        case .headstock: return "guitars"
        case .chromatic: return "gauge.with.dots.needle.50percent"
        case .chords: return "rectangle.grid.3x2.fill"
        case .rhythm: return "metronome.fill"
        case .pitchFork: return "tuningfork"
        }
    }

    private func specPill(title: String, value: String) -> some View {
        Button {
            HapticsEngine.selection()
            showSettings = true
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(StudioTheme.textMuted)
                Text(value)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioTheme.textPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(StudioTheme.surface))
            .overlay(Capsule().stroke(StudioTheme.hardwareStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Permission & Error Banners

    private var permissionDeniedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "mic.slash.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(StudioTheme.outOfTune)
            VStack(alignment: .leading, spacing: 2) {
                Text("Microphone Access Required")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                Text("Enable Microphone in iOS Settings so ChordPlay Tuner can hear your instrument.")
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.textSecondary)
            }
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(StudioTheme.outOfTune.opacity(0.14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(StudioTheme.outOfTune.opacity(0.40), lineWidth: 1))
        )
        .padding(.horizontal, 16)
    }

    private func errorBanner(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(StudioTheme.outOfTune)
            .padding(9)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(StudioTheme.outOfTune.opacity(0.12)))
            .padding(.horizontal, 16)
    }
}
