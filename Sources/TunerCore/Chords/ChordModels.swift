import Foundation

/// 12 chromatic pitch classes with musician-standard root naming.
public enum PitchClass: Int, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case c = 0
    case cSharp = 1
    case d = 2
    case eFlat = 3
    case e = 4
    case f = 5
    case fSharp = 6
    case g = 7
    case aFlat = 8
    case a = 9
    case bFlat = 10
    case b = 11

    public var id: Int { rawValue }

    /// Standard musician display name (uses common guitar key spellings: C#, Eb, F#, Ab, Bb).
    public var displayName: String {
        switch self {
        case .c: return "C"
        case .cSharp: return "C#"
        case .d: return "D"
        case .eFlat: return "Eb"
        case .e: return "E"
        case .f: return "F"
        case .fSharp: return "F#"
        case .g: return "G"
        case .aFlat: return "Ab"
        case .a: return "A"
        case .bFlat: return "Bb"
        case .b: return "B"
        }
    }

    public var sharpName: String {
        ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"][rawValue]
    }

    public var flatName: String {
        ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"][rawValue]
    }

    public static func from(midi: Int) -> PitchClass {
        PitchClass(rawValue: ((midi % 12) + 12) % 12) ?? .c
    }

    public func transposed(by semitones: Int) -> PitchClass {
        PitchClass(rawValue: ((rawValue + semitones) % 12 + 12) % 12) ?? .c
    }

    /// Semitone distance [0..11] upward from `root` to `self`.
    public func intervalFrom(_ root: PitchClass) -> Int {
        ((rawValue - root.rawValue) % 12 + 12) % 12
    }
}

/// Comprehensive commercial chord quality catalog (18 essential & pro qualities).
public enum ChordQuality: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case major = "Major"
    case minor = "Minor"
    case dominant7 = "7"
    case major7 = "maj7"
    case minor7 = "m7"
    case sus2 = "sus2"
    case sus4 = "sus4"
    case add9 = "add9"
    case power5 = "5"
    case sixth = "6"
    case minor6 = "m6"
    case diminished = "dim"
    case diminished7 = "dim7"
    case augmented = "aug"
    case dominant9 = "9"
    case major9 = "maj9"
    case minor9 = "m9"
    case halfDiminished = "m7b5"
    case sevenSus4 = "7sus4"

    public var id: String { rawValue }

    /// Compact suffix appended to root (e.g. "", "m", "maj7", "m7b5").
    public var symbolSuffix: String {
        switch self {
        case .major: return ""
        case .minor: return "m"
        case .dominant7: return "7"
        case .major7: return "maj7"
        case .minor7: return "m7"
        case .sus2: return "sus2"
        case .sus4: return "sus4"
        case .add9: return "add9"
        case .power5: return "5"
        case .sixth: return "6"
        case .minor6: return "m6"
        case .diminished: return "dim"
        case .diminished7: return "dim7"
        case .augmented: return "aug"
        case .dominant9: return "9"
        case .major9: return "maj9"
        case .minor9: return "m9"
        case .halfDiminished: return "m7b5"
        case .sevenSus4: return "7sus4"
        }
    }

    public var chipLabel: String {
        switch self {
        case .major: return "Maj"
        case .minor: return "Min"
        default: return symbolSuffix
        }
    }

    public var fullName: String {
        switch self {
        case .major: return "Major"
        case .minor: return "Minor"
        case .dominant7: return "Dominant 7th"
        case .major7: return "Major 7th"
        case .minor7: return "Minor 7th"
        case .sus2: return "Suspended 2nd"
        case .sus4: return "Suspended 4th"
        case .add9: return "Added 9th"
        case .power5: return "Power Chord"
        case .sixth: return "Major 6th"
        case .minor6: return "Minor 6th"
        case .diminished: return "Diminished"
        case .diminished7: return "Diminished 7th"
        case .augmented: return "Augmented"
        case .dominant9: return "Dominant 9th"
        case .major9: return "Major 9th"
        case .minor9: return "Minor 9th"
        case .halfDiminished: return "Half-Diminished"
        case .sevenSus4: return "7th Suspended 4th"
        }
    }

    /// Semitone intervals mod 12 defining all valid chord tones.
    public var intervals: [Int] {
        switch self {
        case .major:          return [0, 4, 7]
        case .minor:          return [0, 3, 7]
        case .dominant7:      return [0, 4, 7, 10]
        case .major7:         return [0, 4, 7, 11]
        case .minor7:         return [0, 3, 7, 10]
        case .sus2:           return [0, 2, 7]
        case .sus4:           return [0, 5, 7]
        case .add9:           return [0, 2, 4, 7]
        case .power5:         return [0, 7]
        case .sixth:          return [0, 4, 7, 9]
        case .minor6:         return [0, 3, 7, 9]
        case .diminished:     return [0, 3, 6]
        case .diminished7:    return [0, 3, 6, 9]
        case .augmented:      return [0, 4, 8]
        case .dominant9:      return [0, 2, 4, 7, 10]
        case .major9:         return [0, 2, 4, 7, 11]
        case .minor9:         return [0, 2, 3, 7, 10]
        case .halfDiminished: return [0, 3, 6, 10]
        case .sevenSus4:      return [0, 5, 7, 10]
        }
    }

    /// Essential defining tones (e.g., 5th is optional on extended 7th/9th guitar voicings).
    public var requiredIntervals: Set<Int> {
        switch self {
        case .major:          return [0, 4, 7]
        case .minor:          return [0, 3, 7]
        case .dominant7:      return [0, 4, 10]
        case .major7:         return [0, 4, 11]
        case .minor7:         return [0, 3, 10]
        case .sus2:           return [0, 2, 7]
        case .sus4:           return [0, 5, 7]
        case .add9:           return [0, 2, 4]
        case .power5:         return [0, 7]
        case .sixth:          return [0, 4, 9]
        case .minor6:         return [0, 3, 9]
        case .diminished:     return [0, 3, 6]
        case .diminished7:    return [0, 3, 6, 9]
        case .augmented:      return [0, 4, 8]
        case .dominant9:      return [0, 2, 4, 10]
        case .major9:         return [0, 2, 4, 11]
        case .minor9:         return [0, 2, 3, 10]
        case .halfDiminished: return [0, 3, 6, 10]
        case .sevenSus4:      return [0, 5, 10]
        }
    }

    /// Musician-friendly degree label for a given semitone interval [0..11] in this chord quality.
    public func intervalLabel(for semitone: Int) -> String {
        let s = ((semitone % 12) + 12) % 12
        switch s {
        case 0: return "R"
        case 1: return "b2"
        case 2:
            switch self {
            case .add9, .dominant9, .major9, .minor9: return "9"
            default: return "2"
            }
        case 3: return "b3"
        case 4: return "3"
        case 5: return "4"
        case 6: return "b5"
        case 7: return "5"
        case 8: return self == .augmented ? "#5" : "b6"
        case 9: return self == .diminished7 ? "bb7" : "6"
        case 10: return "b7"
        case 11: return "7"
        default: return "\(s)"
        }
    }

    /// Formula summary such as "1 - 3 - 5 - b7".
    public var formulaString: String {
        let orderedDegrees: [Int]
        switch self {
        case .add9:      orderedDegrees = [0, 4, 7, 2]
        case .dominant9: orderedDegrees = [0, 4, 7, 10, 2]
        case .major9:    orderedDegrees = [0, 4, 7, 11, 2]
        case .minor9:    orderedDegrees = [0, 3, 7, 10, 2]
        default:         orderedDegrees = intervals
        }
        return orderedDegrees.map { $0 == 0 ? "1" : intervalLabel(for: $0) }.joined(separator: " – ")
    }
}

/// Complete chord specification (Root + Quality).
public struct ChordDefinition: Equatable, Hashable, Codable, Sendable {
    public let root: PitchClass
    public let quality: ChordQuality

    public init(root: PitchClass, quality: ChordQuality) {
        self.root = root
        self.quality = quality
    }

    public var symbol: String {
        "\(root.displayName)\(quality.symbolSuffix)"
    }

    public var fullTitle: String {
        "\(root.displayName) \(quality.fullName)"
    }

    public var pitchClasses: Set<PitchClass> {
        Set(quality.intervals.map { root.transposed(by: $0) })
    }

    public var orderedNoteNames: [String] {
        let ordered: [Int]
        switch quality {
        case .add9:      ordered = [0, 4, 7, 2]
        case .dominant9: ordered = [0, 4, 7, 10, 2]
        case .major9:    ordered = [0, 4, 7, 11, 2]
        case .minor9:    ordered = [0, 3, 7, 10, 2]
        default:         ordered = quality.intervals
        }
        return ordered.map { root.transposed(by: $0).displayName }
    }
}

/// Display label style on fretboard dots (Oolimo / Fender / SmartChord standard).
public enum FretLabelMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case fingers = "Fingers"
    case notes = "Notes"
    case intervals = "Intervals"

    public var id: String { rawValue }
}

/// Difficulty classification for a voicing.
public enum VoicingDifficulty: String, Codable, Sendable {
    case open = "Open"
    case easy = "Easy"
    case barre = "Barre"
    case pro = "Pro"
}

/// Represents a physical index-finger (or ring-finger) barre spanning multiple strings at one fret.
public struct BarreSpan: Equatable, Hashable, Codable, Sendable {
    public let fret: Int
    /// Lowest string index (0 = thickest/bottom string, e.g. Low E).
    public let fromStringIndex: Int
    /// Highest string index (e.g. 5 = thinnest/top string, High e).
    public let toStringIndex: Int
    public let finger: Int

    public init(fret: Int, fromStringIndex: Int, toStringIndex: Int, finger: Int = 1) {
        self.fret = fret
        self.fromStringIndex = fromStringIndex
        self.toStringIndex = toStringIndex
        self.finger = finger
    }
}

/// Per-string fretting state inside a chord voicing.
public struct StringFretPosition: Identifiable, Equatable, Hashable, Codable, Sendable {
    /// 0-based index matching `TuningPreset.strings` (0 = lowest/thickest string, count-1 = highest/thinnest).
    public let stringIndex: Int
    /// Physical 1-based string number (e.g. 6 = Low E, 1 = High e).
    public let stringNumber: Int
    /// `nil` = muted (`X`), `0` = open (`O`), `1...15` = fretted.
    public let fret: Int?
    /// Assigned fretting finger (`1` index .. `4` pinky), `nil` for open or muted.
    public let finger: Int?
    /// Concert MIDI note number if sounding (`nil` if muted).
    public let midiNote: Int?
    public let pitchClass: PitchClass?
    public let intervalLabel: String
    public let isRoot: Bool

    public var id: Int { stringIndex }

    public var isMuted: Bool { fret == nil }
    public var isOpen: Bool { fret == 0 }
}

/// A complete playable guitar chord voicing at a specific fretboard position.
public struct ChordVoicing: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let chord: ChordDefinition
    /// Ordered from lowest/thickest string (index 0) to highest/thinnest string (index N-1).
    public let positions: [StringFretPosition]
    public let barre: BarreSpan?
    /// Lowest fretted note (> 0), or 0 if strictly open.
    public let minFrettedFret: Int
    /// Highest fretted note.
    public let maxFret: Int
    /// Suggested visual viewport anchor fret (0 for open position, else lowest fretted fret).
    public let focusStartFret: Int
    /// CAGED or ergonomic position tag (e.g. "Open · C-Shape", "A-Shape Barre", "E-Shape Barre").
    public let shapeLabel: String
    public let difficulty: VoicingDifficulty
    public let bassIsRoot: Bool

    /// Compact fret signature like "x32010" or "8-10-10-9-8-8".
    public var tabSignature: String {
        let needsSeparator = maxFret >= 10
        return positions.map { pos in
            guard let f = pos.fret else { return "x" }
            return "\(f)"
        }.joined(separator: needsSeparator ? "-" : "")
    }

    /// Sounding MIDI notes ordered from bass (lowest string) to treble (highest string) for strumming.
    public var soundingMidiNotes: [Int] {
        positions.compactMap { $0.midiNote }
    }

    /// Human-readable fret range (e.g. "Open · Fr 0–3" or "Frets 8–10").
    public var fretRangeText: String {
        if focusStartFret == 0 {
            return maxFret == 0 ? "Open" : "Open · 0–\(maxFret)"
        }
        if minFrettedFret == maxFret {
            return "Fret \(minFrettedFret)"
        }
        return "Frets \(minFrettedFret)–\(maxFret)"
    }
}
