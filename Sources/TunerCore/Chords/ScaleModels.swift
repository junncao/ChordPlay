import Foundation

/// 10 essential guitar scales & modes for the interactive horizontal Fretboard Scale Map.
public enum ScaleType: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case minorPentatonic = "Minor Pentatonic"
    case majorPentatonic = "Major Pentatonic"
    case blues = "Blues"
    case major = "Major (Ionian)"
    case naturalMinor = "Natural Minor"
    case dorian = "Dorian"
    case mixolydian = "Mixolydian"
    case phrygian = "Phrygian"
    case lydian = "Lydian"
    case harmonicMinor = "Harmonic Minor"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .minorPentatonic: return "Min Pent"
        case .majorPentatonic: return "Maj Pent"
        case .blues: return "Blues"
        case .major: return "Major"
        case .naturalMinor: return "Minor"
        case .dorian: return "Dorian"
        case .mixolydian: return "Mixolydian"
        case .phrygian: return "Phrygian"
        case .lydian: return "Lydian"
        case .harmonicMinor: return "Harm Min"
        }
    }

    public var intervals: [Int] {
        switch self {
        case .minorPentatonic: return [0, 3, 5, 7, 10]
        case .majorPentatonic: return [0, 2, 4, 7, 9]
        case .blues:           return [0, 3, 5, 6, 7, 10]
        case .major:           return [0, 2, 4, 5, 7, 9, 11]
        case .naturalMinor:    return [0, 2, 3, 5, 7, 8, 10]
        case .dorian:          return [0, 2, 3, 5, 7, 9, 10]
        case .mixolydian:      return [0, 2, 4, 5, 7, 9, 10]
        case .phrygian:        return [0, 1, 3, 5, 7, 8, 10]
        case .lydian:          return [0, 2, 4, 6, 7, 9, 11]
        case .harmonicMinor:   return [0, 2, 3, 5, 7, 8, 11]
        }
    }

    /// Natural tonic chord quality that pairs with this scale for dual-layer chord-tone target highlighting!
    public var defaultOverlayChordQuality: ChordQuality {
        switch self {
        case .minorPentatonic, .blues, .naturalMinor, .dorian, .phrygian:
            return .minor7
        case .majorPentatonic, .major, .lydian:
            return .major7
        case .mixolydian:
            return .dominant7
        case .harmonicMinor:
            return .minor
        }
    }

    public func degreeLabel(for semitone: Int) -> String {
        switch ((semitone % 12) + 12) % 12 {
        case 0: return "R"
        case 1: return "b2"
        case 2: return "2"
        case 3: return "b3"
        case 4: return "3"
        case 5: return "4"
        case 6: return self == .lydian ? "#4" : "b5"
        case 7: return "5"
        case 8: return "b6"
        case 9: return "6"
        case 10: return "b7"
        case 11: return "7"
        default: return ""
        }
    }

    public var formulaString: String {
        intervals.map { $0 == 0 ? "1" : degreeLabel(for: $0) }.joined(separator: "-")
    }
}

/// A single note dot on the horizontal scale fretboard map.
public struct ScaleFretNote: Identifiable, Hashable, Sendable {
    public let id: String
    public let stringIndex: Int
    public let fret: Int
    public let midiNote: Int
    public let pitchClass: PitchClass
    public let degreeLabel: String
    public let isRoot: Bool
    /// True if this scale tone is ALSO a target tone of the overlaid chord (e.g. R, 3, 5, b7)!
    public let isChordTargetTone: Bool
    /// True for the characteristic Blues b5 passing tone.
    public let isBlueNote: Bool
}

/// One ergonomic 4-to-5 fret box position along the 15-fret neck (Box 1 .. Box 5).
public struct ScaleBoxPosition: Identifiable, Equatable, Sendable {
    public let id: Int
    public let boxNumber: Int
    public let label: String
    public let startFret: Int
    public let endFret: Int
    public let notes: [ScaleFretNote]

    public var ascendingMidiNotes: [Int] {
        // Deduplicate pitch octaves and sort low -> high for clean ascending scale playback
        Array(Set(notes.map(\.midiNote))).sorted()
    }
}

/// Generates full-neck scale maps and 5 ergonomic CAGED-aligned box positions across frets 0..15.
public enum ScaleFretboardEngine {
    public static let maxNeckFret = ChordVoicingEngine.maxNeckFret

    public static func allScaleNotes(
        root: PitchClass,
        scale: ScaleType,
        overlayChord: ChordDefinition? = nil,
        preset: TuningPreset = InstrumentPresets.guitarStandard
    ) -> [ScaleFretNote] {
        let validIntervals = Set(scale.intervals)
        let chordPCs = overlayChord?.pitchClasses ?? []
        var result: [ScaleFretNote] = []

        for (sIdx, str) in preset.strings.enumerated() {
            for fret in 0...maxNeckFret {
                let midi = str.midiNote + fret
                let pc = PitchClass.from(midi: midi)
                let iv = pc.intervalFrom(root)
                if validIntervals.contains(iv) {
                    result.append(ScaleFretNote(
                        id: "\(sIdx)-\(fret)",
                        stringIndex: sIdx,
                        fret: fret,
                        midiNote: midi,
                        pitchClass: pc,
                        degreeLabel: scale.degreeLabel(for: iv),
                        isRoot: iv == 0,
                        isChordTargetTone: chordPCs.contains(pc),
                        isBlueNote: scale == .blues && iv == 6
                    ))
                }
            }
        }
        return result
    }

    /// Computes 5 progressive ergonomic box positions (Box 1 → Box 5) ascending left-to-right across the 15-fret neck!
    public static func boxPositions(
        root: PitchClass,
        scale: ScaleType,
        overlayChord: ChordDefinition? = nil,
        preset: TuningPreset = InstrumentPresets.guitarStandard
    ) -> [ScaleBoxPosition] {
        let allNotes = allScaleNotes(root: root, scale: scale, overlayChord: overlayChord, preset: preset)
        guard let lowString = preset.strings.first else { return [] }

        // Anchor Box positions on the 5 distinct scale degrees present along the lowest string (frets 0..12)
        let lowPC = PitchClass.from(midi: lowString.midiNote)
        let rootFretOnLow = root.intervalFrom(lowPC) // 0..11

        // Derive 5 evenly spaced 4-fret boxes starting from lowest playable region (Open/low fret up to fret 12)
        let candidateStarts: [Int]
        if rootFretOnLow == 0 {
            candidateStarts = [0, 3, 5, 7, 10]
        } else {
            // Collect scale frets along lowest string in [0..12] and pick 5 well-spaced box anchors
            let lowStringFrets = (0...12).filter { f in
                let pc = PitchClass.from(midi: lowString.midiNote + f)
                return scale.intervals.contains(pc.intervalFrom(root))
            }
            var anchors: [Int] = []
            for f in lowStringFrets {
                if anchors.isEmpty || (f - anchors.last!) >= 2 {
                    anchors.append(f)
                }
            }
            if anchors.count > 5 {
                candidateStarts = Array(anchors.prefix(5))
            } else if anchors.count < 5 {
                candidateStarts = [0, 3, 5, 8, 11]
            } else {
                candidateStarts = anchors
            }
        }

        return candidateStarts.enumerated().map { idx, startF in
            let lo = max(0, startF)
            let span = (scale == .minorPentatonic || scale == .majorPentatonic || scale == .blues) ? 3 : 4
            let hi = min(maxNeckFret, lo + span)
            let boxNotes = allNotes.filter { $0.fret >= lo && $0.fret <= hi }
            let name = lo == 0 ? "Pos \(idx + 1) · Open" : "Pos \(idx + 1) · Fr \(lo)"
            return ScaleBoxPosition(
                id: idx,
                boxNumber: idx + 1,
                label: name,
                startFret: lo,
                endFret: hi,
                notes: boxNotes
            )
        }
    }
}
