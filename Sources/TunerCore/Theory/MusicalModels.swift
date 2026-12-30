import Foundation

/// Display notation style (Soundcorset supports Letter sharp/flat and Solfege).
public enum NoteNamingStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case sharp = "Sharp (C#)"
    case flat = "Flat (Db)"
    case solfegeSharp = "Solfege (Do#)"
    case solfegeFlat = "Solfege (Reb)"

    public var id: String { rawValue }
}

/// Musical temperament systems (Soundcorset supports Equal & historical temperaments).
public enum Temperament: String, CaseIterable, Identifiable, Codable, Sendable {
    case equal12TET = "12-TET (Equal)"
    case justIntonation = "Just Intonation"
    case pythagorean = "Pythagorean"
    case meantoneQuarterComma = "Quarter-Comma Meantone"

    public var id: String { rawValue }

    /// Deviation in cents from 12-TET for each pitch class offset relative to key center (C = 0).
    public func centOffsetFromEqual(semitoneFromRoot: Int) -> Double {
        let s = ((semitoneFromRoot % 12) + 12) % 12
        switch self {
        case .equal12TET:
            return 0.0
        case .justIntonation:
            // Standard 5-limit Just Intonation ratios relative to root
            let ratios: [Double] = [
                1.0, 16.0/15.0, 9.0/8.0, 6.0/5.0, 5.0/4.0, 4.0/3.0,
                45.0/32.0, 3.0/2.0, 8.0/5.0, 5.0/3.0, 9.0/5.0, 15.0/8.0
            ]
            return 1200.0 * log2(ratios[s]) - Double(s) * 100.0
        case .pythagorean:
            let ratios: [Double] = [
                1.0, 256.0/243.0, 9.0/8.0, 32.0/27.0, 81.0/64.0, 4.0/3.0,
                729.0/512.0, 3.0/2.0, 128.0/81.0, 27.0/16.0, 16.0/9.0, 243.0/128.0
            ]
            return 1200.0 * log2(ratios[s]) - Double(s) * 100.0
        case .meantoneQuarterComma:
            // Quarter-comma meantone offsets in cents relative to 12-TET
            let offsets: [Double] = [
                0.0, -23.95, -6.84, 10.26, -13.69, 3.42,
                -20.53, -3.42, -27.37, -10.26, 6.84, -17.11
            ]
            return offsets[s]
        }
    }
}

/// Transposing instrument offset (Soundcorset feature for winds/brass/capo).
public enum TranspositionPreset: Int, CaseIterable, Identifiable, Codable, Sendable {
    case concertC = 0
    case bFlat = 2     // Written C sounds Bb -> display +2 semitones above concert pitch
    case eFlat = 9     // Written C sounds Eb -> display -3 (+9) semitones
    case fHorn = 7     // Written C sounds F -> display +7 semitones
    case gInstrument = 5
    case dInstrument = -2
    case aInstrument = 3

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .concertC: return "C (Concert)"
        case .bFlat: return "Bb (Clarinet / Trumpet)"
        case .eFlat: return "Eb (Alto / Bari Sax)"
        case .fHorn: return "F (French Horn)"
        case .gInstrument: return "G (Alto Flute)"
        case .dInstrument: return "D (Piccolo / Trumpet)"
        case .aInstrument: return "A (Clarinet)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .concertC: return "C"
        case .bFlat: return "Bb"
        case .eFlat: return "Eb"
        case .fHorn: return "F"
        case .gInstrument: return "G"
        case .dInstrument: return "D"
        case .aInstrument: return "A"
        }
    }
}

/// GuitarTuna Standard vs Pro Accuracy tolerance mode.
public enum TunerAccuracyMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard = "Standard (±4¢)"
    case pro = "Pro (±2¢)"

    public var id: String { rawValue }

    /// Maximum cent deviation considered "In Tune".
    public var inTuneToleranceCents: Double {
        switch self {
        case .standard: return 4.0
        case .pro: return 2.0
        }
    }

    /// Continuous hold duration (seconds) required to trigger GuitarTuna Green Check + Chime.
    public var lockHoldDuration: TimeInterval {
        switch self {
        case .standard: return 0.28
        case .pro: return 0.36
        }
    }
}

/// High-level application interface tabs (5 compact native-style studio tabs).
public enum TunerDisplayMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case headstock = "Guitar"
    case chromatic = "Chroma"
    case chords = "Chords"
    case rhythm = "Beat"
    case pitchFork = "Fork"

    public var id: String { rawValue }
}

/// Pitch naming & conversion utilities supporting A4 calibration, transposition, and temperaments.
public struct NoteMath: Sendable {
    private static let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    private static let flatNames = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
    private static let solfegeSharp = ["Do", "Do#", "Re", "Re#", "Mi", "Fa", "Fa#", "Sol", "Sol#", "La", "La#", "Si"]
    private static let solfegeFlat = ["Do", "Reb", "Re", "Mib", "Mi", "Fa", "Solb", "Sol", "Lab", "La", "Sib", "Si"]

    /// Convert a MIDI note number to target frequency (Hz) honoring A4 calibration and temperament.
    public static func frequencyForMidi(
        _ midi: Int,
        a4Hz: Double = 440.0,
        temperament: Temperament = .equal12TET,
        temperamentRootPitchClass: Int = 0
    ) -> Double {
        let equalFreq = a4Hz * pow(2.0, Double(midi - 69) / 12.0)
        guard temperament != .equal12TET else { return equalFreq }
        let pc = ((midi % 12) + 12) % 12
        let offsetFromRoot = ((pc - temperamentRootPitchClass) % 12 + 12) % 12
        let centAdj = temperament.centOffsetFromEqual(semitoneFromRoot: offsetFromRoot)
        // Adjust so A4 stays anchored at a4Hz
        let a4Offset = ((9 - temperamentRootPitchClass) % 12 + 12) % 12
        let a4Adj = temperament.centOffsetFromEqual(semitoneFromRoot: a4Offset)
        return equalFreq * pow(2.0, (centAdj - a4Adj) / 1200.0)
    }

    /// Convert a detected frequency (Hz) to fractional MIDI note number relative to A4 calibration.
    public static func fractionalMidi(forFrequency hz: Double, a4Hz: Double = 440.0) -> Double {
        guard hz > 0, a4Hz > 0 else { return 0 }
        return 69.0 + 12.0 * log2(hz / a4Hz)
    }

    /// Cent deviation of `measuredHz` relative to `targetHz`.
    @inline(__always)
    public static func centsDeviation(measuredHz: Double, targetHz: Double) -> Double {
        guard measuredHz > 0, targetHz > 0 else { return 0 }
        return 1200.0 * log2(measuredHz / targetHz)
    }

    /// Format note name and octave for a concert MIDI note, applying optional transposition & naming style.
    public static func formatNote(
        concertMidi: Int,
        transpositionSemitones: Int = 0,
        style: NoteNamingStyle = .sharp
    ) -> (name: String, accidental: String, octave: Int, full: String) {
        let displayMidi = concertMidi + transpositionSemitones
        let pc = ((displayMidi % 12) + 12) % 12
        let octave = (displayMidi / 12) - 1

        let raw: String
        switch style {
        case .sharp: raw = sharpNames[pc]
        case .flat: raw = flatNames[pc]
        case .solfegeSharp: raw = solfegeSharp[pc]
        case .solfegeFlat: raw = solfegeFlat[pc]
        }

        let accidental: String
        let baseName: String
        if raw.hasSuffix("#") {
            accidental = "♯"
            baseName = String(raw.dropLast())
        } else if raw.hasSuffix("b") {
            accidental = "♭"
            baseName = String(raw.dropLast())
        } else {
            accidental = ""
            baseName = raw
        }
        return (baseName, accidental, octave, "\(baseName)\(accidental)\(octave)")
    }
}

/// Complete chromatic reading for a detected frequency.
public struct ChromaticReading: Sendable, Equatable {
    public let detectedFrequencyHz: Double
    public let targetFrequencyHz: Double
    public let concertMidiNote: Int
    public let cents: Double
    public let noteBaseName: String
    public let accidental: String
    public let octave: Int
    public let fullNoteName: String

    public static func from(
        frequencyHz: Double,
        a4Hz: Double = 440.0,
        transpositionSemitones: Int = 0,
        style: NoteNamingStyle = .sharp,
        temperament: Temperament = .equal12TET
    ) -> ChromaticReading {
        let fracMidi = NoteMath.fractionalMidi(forFrequency: frequencyHz, a4Hz: a4Hz)
        let nearestMidi = Int(round(fracMidi))
        let targetHz = NoteMath.frequencyForMidi(nearestMidi, a4Hz: a4Hz, temperament: temperament)
        let cents = NoteMath.centsDeviation(measuredHz: frequencyHz, targetHz: targetHz)
        let formatted = NoteMath.formatNote(
            concertMidi: nearestMidi,
            transpositionSemitones: transpositionSemitones,
            style: style
        )
        return ChromaticReading(
            detectedFrequencyHz: frequencyHz,
            targetFrequencyHz: targetHz,
            concertMidiNote: nearestMidi,
            cents: cents,
            noteBaseName: formatted.name,
            accidental: formatted.accidental,
            octave: formatted.octave,
            fullNoteName: formatted.full
        )
    }
}
