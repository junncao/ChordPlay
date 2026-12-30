import Foundation

/// Visual headstock geometry (GuitarTuna supports 3+3 acoustic/Gibson, 6-in-line Strat, 4-string, etc.).
public enum HeadstockLayout: String, CaseIterable, Identifiable, Codable, Sendable {
    case threePlusThree = "3 + 3 (Acoustic / Gibson)"
    case sixInLine = "6-in-Line (Strat / Tele)"
    case fourTwoPlusTwo = "2 + 2 (Ukulele / Violin)"
    case fourInLine = "4-in-Line (Bass)"
    case fiveFourPlusOne = "4 + 1 (5-String Bass)"
    case sevenFourPlusThree = "4 + 3 (7-String Guitar)"

    public var id: String { rawValue }
}

/// Instrument category for filtering presets & frequency bounds.
public enum InstrumentCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case guitar6 = "Guitar (6-String)"
    case guitar7 = "Guitar (7-String)"
    case bass4 = "Bass (4-String)"
    case bass5 = "Bass (5-String)"
    case ukulele = "Ukulele"
    case violin = "Violin & Strings"

    public var id: String { rawValue }
}

/// A single open string definition within a tuning preset.
public struct InstrumentString: Identifiable, Hashable, Codable, Sendable {
    /// 1-based physical string number (e.g. 6 = Low E, 1 = High E on standard guitar).
    public let stringNumber: Int
    /// Concert MIDI note number of the open string (e.g. E2 = 40, A2 = 45, D3 = 50, G3 = 55, B3 = 59, E4 = 64).
    public let midiNote: Int
    /// Visual peg label (e.g. "E", "A", "D", "G", "B", "e").
    public let label: String

    public var id: String { "\(stringNumber)-\(midiNote)" }

    public init(stringNumber: Int, midiNote: Int, label: String) {
        self.stringNumber = stringNumber
        self.midiNote = midiNote
        self.label = label
    }

    public func targetFrequencyHz(a4Hz: Double = 440.0, temperament: Temperament = .equal12TET) -> Double {
        NoteMath.frequencyForMidi(midiNote, a4Hz: a4Hz, temperament: temperament)
    }
}

/// A complete instrument tuning preset (GuitarTuna-style library).
public struct TuningPreset: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let category: InstrumentCategory
    public let defaultHeadstock: HeadstockLayout
    /// Ordered from lowest/thickest string (left side of nut) to highest/thinnest string (right side).
    public let strings: [InstrumentString]
    /// Recommended DSP lower frequency bound (Hz).
    public let minDetectHz: Double
    /// Recommended DSP upper frequency bound (Hz).
    public let maxDetectHz: Double

    public init(
        id: String,
        name: String,
        subtitle: String,
        category: InstrumentCategory,
        defaultHeadstock: HeadstockLayout,
        strings: [InstrumentString],
        minDetectHz: Double,
        maxDetectHz: Double
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.category = category
        self.defaultHeadstock = defaultHeadstock
        self.strings = strings
        self.minDetectHz = minDetectHz
        self.maxDetectHz = maxDetectHz
    }

    /// Summary string like "E A D G B E".
    public var notesSummary: String {
        strings.map { $0.label }.joined(separator: " ")
    }
}

/// Built-in commercial library of GuitarTuna-inspired presets.
public enum InstrumentPresets {
    public static let guitarStandard = TuningPreset(
        id: "guitar-standard",
        name: "Standard",
        subtitle: "Most popular 6-string guitar tuning",
        category: .guitar6,
        defaultHeadstock: .threePlusThree,
        strings: [
            InstrumentString(stringNumber: 6, midiNote: 40, label: "E"),
            InstrumentString(stringNumber: 5, midiNote: 45, label: "A"),
            InstrumentString(stringNumber: 4, midiNote: 50, label: "D"),
            InstrumentString(stringNumber: 3, midiNote: 55, label: "G"),
            InstrumentString(stringNumber: 2, midiNote: 59, label: "B"),
            InstrumentString(stringNumber: 1, midiNote: 64, label: "E")
        ],
        minDetectHz: 55.0,
        maxDetectHz: 1_200.0
    )

    public static let guitarDropD = TuningPreset(
        id: "guitar-drop-d",
        name: "Drop D",
        subtitle: "Rock, folk & heavy riffs",
        category: .guitar6,
        defaultHeadstock: .threePlusThree,
        strings: [
            InstrumentString(stringNumber: 6, midiNote: 38, label: "D"),
            InstrumentString(stringNumber: 5, midiNote: 45, label: "A"),
            InstrumentString(stringNumber: 4, midiNote: 50, label: "D"),
            InstrumentString(stringNumber: 3, midiNote: 55, label: "G"),
            InstrumentString(stringNumber: 2, midiNote: 59, label: "B"),
            InstrumentString(stringNumber: 1, midiNote: 64, label: "E")
        ],
        minDetectHz: 50.0,
        maxDetectHz: 1_200.0
    )

    public static let guitarHalfStepDown = TuningPreset(
        id: "guitar-eb-standard",
        name: "Half-Step Down (Eb)",
        subtitle: "Nirvana, Guns N' Roses, Hendrix",
        category: .guitar6,
        defaultHeadstock: .threePlusThree,
        strings: [
            InstrumentString(stringNumber: 6, midiNote: 39, label: "Eb"),
            InstrumentString(stringNumber: 5, midiNote: 44, label: "Ab"),
            InstrumentString(stringNumber: 4, midiNote: 49, label: "Db"),
            InstrumentString(stringNumber: 3, midiNote: 54, label: "Gb"),
            InstrumentString(stringNumber: 2, midiNote: 58, label: "Bb"),
            InstrumentString(stringNumber: 1, midiNote: 63, label: "Eb")
        ],
        minDetectHz: 52.0,
        maxDetectHz: 1_200.0
    )

    public static let guitarFullStepDown = TuningPreset(
        id: "guitar-d-standard",
        name: "Full-Step Down (D)",
        subtitle: "Warm acoustic & alternative rock",
        category: .guitar6,
        defaultHeadstock: .threePlusThree,
        strings: [
            InstrumentString(stringNumber: 6, midiNote: 38, label: "D"),
            InstrumentString(stringNumber: 5, midiNote: 43, label: "G"),
            InstrumentString(stringNumber: 4, midiNote: 48, label: "C"),
            InstrumentString(stringNumber: 3, midiNote: 53, label: "F"),
            InstrumentString(stringNumber: 2, midiNote: 57, label: "A"),
            InstrumentString(stringNumber: 1, midiNote: 62, label: "D")
        ],
        minDetectHz: 50.0,
        maxDetectHz: 1_200.0
    )

    public static let guitarDADGAD = TuningPreset(
        id: "guitar-dadgad",
        name: "DADGAD",
        subtitle: "Celtic, folk & acoustic fingerstyle",
        category: .guitar6,
        defaultHeadstock: .threePlusThree,
        strings: [
            InstrumentString(stringNumber: 6, midiNote: 38, label: "D"),
            InstrumentString(stringNumber: 5, midiNote: 45, label: "A"),
            InstrumentString(stringNumber: 4, midiNote: 50, label: "D"),
            InstrumentString(stringNumber: 3, midiNote: 55, label: "G"),
            InstrumentString(stringNumber: 2, midiNote: 57, label: "A"),
            InstrumentString(stringNumber: 1, midiNote: 62, label: "D")
        ],
        minDetectHz: 50.0,
        maxDetectHz: 1_200.0
    )

    public static let guitarOpenG = TuningPreset(
        id: "guitar-open-g",
        name: "Open G",
        subtitle: "Blues, slide & Rolling Stones",
        category: .guitar6,
        defaultHeadstock: .threePlusThree,
        strings: [
            InstrumentString(stringNumber: 6, midiNote: 38, label: "D"),
            InstrumentString(stringNumber: 5, midiNote: 43, label: "G"),
            InstrumentString(stringNumber: 4, midiNote: 50, label: "D"),
            InstrumentString(stringNumber: 3, midiNote: 55, label: "G"),
            InstrumentString(stringNumber: 2, midiNote: 59, label: "B"),
            InstrumentString(stringNumber: 1, midiNote: 62, label: "D")
        ],
        minDetectHz: 50.0,
        maxDetectHz: 1_200.0
    )

    public static let guitarOpenD = TuningPreset(
        id: "guitar-open-d",
        name: "Open D",
        subtitle: "Folk, ambient & acoustic resonance",
        category: .guitar6,
        defaultHeadstock: .threePlusThree,
        strings: [
            InstrumentString(stringNumber: 6, midiNote: 38, label: "D"),
            InstrumentString(stringNumber: 5, midiNote: 45, label: "A"),
            InstrumentString(stringNumber: 4, midiNote: 50, label: "D"),
            InstrumentString(stringNumber: 3, midiNote: 54, label: "F#"),
            InstrumentString(stringNumber: 2, midiNote: 57, label: "A"),
            InstrumentString(stringNumber: 1, midiNote: 62, label: "D")
        ],
        minDetectHz: 50.0,
        maxDetectHz: 1_200.0
    )

    public static let guitarDropC = TuningPreset(
        id: "guitar-drop-c",
        name: "Drop C",
        subtitle: "Heavy rock & modern metal",
        category: .guitar6,
        defaultHeadstock: .sixInLine,
        strings: [
            InstrumentString(stringNumber: 6, midiNote: 36, label: "C"),
            InstrumentString(stringNumber: 5, midiNote: 43, label: "G"),
            InstrumentString(stringNumber: 4, midiNote: 48, label: "C"),
            InstrumentString(stringNumber: 3, midiNote: 53, label: "F"),
            InstrumentString(stringNumber: 2, midiNote: 57, label: "A"),
            InstrumentString(stringNumber: 1, midiNote: 62, label: "D")
        ],
        minDetectHz: 45.0,
        maxDetectHz: 1_200.0
    )

    public static let guitar7Standard = TuningPreset(
        id: "guitar7-standard",
        name: "7-String Standard",
        subtitle: "B E A D G B E",
        category: .guitar7,
        defaultHeadstock: .sevenFourPlusThree,
        strings: [
            InstrumentString(stringNumber: 7, midiNote: 35, label: "B"),
            InstrumentString(stringNumber: 6, midiNote: 40, label: "E"),
            InstrumentString(stringNumber: 5, midiNote: 45, label: "A"),
            InstrumentString(stringNumber: 4, midiNote: 50, label: "D"),
            InstrumentString(stringNumber: 3, midiNote: 55, label: "G"),
            InstrumentString(stringNumber: 2, midiNote: 59, label: "B"),
            InstrumentString(stringNumber: 1, midiNote: 64, label: "E")
        ],
        minDetectHz: 42.0,
        maxDetectHz: 1_200.0
    )

    public static let bass4Standard = TuningPreset(
        id: "bass4-standard",
        name: "Bass 4-String Standard",
        subtitle: "E1 A1 D2 G2",
        category: .bass4,
        defaultHeadstock: .fourInLine,
        strings: [
            InstrumentString(stringNumber: 4, midiNote: 28, label: "E"),
            InstrumentString(stringNumber: 3, midiNote: 33, label: "A"),
            InstrumentString(stringNumber: 2, midiNote: 38, label: "D"),
            InstrumentString(stringNumber: 1, midiNote: 43, label: "G")
        ],
        minDetectHz: 30.0,
        maxDetectHz: 500.0
    )

    public static let bass5Standard = TuningPreset(
        id: "bass5-standard",
        name: "Bass 5-String Standard",
        subtitle: "B0 E1 A1 D2 G2",
        category: .bass5,
        defaultHeadstock: .fiveFourPlusOne,
        strings: [
            InstrumentString(stringNumber: 5, midiNote: 23, label: "B"),
            InstrumentString(stringNumber: 4, midiNote: 28, label: "E"),
            InstrumentString(stringNumber: 3, midiNote: 33, label: "A"),
            InstrumentString(stringNumber: 2, midiNote: 38, label: "D"),
            InstrumentString(stringNumber: 1, midiNote: 43, label: "G")
        ],
        minDetectHz: 26.0,
        maxDetectHz: 500.0
    )

    public static let ukuleleStandard = TuningPreset(
        id: "ukulele-standard",
        name: "Ukulele Standard",
        subtitle: "High-G Soprano / Concert / Tenor",
        category: .ukulele,
        defaultHeadstock: .fourTwoPlusTwo,
        strings: [
            InstrumentString(stringNumber: 4, midiNote: 67, label: "G"),
            InstrumentString(stringNumber: 3, midiNote: 60, label: "C"),
            InstrumentString(stringNumber: 2, midiNote: 64, label: "E"),
            InstrumentString(stringNumber: 1, midiNote: 69, label: "A")
        ],
        minDetectHz: 150.0,
        maxDetectHz: 1_800.0
    )

    public static let violinStandard = TuningPreset(
        id: "violin-standard",
        name: "Violin Standard",
        subtitle: "G3 D4 A4 E5",
        category: .violin,
        defaultHeadstock: .fourTwoPlusTwo,
        strings: [
            InstrumentString(stringNumber: 4, midiNote: 55, label: "G"),
            InstrumentString(stringNumber: 3, midiNote: 62, label: "D"),
            InstrumentString(stringNumber: 2, midiNote: 69, label: "A"),
            InstrumentString(stringNumber: 1, midiNote: 76, label: "E")
        ],
        minDetectHz: 140.0,
        maxDetectHz: 2_200.0
    )

    public static let all: [TuningPreset] = [
        guitarStandard,
        guitarDropD,
        guitarHalfStepDown,
        guitarFullStepDown,
        guitarDADGAD,
        guitarOpenG,
        guitarOpenD,
        guitarDropC,
        guitar7Standard,
        bass4Standard,
        bass5Standard,
        ukuleleStandard,
        violinStandard
    ]

    public static func presets(for category: InstrumentCategory) -> [TuningPreset] {
        all.filter { $0.category == category }
    }
}
