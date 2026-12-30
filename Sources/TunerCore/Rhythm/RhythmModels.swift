import Foundation

/// Standard musical time signatures supported by the sample-accurate Rhythm Studio.
public enum TimeSignature: String, CaseIterable, Identifiable, Codable, Sendable {
    case fourFour = "4/4"
    case threeFour = "3/4"
    case sixEight = "6/8"
    case twoFour = "2/4"
    case fiveFour = "5/4"

    public var id: String { rawValue }

    public var beatsPerBar: Int {
        switch self {
        case .fourFour: return 4
        case .threeFour: return 3
        case .sixEight: return 6
        case .twoFour: return 2
        case .fiveFour: return 5
        }
    }
}

/// Subdivision grid per beat.
public enum BeatSubdivision: Int, CaseIterable, Identifiable, Codable, Sendable {
    case quarter = 1
    case eighth = 2
    case triplet = 3
    case sixteenth = 4

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .quarter: return "1/4"
        case .eighth: return "1/8"
        case .triplet: return "1/8T"
        case .sixteenth: return "1/16"
        }
    }
}

/// Synthesized backing groove styles (Fender Tune + Soundcorset inspired).
public enum DrumGrooveStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case metronome = "Click"
    case rock = "Rock"
    case folk = "Folk"
    case bluesShuffle = "Blues"
    case funk = "Funk"
    case bossaNova = "Bossa"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .metronome: return "Studio Woodblock Click"
        case .rock: return "8th Driving Backbeat"
        case .folk: return "Warm Acoustic Pulse"
        case .bluesShuffle: return "Triplet Swing Shuffle"
        case .funk: return "Syncopated 16th Groove"
        case .bossaNova: return "Cross-Stick Clave"
        }
    }

    public var preferredSubdivision: BeatSubdivision {
        switch self {
        case .metronome: return .quarter
        case .rock, .folk: return .eighth
        case .bluesShuffle: return .triplet
        case .funk, .bossaNova: return .sixteenth
        }
    }
}

/// One Roman-numeral step inside a transposable chord progression.
public struct ProgressionStep: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    /// Semitone offset from the progression's key center (e.g. 0 = I, 7 = V, 9 = vi, 5 = IV).
    public let semitoneOffset: Int
    public let quality: ChordQuality
    public let romanLabel: String

    public init(id: Int, semitoneOffset: Int, quality: ChordQuality, romanLabel: String) {
        self.id = id
        self.semitoneOffset = semitoneOffset
        self.quality = quality
        self.romanLabel = romanLabel
    }

    public func chord(inKey key: PitchClass) -> ChordDefinition {
        ChordDefinition(root: key.transposed(by: semitoneOffset), quality: quality)
    }
}

/// Curated jam-along chord progression preset (iReal Pro / Fender Tune style).
public struct ChordProgressionPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let styleTag: String
    public let defaultBPM: Double
    public let defaultGroove: DrumGrooveStyle
    public let steps: [ProgressionStep]

    public func chords(inKey key: PitchClass) -> [ChordDefinition] {
        steps.map { $0.chord(inKey: key) }
    }

    public static let popAnthem = ChordProgressionPreset(
        id: "pop-1564",
        name: "Pop Anthem",
        styleTag: "I – V – vi – IV",
        defaultBPM: 100,
        defaultGroove: .rock,
        steps: [
            ProgressionStep(id: 0, semitoneOffset: 0, quality: .major, romanLabel: "I"),
            ProgressionStep(id: 1, semitoneOffset: 7, quality: .major, romanLabel: "V"),
            ProgressionStep(id: 2, semitoneOffset: 9, quality: .minor, romanLabel: "vi"),
            ProgressionStep(id: 3, semitoneOffset: 5, quality: .major, romanLabel: "IV")
        ]
    )

    public static let acousticFolk = ChordProgressionPreset(
        id: "folk-6415",
        name: "Acoustic Folk",
        styleTag: "vi – IV – I – V",
        defaultBPM: 92,
        defaultGroove: .folk,
        steps: [
            ProgressionStep(id: 0, semitoneOffset: 9, quality: .minor, romanLabel: "vi"),
            ProgressionStep(id: 1, semitoneOffset: 5, quality: .major, romanLabel: "IV"),
            ProgressionStep(id: 2, semitoneOffset: 0, quality: .major, romanLabel: "I"),
            ProgressionStep(id: 3, semitoneOffset: 7, quality: .major, romanLabel: "V")
        ]
    )

    public static let bluesShuffle = ChordProgressionPreset(
        id: "blues-145",
        name: "Blues Turnaround",
        styleTag: "I7 – IV7 – I7 – V7",
        defaultBPM: 88,
        defaultGroove: .bluesShuffle,
        steps: [
            ProgressionStep(id: 0, semitoneOffset: 0, quality: .dominant7, romanLabel: "I7"),
            ProgressionStep(id: 1, semitoneOffset: 5, quality: .dominant7, romanLabel: "IV7"),
            ProgressionStep(id: 2, semitoneOffset: 0, quality: .dominant7, romanLabel: "I7"),
            ProgressionStep(id: 3, semitoneOffset: 7, quality: .dominant7, romanLabel: "V7")
        ]
    )

    public static let jazzTwoFiveOne = ChordProgressionPreset(
        id: "jazz-2516",
        name: "Jazz ii–V–I",
        styleTag: "ii7 – V7 – Imaj7 – VI7",
        defaultBPM: 108,
        defaultGroove: .bossaNova,
        steps: [
            ProgressionStep(id: 0, semitoneOffset: 2, quality: .minor7, romanLabel: "ii7"),
            ProgressionStep(id: 1, semitoneOffset: 7, quality: .dominant7, romanLabel: "V7"),
            ProgressionStep(id: 2, semitoneOffset: 0, quality: .major7, romanLabel: "Imaj7"),
            ProgressionStep(id: 3, semitoneOffset: 9, quality: .dominant7, romanLabel: "VI7")
        ]
    )

    public static let indieRock = ChordProgressionPreset(
        id: "indie-1344m",
        name: "Indie Alt-Rock",
        styleTag: "I – III7 – IV – iv",
        defaultBPM: 92,
        defaultGroove: .rock,
        steps: [
            ProgressionStep(id: 0, semitoneOffset: 0, quality: .major, romanLabel: "I"),
            ProgressionStep(id: 1, semitoneOffset: 4, quality: .dominant7, romanLabel: "III7"),
            ProgressionStep(id: 2, semitoneOffset: 5, quality: .major, romanLabel: "IV"),
            ProgressionStep(id: 3, semitoneOffset: 5, quality: .minor, romanLabel: "iv")
        ]
    )

    public static let funkGroove = ChordProgressionPreset(
        id: "funk-i7-iv7",
        name: "Funk Jam",
        styleTag: "i7 – IV9 – i7 – V7",
        defaultBPM: 104,
        defaultGroove: .funk,
        steps: [
            ProgressionStep(id: 0, semitoneOffset: 0, quality: .minor7, romanLabel: "i7"),
            ProgressionStep(id: 1, semitoneOffset: 5, quality: .dominant9, romanLabel: "IV9"),
            ProgressionStep(id: 2, semitoneOffset: 0, quality: .minor7, romanLabel: "i7"),
            ProgressionStep(id: 3, semitoneOffset: 7, quality: .dominant7, romanLabel: "V7")
        ]
    )

    public static let all: [ChordProgressionPreset] = [
        popAnthem, acousticFolk, bluesShuffle, jazzTwoFiveOne, indieRock, funkGroove
    ]
}

/// Real-time immutable snapshot of the Rhythm Studio published to SwiftUI.
public struct RhythmSnapshot: Sendable, Equatable {
    public let isPlaying: Bool
    public let bpm: Double
    /// 0-based active beat index within the bar (`0 ..< beatsPerBar`).
    public let currentBeat: Int
    /// 0-based total bars elapsed since start.
    public let currentBar: Int
    /// Active chord step index inside the active progression.
    public let activeProgressionIndex: Int
    public let beatsPerBar: Int
    public let pulseNonce: UInt64

    public static let idle = RhythmSnapshot(
        isPlaying: false,
        bpm: 100,
        currentBeat: 0,
        currentBar: 0,
        activeProgressionIndex: 0,
        beatsPerBar: 4,
        pulseNonce: 0
    )

    public init(
        isPlaying: Bool,
        bpm: Double,
        currentBeat: Int,
        currentBar: Int,
        activeProgressionIndex: Int,
        beatsPerBar: Int,
        pulseNonce: UInt64
    ) {
        self.isPlaying = isPlaying
        self.bpm = bpm
        self.currentBeat = currentBeat
        self.currentBar = currentBar
        self.activeProgressionIndex = activeProgressionIndex
        self.beatsPerBar = beatsPerBar
        self.pulseNonce = pulseNonce
    }
}
