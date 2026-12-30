import Foundation

/// Persisted rhythm studio preferences (survives app launches across iOS & macOS).
public struct SavedRhythmState: Codable, Equatable, Sendable {
    public var bpm: Double
    public var timeSignature: TimeSignature
    public var subdivision: BeatSubdivision
    public var groove: DrumGrooveStyle
    public var enableChordLooper: Bool
    public var selectedProgressionID: String
    public var progressionKey: PitchClass
    public var speedTrainerEnabled: Bool
    public var speedTargetBPM: Double
    public var speedStepBPM: Double
    public var speedBarsPerStep: Int

    public init(
        bpm: Double = 100.0,
        timeSignature: TimeSignature = .fourFour,
        subdivision: BeatSubdivision = .eighth,
        groove: DrumGrooveStyle = .rock,
        enableChordLooper: Bool = true,
        selectedProgressionID: String = ChordProgressionPreset.popAnthem.id,
        progressionKey: PitchClass = .c,
        speedTrainerEnabled: Bool = false,
        speedTargetBPM: Double = 130.0,
        speedStepBPM: Double = 5.0,
        speedBarsPerStep: Int = 4
    ) {
        self.bpm = bpm
        self.timeSignature = timeSignature
        self.subdivision = subdivision
        self.groove = groove
        self.enableChordLooper = enableChordLooper
        self.selectedProgressionID = selectedProgressionID
        self.progressionKey = progressionKey
        self.speedTrainerEnabled = speedTrainerEnabled
        self.speedTargetBPM = speedTargetBPM
        self.speedStepBPM = speedStepBPM
        self.speedBarsPerStep = speedBarsPerStep
    }
}

/// Centralized commercial-grade `UserDefaults` persistence for Settings, Favorite Chords,
/// Custom 4-Bar Song Progressions, and Rhythm Studio preferences.
public final class StudioPersistenceStore: Sendable {
    private let suiteName: String?

    private static let settingsKey = "com.chordplay.studio.settings.v2"
    private static let legacySettingsKey = "com.chordplay.tuner.settings.v1"
    private static let favoritesKey = "com.chordplay.studio.favorites.v1"
    private static let customBarsKey = "com.chordplay.studio.customProgression.v1"
    private static let rhythmKey = "com.chordplay.studio.rhythm.v1"

    public static let shared = StudioPersistenceStore(suiteName: nil)

    public init(suiteName: String?) {
        self.suiteName = suiteName
    }

    private var defaults: UserDefaults {
        if let suiteName, let custom = UserDefaults(suiteName: suiteName) {
            return custom
        }
        return .standard
    }

    // MARK: - Default Starter Content

    public static let defaultFavoriteChords: [ChordDefinition] = [
        ChordDefinition(root: .c, quality: .major),
        ChordDefinition(root: .g, quality: .major),
        ChordDefinition(root: .a, quality: .minor7),
        ChordDefinition(root: .f, quality: .major7)
    ]

    /// Iconic alt-rock starter custom progression (I – III – IV – iv in G -> G, B, C, Cm).
    public static let defaultCustomSteps: [ProgressionStep] = [
        ProgressionStep(id: 0, semitoneOffset: 0, quality: .major, romanLabel: "Bar 1"),
        ProgressionStep(id: 1, semitoneOffset: 4, quality: .major, romanLabel: "Bar 2"),
        ProgressionStep(id: 2, semitoneOffset: 5, quality: .major, romanLabel: "Bar 3"),
        ProgressionStep(id: 3, semitoneOffset: 5, quality: .minor, romanLabel: "Bar 4")
    ]

    // MARK: - Settings

    public func loadSettings() -> TunerSettings {
        let d = defaults
        if let data = d.data(forKey: Self.settingsKey),
           let decoded = try? JSONDecoder().decode(TunerSettings.self, from: data) {
            return decoded
        }
        if let legacy = d.data(forKey: Self.legacySettingsKey),
           let decoded = try? JSONDecoder().decode(TunerSettings.self, from: legacy) {
            return decoded
        }
        return TunerSettings()
    }

    public func saveSettings(_ settings: TunerSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.settingsKey)
        }
    }

    // MARK: - Favorite Chords

    public func loadFavoriteChords() -> [ChordDefinition] {
        guard let data = defaults.data(forKey: Self.favoritesKey),
              let decoded = try? JSONDecoder().decode([ChordDefinition].self, from: data) else {
            return Self.defaultFavoriteChords
        }
        return decoded
    }

    public func saveFavoriteChords(_ chords: [ChordDefinition]) {
        if let data = try? JSONEncoder().encode(chords) {
            defaults.set(data, forKey: Self.favoritesKey)
        }
    }

    // MARK: - Custom 4-Bar Progression

    public func loadCustomProgressionSteps() -> [ProgressionStep] {
        guard let data = defaults.data(forKey: Self.customBarsKey),
              let decoded = try? JSONDecoder().decode([ProgressionStep].self, from: data),
              decoded.count == 4 else {
            return Self.defaultCustomSteps
        }
        return decoded
    }

    public func saveCustomProgressionSteps(_ steps: [ProgressionStep]) {
        if let data = try? JSONEncoder().encode(steps) {
            defaults.set(data, forKey: Self.customBarsKey)
        }
    }

    // MARK: - Rhythm Preferences

    public func loadRhythmState() -> SavedRhythmState {
        guard let data = defaults.data(forKey: Self.rhythmKey),
              let decoded = try? JSONDecoder().decode(SavedRhythmState.self, from: data) else {
            return SavedRhythmState()
        }
        return decoded
    }

    public func saveRhythmState(_ state: SavedRhythmState) {
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Self.rhythmKey)
        }
    }

    // MARK: - Reset

    public func resetAll() {
        let d = defaults
        d.removeObject(forKey: Self.settingsKey)
        d.removeObject(forKey: Self.legacySettingsKey)
        d.removeObject(forKey: Self.favoritesKey)
        d.removeObject(forKey: Self.customBarsKey)
        d.removeObject(forKey: Self.rhythmKey)
    }
}
