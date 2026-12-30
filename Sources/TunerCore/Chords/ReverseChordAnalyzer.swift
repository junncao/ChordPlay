import Foundation

/// A ranked chord identification result from tapping arbitrary notes on the fretboard (Oolimo-style).
public struct ReverseChordMatch: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let chord: ChordDefinition
    /// Lowest sounding note (bass); if different from `chord.root`, displays as slash chord e.g. `C/G`.
    public let bassNote: PitchClass
    /// True when `bassNote != chord.root` (an inversion / slash chord).
    public let isInversion: Bool
    /// True when an optional 5th was omitted (e.g. jazz shell voicing `Am7 (no5)`).
    public let omitsFifth: Bool
    /// Match confidence score in [0, 100].
    public let confidenceScore: Int

    public var displaySymbol: String {
        let base = chord.symbol
        let slash = isInversion ? "/\(bassNote.displayName)" : ""
        let tag = omitsFifth ? " (no5)" : ""
        return "\(base)\(slash)\(tag)"
    }

    public var subtitle: String {
        if isInversion {
            return "\(chord.fullTitle) · \(bassNote.displayName) in bass"
        }
        return chord.fullTitle
    }
}

/// Real-time Reverse Chord Analyzer & Smart Capo Transposer (Oolimo × Fender Tune).
public enum ReverseChordAnalyzer {

    /// Identify the best matching chord names (including slash/inversions & aliases) from fretboard positions.
    /// - Parameters:
    ///   - frets: Per-string fret array (`nil` = muted, `0` = open, `1...15` = fretted), ordered low -> high string.
    ///   - preset: Active tuning preset (works on Standard, Drop D, DADGAD, Open G, Ukulele, etc.!).
    public static func analyze(
        frets: [Int?],
        preset: TuningPreset = InstrumentPresets.guitarStandard
    ) -> [ReverseChordMatch] {
        var soundingMidis: [Int] = []
        for (idx, fOpt) in frets.enumerated() where idx < preset.strings.count {
            if let f = fOpt {
                soundingMidis.append(preset.strings[idx].midiNote + f)
            }
        }
        return analyze(midiNotes: soundingMidis)
    }

    /// Identify chords directly from a set/list of concert MIDI notes (lowest MIDI = bass note).
    public static func analyze(midiNotes: [Int]) -> [ReverseChordMatch] {
        guard !midiNotes.isEmpty else { return [] }
        let sortedMidis = midiNotes.sorted()
        let bassPC = PitchClass.from(midi: sortedMidis[0])
        let uniquePCs = Set(sortedMidis.map { PitchClass.from(midi: $0) })

        // Need at least 2 distinct pitch classes to form a chord (power chord = 2; triads/7ths = 3+)
        guard uniquePCs.count >= 2 else { return [] }

        var scored: [(score: Double, match: ReverseChordMatch)] = []

        for root in PitchClass.allCases {
            // Root must be present in the played notes
            guard uniquePCs.contains(root) else { continue }
            let playedIntervals = Set(uniquePCs.map { $0.intervalFrom(root) })

            for quality in ChordQuality.allCases {
                let allowedIntervals = Set(quality.intervals)
                // Every played note must belong to this chord quality (0 foreign notes!)
                guard playedIntervals.isSubset(of: allowedIntervals) else { continue }
                // All required core intervals must be present
                guard quality.requiredIntervals.isSubset(of: playedIntervals) else { continue }

                // Special guard: power5 only matches if literally only 2 pitch classes (R + 5)
                if quality == .power5 && uniquePCs.count != 2 { continue }

                let hasFifth = playedIntervals.contains(7)
                let expectedFifth = allowedIntervals.contains(7)
                let omitsFifth = expectedFifth && !hasFifth
                let isInversion = (bassPC != root)
                let extraMissing = allowedIntervals.subtracting(playedIntervals).count

                // Compute musical ranking score (root in bass > exact triad/7th > clean inversion > omitted 5th)
                var score = 100.0
                if isInversion { score -= 14.0 }
                if omitsFifth { score -= 9.0 }
                score -= Double(extraMissing) * 8.0

                // Prefer simpler, more common chord names when enharmonically equivalent (e.g. Am7 over C6 when A is in bass!)
                score += qualityFamiliarityBonus(quality)

                let chord = ChordDefinition(root: root, quality: quality)
                let conf = max(55, min(100, Int(round(score))))
                let match = ReverseChordMatch(
                    id: "\(chord.symbol)-\(bassPC.rawValue)-\(omitsFifth)",
                    chord: chord,
                    bassNote: bassPC,
                    isInversion: isInversion,
                    omitsFifth: omitsFifth,
                    confidenceScore: conf
                )
                scored.append((score, match))
            }
        }

        // Deterministic sort: highest score first, then non-inversion, then simpler symbol
        scored.sort { lhs, rhs in
            if abs(lhs.score - rhs.score) > 0.01 { return lhs.score > rhs.score }
            if lhs.match.isInversion != rhs.match.isInversion { return !lhs.match.isInversion }
            return lhs.match.displaySymbol.count < rhs.match.displaySymbol.count
        }

        return Array(scored.prefix(6).map(\.match))
    }

    private static func qualityFamiliarityBonus(_ q: ChordQuality) -> Double {
        switch q {
        case .major, .minor: return 8.0
        case .dominant7, .major7, .minor7: return 6.0
        case .sus4, .sus2, .add9, .power5: return 4.5
        case .sixth, .minor6, .diminished, .augmented: return 2.5
        case .dominant9, .major9, .minor9, .halfDiminished, .diminished7, .sevenSus4: return 1.5
        }
    }

    // MARK: - Smart Capo Transposer

    /// Given a desired **sounding** chord and a `capoFret` (0..10), returns the **shape chord** the guitarist
    /// plays relative to the capo! (e.g., Sounding `Eb Major` with `Capo 1` -> Play `D Major` shape!)
    public static func shapeChord(forSounding chord: ChordDefinition, capoFret: Int) -> ChordDefinition {
        let clampedCapo = max(0, min(10, capoFret))
        guard clampedCapo > 0 else { return chord }
        let shapeRoot = chord.root.transposed(by: -clampedCapo)
        return ChordDefinition(root: shapeRoot, quality: chord.quality)
    }

    /// Suggests the easiest open-chord Capo fret (1..7) for a barre-heavy chord (e.g. Eb -> Capo 1 Play D or Capo 3 Play C).
    public static func suggestedEasyCapo(
        forSounding chord: ChordDefinition,
        preset: TuningPreset = InstrumentPresets.guitarStandard
    ) -> (capoFret: Int, shapeChord: ChordDefinition)? {
        // Check if fret 0 already has an easy open voicing
        let openVoicings = ChordVoicingEngine.voicings(for: chord, preset: preset)
        if let first = openVoicings.first, first.difficulty == .open {
            return nil
        }

        // Scan capo frets 1...7 for the lowest capo that yields a genuine Open-position voicing!
        for capo in 1...7 {
            let candidateShape = shapeChord(forSounding: chord, capoFret: capo)
            let vs = ChordVoicingEngine.voicings(for: candidateShape, preset: preset)
            if let first = vs.first, first.difficulty == .open && first.maxFret <= 4 {
                return (capo, candidateShape)
            }
        }
        return nil
    }
}
