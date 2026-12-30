import Foundation

/// Commercial-grade Hybrid Chord Voicing Engine:
/// 1. **Curated Movable CAGED & Iconic Open Shapes** (Standard 6-string guitar):
///    Generates authentic, guitarist-approved fingerings (C, A, G, E, D movable shapes + iconic open forms)
///    transposed across frets 0–15 with exact fingerings (1–4) and barre spans.
/// 2. **Biomechanical Fretboard Solver Fallback**:
///    Dynamically computes ergonomically playable voicings for ANY alternate tuning (Drop D, DADGAD,
///    Open G, Eb Standard, Ukulele, Bass, 7-String) or any gap in fret zones!
/// 3. Strictly sorted from lowest fret position (Open / Pos 1) to highest fret position (Pos 5/6)
///    so swiping LEFT on the horizontal fretboard monotonically glides up the neck!
public enum ChordVoicingEngine {
    public static let maxNeckFret: Int = 15

    /// A movable chord shape template rooted on a specific string (`rootStringIndex`: 0=Low E .. 5=High e).
    /// `offsets` are relative to `anchorFret` (the fret of the root on `rootStringIndex`); `nil` means muted.
    private struct MovableTemplate {
        let shapeName: String
        let rootStringIndex: Int
        /// Relative fret offsets from anchorFret (`nil` = muted). Length = 6 (Low E -> High e).
        let offsets: [Int?]
        /// Preferred finger numbers when played as a movable closed/barre shape (1..4).
        let closedFingers: [Int?]
        /// Optional override finger numbers when transposed to open position (minFret == 0).
        let openFingers: [Int?]?
        /// Base priority score (higher = more iconic guitarist voicing).
        let iconicRank: Int
    }

    // MARK: - Public API

    /// Generate all playable, deduplicated, position-ordered voicings for `chord` on `preset`.
    /// Guaranteed sorted ascending by fret position (`voicings[0]` is always the open/lowest-fret voicing).
    public static func voicings(
        for chord: ChordDefinition,
        preset: TuningPreset = InstrumentPresets.guitarStandard
    ) -> [ChordVoicing] {
        let isStandardGuitar = preset.strings.count == 6
            && preset.strings.map(\.midiNote) == [40, 45, 50, 55, 59, 64]

        var collected: [ChordVoicing] = []

        // Layer 1: Curated CAGED & iconic templates for standard 6-string guitar
        if isStandardGuitar {
            collected.append(contentsOf: generateCuratedStandardVoicings(for: chord, preset: preset))
        }

        // Layer 2: Algorithmic biomechanical solver for non-standard tunings or filling high/low neck zones
        if !isStandardGuitar || collected.count < 4 {
            let solved = solveAlgorithmicVoicings(for: chord, preset: preset)
            collected.append(contentsOf: solved)
        }

        // Deduplicate by exact fret pattern, keeping highest-quality / curated entry
        var orderedUnique: [ChordVoicing] = []
        var seenSignatures: Set<String> = []
        // Put curated open overrides first so they always win deterministic ties at Fret 0
        for v in collected {
            if seenSignatures.insert(v.tabSignature).inserted {
                orderedUnique.append(v)
            }
        }

        // Sort strictly from lowest fret position to highest fret position (100% deterministic!)
        let sorted = orderedUnique.sorted { lhs, rhs in
            if lhs.focusStartFret != rhs.focusStartFret {
                return lhs.focusStartFret < rhs.focusStartFret
            }
            if lhs.minFrettedFret != rhs.minFrettedFret {
                return lhs.minFrettedFret < rhs.minFrettedFret
            }
            if lhs.bassIsRoot != rhs.bassIsRoot {
                return lhs.bassIsRoot && !rhs.bassIsRoot
            }
            if lhs.soundingMidiNotes.count != rhs.soundingMidiNotes.count {
                return lhs.soundingMidiNotes.count > rhs.soundingMidiNotes.count
            }
            return lhs.tabSignature > rhs.tabSignature
        }

        // Thin out redundant voicings sitting at the exact same fret zone so swiping feels distinct & musical
        // (Aim for 5–7 crisp CAGED positions spanning the 15-fret neck, always keeping Open Pos 1!)
        return selectDistinctNeckPositions(from: sorted, maxCount: 7)
    }

    /// Returns all chord tones across the entire 15-fret neck for the background "Full-Neck Ghost Map".
    public static func allNeckChordTones(
        for chord: ChordDefinition,
        preset: TuningPreset = InstrumentPresets.guitarStandard,
        maxFret: Int = maxNeckFret
    ) -> [StringFretPosition] {
        let validPCs = chord.pitchClasses
        var out: [StringFretPosition] = []
        for (sIdx, str) in preset.strings.enumerated() {
            for fret in 0...maxFret {
                let midi = str.midiNote + fret
                let pc = PitchClass.from(midi: midi)
                if validPCs.contains(pc) {
                    let interval = pc.intervalFrom(chord.root)
                    out.append(StringFretPosition(
                        stringIndex: sIdx,
                        stringNumber: str.stringNumber,
                        fret: fret,
                        finger: nil,
                        midiNote: midi,
                        pitchClass: pc,
                        intervalLabel: chord.quality.intervalLabel(for: interval),
                        isRoot: pc == chord.root
                    ))
                }
            }
        }
        return out
    }

    // MARK: - Layer 1: Curated Movable CAGED Library (Standard 6-String Guitar)

    private static func generateCuratedStandardVoicings(
        for chord: ChordDefinition,
        preset: TuningPreset
    ) -> [ChordVoicing] {
        let templates = templatesFor(quality: chord.quality)
        // Special iconic open-chord upgrades FIRST so they always win open-position priority
        var results: [ChordVoicing] = iconicOpenOverrides(for: chord, preset: preset)

        for tmpl in templates {
            let openMidi = preset.strings[tmpl.rootStringIndex].midiNote
            let openPC = PitchClass.from(midi: openMidi)
            let baseAnchor = chord.root.intervalFrom(openPC) // 0..11

            // Try base octave and +12 octave along the 15-fret neck
            for anchor in [baseAnchor, baseAnchor + 12] {
                guard let frets = materializeFrets(offsets: tmpl.offsets, anchor: anchor) else { continue }
                let frettedVals = frets.compactMap { $0 }.filter { $0 > 0 }
                let maxF = frettedVals.max() ?? 0
                guard maxF <= maxNeckFret else { continue }

                // Verify every sounding note belongs to chord & required tones are present
                guard validateFrets(frets, for: chord, preset: preset) else { continue }

                let hasOpen = frets.contains { $0 == 0 }
                let rawFingers = (hasOpen ? tmpl.openFingers : nil) ?? tmpl.closedFingers
                let finalFingers = normalizeFingers(frets: frets, suggested: rawFingers)
                let barre = detectBarre(frets: frets, fingers: finalFingers)
                let difficulty = classifyDifficulty(frets: frets, barre: barre)
                let shapeText = hasOpen ? "Open · \(tmpl.shapeName)" : (barre != nil ? "\(tmpl.shapeName) Barre" : tmpl.shapeName)

                let voicing = buildVoicing(
                    chord: chord,
                    preset: preset,
                    frets: frets,
                    fingers: finalFingers,
                    barre: barre,
                    shapeLabel: shapeText,
                    difficulty: difficulty
                )
                results.append(voicing)
            }
        }

        return results
    }

    private static func materializeFrets(offsets: [Int?], anchor: Int) -> [Int?]? {
        var out: [Int?] = []
        for off in offsets {
            if let o = off {
                let f = anchor + o
                if f < 0 || f > maxNeckFret { return nil }
                out.append(f)
            } else {
                out.append(nil)
            }
        }
        return out
    }

    /// Iconic open-position shapes (e.g. G Major 320003 / 320033, Fmaj7 xx3210, Cadd9 x32033)
    /// that guitarists immediately expect on Fret 0–3.
    private static func iconicOpenOverrides(for chord: ChordDefinition, preset: TuningPreset) -> [ChordVoicing] {
        var list: [(frets: [Int?], fingers: [Int?], label: String)] = []

        switch (chord.root, chord.quality) {
        case (.g, .major):
            list.append(([3, 2, 0, 0, 0, 3], [2, 1, nil, nil, nil, 3], "Open · G-Shape"))
        case (.c, .major):
            list.append(([nil, 3, 2, 0, 1, 0], [nil, 3, 2, nil, 1, nil], "Open · C-Shape"))
        case (.d, .major):
            list.append(([nil, nil, 0, 2, 3, 2], [nil, nil, nil, 1, 3, 2], "Open · D-Shape"))
        case (.a, .major):
            list.append(([nil, 0, 2, 2, 2, 0], [nil, nil, 1, 2, 3, nil], "Open · A-Shape"))
        case (.e, .major):
            list.append(([0, 2, 2, 1, 0, 0], [nil, 2, 3, 1, nil, nil], "Open · E-Shape"))
        case (.a, .minor):
            list.append(([nil, 0, 2, 2, 1, 0], [nil, nil, 2, 3, 1, nil], "Open · Am-Shape"))
        case (.e, .minor):
            list.append(([0, 2, 2, 0, 0, 0], [nil, 2, 3, nil, nil, nil], "Open · Em-Shape"))
        case (.d, .minor):
            list.append(([nil, nil, 0, 2, 3, 1], [nil, nil, nil, 2, 3, 1], "Open · Dm-Shape"))
        case (.f, .major7):
            list.append(([nil, nil, 3, 2, 1, 0], [nil, nil, 3, 2, 1, nil], "Open · Fmaj7"))
        case (.c, .major7):
            list.append(([nil, 3, 2, 0, 0, 0], [nil, 3, 2, nil, nil, nil], "Open · Cmaj7"))
        case (.c, .add9):
            list.append(([nil, 3, 2, 0, 3, 3], [nil, 2, 1, nil, 3, 4], "Open · Cadd9"))
        case (.g, .dominant7):
            list.append(([3, 2, 0, 0, 0, 1], [3, 2, nil, nil, nil, 1], "Open · G7"))
        case (.c, .dominant7):
            list.append(([nil, 3, 2, 3, 1, 0], [nil, 3, 2, 4, 1, nil], "Open · C7"))
        case (.d, .dominant7):
            list.append(([nil, nil, 0, 2, 1, 2], [nil, nil, nil, 2, 1, 3], "Open · D7"))
        case (.a, .dominant7):
            list.append(([nil, 0, 2, 0, 2, 0], [nil, nil, 1, nil, 2, nil], "Open · A7"))
        case (.e, .dominant7):
            list.append(([0, 2, 0, 1, 0, 0], [nil, 2, nil, 1, nil, nil], "Open · E7"))
        default:
            break
        }

        return list.compactMap { item in
            guard validateFrets(item.frets, for: chord, preset: preset) else { return nil }
            let barre = detectBarre(frets: item.frets, fingers: item.fingers)
            return buildVoicing(
                chord: chord,
                preset: preset,
                frets: item.frets,
                fingers: item.fingers,
                barre: barre,
                shapeLabel: item.label,
                difficulty: .open
            )
        }
    }

    private static func templatesFor(quality: ChordQuality) -> [MovableTemplate] {
        switch quality {
        case .major:
            return [
                // E-Shape (e.g. F = 133211, C = 8-10-10-9-8-8)
                MovableTemplate(shapeName: "E-Shape", rootStringIndex: 0,
                                offsets: [0, 2, 2, 1, 0, 0],
                                closedFingers: [1, 3, 4, 2, 1, 1],
                                openFingers: [nil, 2, 3, 1, nil, nil], iconicRank: 100),
                // A-Shape (e.g. B = x24442, C = x35553)
                MovableTemplate(shapeName: "A-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 2, 2, 0],
                                closedFingers: [nil, 1, 2, 3, 4, 1],
                                openFingers: [nil, nil, 1, 2, 3, nil], iconicRank: 96),
                // C-Shape (e.g. C = x32010, D = x54232)
                MovableTemplate(shapeName: "C-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, -1, -3, -2, -3],
                                closedFingers: [nil, 4, 3, 1, 2, 1],
                                openFingers: [nil, 3, 2, nil, 1, nil], iconicRank: 92),
                // D-Shape (e.g. D = xx0232, F = xx3565)
                MovableTemplate(shapeName: "D-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 3, 2],
                                closedFingers: [nil, nil, 1, 2, 4, 3],
                                openFingers: [nil, nil, nil, 1, 3, 2], iconicRank: 88),
                // G-Shape compact playable (e.g. G = 320003, C = x75558 -> top 4 or root+triad x-x-5-5-5-8 / 8-7-5-5-5-x)
                MovableTemplate(shapeName: "G-Shape", rootStringIndex: 0,
                                offsets: [0, -1, -3, -3, -3, nil],
                                closedFingers: [4, 3, 1, 1, 1, nil],
                                openFingers: [2, 1, nil, nil, nil, nil], iconicRank: 82)
            ]

        case .minor:
            return [
                MovableTemplate(shapeName: "Em-Shape", rootStringIndex: 0,
                                offsets: [0, 2, 2, 0, 0, 0],
                                closedFingers: [1, 3, 4, 1, 1, 1],
                                openFingers: [nil, 2, 3, nil, nil, nil], iconicRank: 100),
                MovableTemplate(shapeName: "Am-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 2, 1, 0],
                                closedFingers: [nil, 1, 3, 4, 2, 1],
                                openFingers: [nil, nil, 2, 3, 1, nil], iconicRank: 98),
                MovableTemplate(shapeName: "Dm-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 3, 1],
                                closedFingers: [nil, nil, 1, 3, 4, 2],
                                openFingers: [nil, nil, nil, 2, 3, 1], iconicRank: 90),
                MovableTemplate(shapeName: "Cm-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, -2, -3, -2, nil],
                                closedFingers: [nil, 4, 2, 1, 3, nil],
                                openFingers: nil, iconicRank: 80)
            ]

        case .dominant7:
            return [
                MovableTemplate(shapeName: "E7-Shape", rootStringIndex: 0,
                                offsets: [0, 2, 0, 1, 0, 0],
                                closedFingers: [1, 3, 1, 2, 1, 1],
                                openFingers: [nil, 2, nil, 1, nil, nil], iconicRank: 100),
                MovableTemplate(shapeName: "A7-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 0, 2, 0],
                                closedFingers: [nil, 1, 3, 1, 4, 1],
                                openFingers: [nil, nil, 1, nil, 2, nil], iconicRank: 96),
                MovableTemplate(shapeName: "C7-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, -1, 0, -2, nil],
                                closedFingers: [nil, 3, 2, 4, 1, nil],
                                openFingers: [nil, 3, 2, 4, 1, nil], iconicRank: 90),
                MovableTemplate(shapeName: "D7-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 1, 2],
                                closedFingers: [nil, nil, 1, 3, 2, 4],
                                openFingers: [nil, nil, nil, 2, 1, 3], iconicRank: 88)
            ]

        case .major7:
            return [
                MovableTemplate(shapeName: "Amaj7-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 1, 2, 0],
                                closedFingers: [nil, 1, 3, 2, 4, 1],
                                openFingers: [nil, nil, 2, 1, 3, nil], iconicRank: 100),
                MovableTemplate(shapeName: "Emaj7-Shape", rootStringIndex: 0,
                                offsets: [0, nil, 1, 1, 0, nil],
                                closedFingers: [1, nil, 3, 4, 2, nil],
                                openFingers: [nil, nil, 2, 3, nil, nil], iconicRank: 96),
                MovableTemplate(shapeName: "Dmaj7-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 2, 2],
                                closedFingers: [nil, nil, 1, 3, 3, 3],
                                openFingers: [nil, nil, nil, 1, 2, 3], iconicRank: 90),
                MovableTemplate(shapeName: "Cmaj7-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, -1, -3, -3, -3],
                                closedFingers: [nil, 4, 3, 1, 1, 1],
                                openFingers: [nil, 3, 2, nil, nil, nil], iconicRank: 86)
            ]

        case .minor7:
            return [
                MovableTemplate(shapeName: "Em7-Shape", rootStringIndex: 0,
                                offsets: [0, 2, 0, 0, 0, 0],
                                closedFingers: [1, 3, 1, 1, 1, 1],
                                openFingers: [nil, 2, nil, nil, nil, nil], iconicRank: 100),
                MovableTemplate(shapeName: "Am7-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 0, 1, 0],
                                closedFingers: [nil, 1, 3, 1, 2, 1],
                                openFingers: [nil, nil, 2, nil, 1, nil], iconicRank: 98),
                MovableTemplate(shapeName: "Dm7-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 1, 1],
                                closedFingers: [nil, nil, 1, 3, 2, 2],
                                openFingers: [nil, nil, nil, 2, 1, 1], iconicRank: 92),
                MovableTemplate(shapeName: "Shell m7", rootStringIndex: 0,
                                offsets: [0, nil, 0, 0, 0, nil],
                                closedFingers: [1, nil, 2, 3, 4, nil],
                                openFingers: nil, iconicRank: 82)
            ]

        case .sus2:
            return [
                MovableTemplate(shapeName: "Asus2-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 2, 0, 0],
                                closedFingers: [nil, 1, 3, 4, 1, 1],
                                openFingers: [nil, nil, 1, 2, nil, nil], iconicRank: 100),
                MovableTemplate(shapeName: "Dsus2-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 3, 0],
                                closedFingers: [nil, nil, 1, 2, 4, 1],
                                openFingers: [nil, nil, nil, 1, 3, nil], iconicRank: 94),
                MovableTemplate(shapeName: "Esus2-Shape", rootStringIndex: 0,
                                offsets: [0, 2, 4, 4, 0, 0],
                                closedFingers: [1, 2, 3, 4, 1, 1],
                                openFingers: [nil, 1, 3, 4, nil, nil], iconicRank: 84)
            ]

        case .sus4:
            return [
                MovableTemplate(shapeName: "Esus4-Shape", rootStringIndex: 0,
                                offsets: [0, 2, 2, 2, 0, 0],
                                closedFingers: [1, 2, 3, 4, 1, 1],
                                openFingers: [nil, 1, 2, 3, nil, nil], iconicRank: 100),
                MovableTemplate(shapeName: "Asus4-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 2, 3, 0],
                                closedFingers: [nil, 1, 2, 3, 4, 1],
                                openFingers: [nil, nil, 1, 2, 3, nil], iconicRank: 96),
                MovableTemplate(shapeName: "Dsus4-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 3, 3],
                                closedFingers: [nil, nil, 1, 2, 3, 4],
                                openFingers: [nil, nil, nil, 1, 2, 3], iconicRank: 90)
            ]

        case .add9:
            return [
                MovableTemplate(shapeName: "Cadd9-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, -1, -3, 0, -3],
                                closedFingers: [nil, 3, 2, 1, 4, 1],
                                openFingers: [nil, 2, 1, nil, 3, nil], iconicRank: 98),
                MovableTemplate(shapeName: "Eadd9-Shape", rootStringIndex: 0,
                                offsets: [0, 2, 4, 1, 0, 0],
                                closedFingers: [1, 2, 4, 1, 1, 1],
                                openFingers: [nil, 2, 4, 1, nil, nil], iconicRank: 90),
                MovableTemplate(shapeName: "Aadd9-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 4, 2, 0],
                                closedFingers: [nil, 1, 2, 4, 3, 1],
                                openFingers: [nil, nil, 1, 4, 2, nil], iconicRank: 88)
            ]

        case .power5:
            return [
                MovableTemplate(shapeName: "E5-Shape", rootStringIndex: 0,
                                offsets: [0, 2, 2, nil, nil, nil],
                                closedFingers: [1, 3, 4, nil, nil, nil],
                                openFingers: [nil, 1, 2, nil, nil, nil], iconicRank: 100),
                MovableTemplate(shapeName: "A5-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 2, nil, nil],
                                closedFingers: [nil, 1, 3, 4, nil, nil],
                                openFingers: [nil, nil, 1, 2, nil, nil], iconicRank: 96),
                MovableTemplate(shapeName: "D5-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 3, nil],
                                closedFingers: [nil, nil, 1, 3, 4, nil],
                                openFingers: [nil, nil, nil, 1, 3, nil], iconicRank: 90)
            ]

        case .sixth:
            return [
                MovableTemplate(shapeName: "E6-Shape", rootStringIndex: 0,
                                offsets: [0, nil, -1, 1, 0, nil],
                                closedFingers: [2, nil, 1, 4, 3, nil],
                                openFingers: nil, iconicRank: 96),
                MovableTemplate(shapeName: "A6-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 2, 2, 2],
                                closedFingers: [nil, 1, 3, 3, 3, 3],
                                openFingers: [nil, nil, 1, 1, 1, 1], iconicRank: 94),
                MovableTemplate(shapeName: "D6-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 0, 2],
                                closedFingers: [nil, nil, 1, 3, 1, 4],
                                openFingers: [nil, nil, nil, 1, nil, 2], iconicRank: 90)
            ]

        case .minor6:
            return [
                MovableTemplate(shapeName: "Em6-Shape", rootStringIndex: 0,
                                offsets: [0, nil, -1, 0, 0, nil],
                                closedFingers: [2, nil, 1, 3, 4, nil],
                                openFingers: nil, iconicRank: 96),
                MovableTemplate(shapeName: "Am6-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 2, 1, 2],
                                closedFingers: [nil, 1, 3, 3, 2, 4],
                                openFingers: [nil, nil, 2, 3, 1, 4], iconicRank: 94),
                MovableTemplate(shapeName: "Dm6-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 0, 1],
                                closedFingers: [nil, nil, 1, 4, 1, 2],
                                openFingers: [nil, nil, nil, 2, nil, 1], iconicRank: 90)
            ]

        case .diminished:
            return [
                MovableTemplate(shapeName: "Root-6 dim", rootStringIndex: 0,
                                offsets: [0, 1, 2, 0, nil, nil],
                                closedFingers: [1, 2, 4, 1, nil, nil],
                                openFingers: nil, iconicRank: 92),
                MovableTemplate(shapeName: "Root-5 dim", rootStringIndex: 1,
                                offsets: [nil, 0, 1, 2, 1, nil],
                                closedFingers: [nil, 1, 2, 4, 3, nil],
                                openFingers: nil, iconicRank: 96),
                MovableTemplate(shapeName: "Root-4 dim", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 1, 3, 1],
                                closedFingers: [nil, nil, 1, 2, 4, 3],
                                openFingers: [nil, nil, nil, 1, 3, 2], iconicRank: 90)
            ]

        case .diminished7:
            return [
                MovableTemplate(shapeName: "Root-6 dim7", rootStringIndex: 0,
                                offsets: [0, nil, -1, 0, -1, nil],
                                closedFingers: [2, nil, 1, 3, 1, nil],
                                openFingers: nil, iconicRank: 96),
                MovableTemplate(shapeName: "Root-5 dim7", rootStringIndex: 1,
                                offsets: [nil, 0, 1, -1, 1, nil],
                                closedFingers: [nil, 2, 3, 1, 4, nil],
                                openFingers: nil, iconicRank: 98),
                MovableTemplate(shapeName: "Root-4 dim7", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 1, 0, 1],
                                closedFingers: [nil, nil, 1, 3, 2, 4],
                                openFingers: [nil, nil, nil, 1, nil, 2], iconicRank: 94)
            ]

        case .augmented:
            return [
                MovableTemplate(shapeName: "Root-6 aug", rootStringIndex: 0,
                                offsets: [0, -1, -2, -3, nil, nil],
                                closedFingers: [4, 3, 2, 1, nil, nil],
                                openFingers: nil, iconicRank: 90),
                MovableTemplate(shapeName: "Root-5 aug", rootStringIndex: 1,
                                offsets: [nil, 0, -1, -2, -2, nil],
                                closedFingers: [nil, 4, 3, 1, 2, nil],
                                openFingers: nil, iconicRank: 96),
                MovableTemplate(shapeName: "Root-4 aug", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 1, 1, 0],
                                closedFingers: [nil, nil, 1, 2, 3, 1],
                                openFingers: [nil, nil, nil, 1, 2, nil], iconicRank: 94)
            ]

        case .dominant9:
            return [
                // Iconic Funk/Blues 9th (e.g. C9 = x32333, E9 = x76777)
                MovableTemplate(shapeName: "Funk 9-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, -1, 0, 0, 0],
                                closedFingers: [nil, 2, 1, 3, 3, 3],
                                openFingers: nil, iconicRank: 100),
                MovableTemplate(shapeName: "Root-6 9th", rootStringIndex: 0,
                                offsets: [0, nil, 0, 1, 0, 2],
                                closedFingers: [1, nil, 1, 2, 1, 4],
                                openFingers: [nil, nil, nil, 1, nil, 3], iconicRank: 90)
            ]

        case .major9:
            return [
                MovableTemplate(shapeName: "Root-5 maj9", rootStringIndex: 1,
                                offsets: [nil, 0, -1, 1, 0, nil],
                                closedFingers: [nil, 2, 1, 4, 3, nil],
                                openFingers: nil, iconicRank: 100),
                MovableTemplate(shapeName: "Root-6 maj9", rootStringIndex: 0,
                                offsets: [0, -1, 1, 1, nil, nil],
                                closedFingers: [2, 1, 3, 4, nil, nil],
                                openFingers: nil, iconicRank: 88)
            ]

        case .minor9:
            return [
                MovableTemplate(shapeName: "Root-5 m9", rootStringIndex: 1,
                                offsets: [nil, 0, -2, 0, 0, nil],
                                closedFingers: [nil, 2, 1, 3, 4, nil],
                                openFingers: nil, iconicRank: 100),
                MovableTemplate(shapeName: "Root-6 m9", rootStringIndex: 0,
                                offsets: [0, nil, 0, 0, 0, 2],
                                closedFingers: [1, nil, 1, 1, 1, 3],
                                openFingers: [nil, nil, nil, nil, nil, 2], iconicRank: 90)
            ]

        case .halfDiminished:
            return [
                MovableTemplate(shapeName: "Root-5 m7b5", rootStringIndex: 1,
                                offsets: [nil, 0, 1, 0, 1, nil],
                                closedFingers: [nil, 1, 3, 2, 4, nil],
                                openFingers: [nil, nil, 1, nil, 2, nil], iconicRank: 100),
                MovableTemplate(shapeName: "Root-6 m7b5", rootStringIndex: 0,
                                offsets: [0, nil, 0, 0, -1, nil],
                                closedFingers: [2, nil, 3, 4, 1, nil],
                                openFingers: nil, iconicRank: 96),
                MovableTemplate(shapeName: "Root-4 m7b5", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 1, 1, 1],
                                closedFingers: [nil, nil, 1, 2, 3, 4],
                                openFingers: [nil, nil, nil, 1, 2, 3], iconicRank: 90)
            ]

        case .sevenSus4:
            return [
                MovableTemplate(shapeName: "E7sus4-Shape", rootStringIndex: 0,
                                offsets: [0, 2, 0, 2, 0, 0],
                                closedFingers: [1, 3, 1, 4, 1, 1],
                                openFingers: [nil, 2, nil, 3, nil, nil], iconicRank: 100),
                MovableTemplate(shapeName: "A7sus4-Shape", rootStringIndex: 1,
                                offsets: [nil, 0, 2, 0, 3, 0],
                                closedFingers: [nil, 1, 2, 1, 4, 1],
                                openFingers: [nil, nil, 1, nil, 3, nil], iconicRank: 98),
                MovableTemplate(shapeName: "D7sus4-Shape", rootStringIndex: 2,
                                offsets: [nil, nil, 0, 2, 1, 3],
                                closedFingers: [nil, nil, 1, 3, 2, 4],
                                openFingers: [nil, nil, nil, 2, 1, 3], iconicRank: 92)
            ]
        }
    }

    // MARK: - Layer 2: Biomechanical Algorithmic Fretboard Voicing Solver

    /// Solves ergonomically playable chord voicings for any tuning across frets 0..14.
    private static func solveAlgorithmicVoicings(
        for chord: ChordDefinition,
        preset: TuningPreset
    ) -> [ChordVoicing] {
        let stringCount = preset.strings.count
        guard stringCount >= 4 else { return [] }
        let validPCs = chord.pitchClasses
        var bestByZone: [Int: (score: Double, voicing: ChordVoicing)] = [:]

        // Scan hand-span windows: baseFret = 0 (open) and 1...12
        for windowStart in 0...12 {
            let maxSpan = windowStart == 0 ? 4 : 3
            let windowEnd = min(maxNeckFret, windowStart + maxSpan)

            // Collect legal fret choices per string inside this hand window
            var choicesPerString: [[Int?]] = []
            for sIdx in 0..<stringCount {
                let openMidi = preset.strings[sIdx].midiNote
                var opts: [Int?] = []
                // Allow open string only in open window (windowStart == 0)
                if windowStart == 0 && validPCs.contains(PitchClass.from(midi: openMidi)) {
                    opts.append(0)
                }
                let fLo = max(1, windowStart)
                if fLo <= windowEnd {
                    for f in fLo...windowEnd {
                        if validPCs.contains(PitchClass.from(midi: openMidi + f)) {
                            opts.append(f)
                        }
                    }
                }
                opts.append(nil) // Muting is always an option
                choicesPerString.append(opts)
            }

            // Backtracking search (tiny branching factor ~2–3 per string -> < 500 combinations per window)
            var current = [Int?](repeating: nil, count: stringCount)
            func dfs(_ sIdx: Int) {
                if sIdx == stringCount {
                    evaluateCandidate(current, windowStart: windowStart)
                    return
                }
                for opt in choicesPerString[sIdx] {
                    current[sIdx] = opt
                    dfs(sIdx + 1)
                }
            }

            func evaluateCandidate(_ frets: [Int?], windowStart: Int) {
                // Must have at least 3 sounding strings (or 2 for power5)
                let minStrings = chord.quality == .power5 ? 2 : min(4, stringCount)
                let soundingIndices = frets.enumerated().compactMap { $0.element != nil ? $0.offset : nil }
                guard soundingIndices.count >= minStrings else { return }

                // Reject awkward interior muted strings (allow muted bass strings below lowest sounding, and at most 1 muted string on 6-string jazz shell voicings)
                guard let firstSound = soundingIndices.first, let lastSound = soundingIndices.last else { return }
                let interiorMutes = (firstSound...lastSound).filter { frets[$0] == nil }.count
                if interiorMutes > 1 { return }

                let frettedVals = frets.compactMap { $0 }.filter { $0 > 0 }
                let minF = frettedVals.min() ?? 0
                let maxF = frettedVals.max() ?? 0
                if windowStart > 0 && minF != windowStart { return }
                if maxF - minF > (windowStart == 0 ? 3 : 3) { return }

                // Check required chord intervals
                guard validateFrets(frets, for: chord, preset: preset) else { return }

                // Assign ergonomic fingers and reject impossible (> 4 fingers) shapes
                guard let (fingers, barre) = assignErgonomicFingers(frets: frets) else { return }

                // Score ergonomics + musical richness
                let bassMidi = preset.strings[firstSound].midiNote + (frets[firstSound] ?? 0)
                let bassIsRoot = PitchClass.from(midi: bassMidi) == chord.root
                let uniquePCs = Set(soundingIndices.map { PitchClass.from(midi: preset.strings[$0].midiNote + (frets[$0] ?? 0)) })

                var score = 0.0
                if bassIsRoot { score += 40.0 }
                score += Double(soundingIndices.count) * 8.0
                score += Double(uniquePCs.count) * 10.0
                score -= Double(interiorMutes) * 18.0
                score -= Double(maxF - minF) * 3.5
                if barre != nil { score -= 4.0 }
                if windowStart == 0 && frets.contains(where: { $0 == 0 }) { score += 14.0 }

                let zone = windowStart == 0 ? 0 : minF
                if bestByZone[zone] == nil || score > bestByZone[zone]!.score {
                    let hasOpen = frets.contains { $0 == 0 }
                    let diff = classifyDifficulty(frets: frets, barre: barre)
                    let label = hasOpen ? "Open Pos" : (barre != nil ? "Fret \(minF) Barre" : "Fret \(minF) Pos")
                    let v = buildVoicing(
                        chord: chord,
                        preset: preset,
                        frets: frets,
                        fingers: fingers,
                        barre: barre,
                        shapeLabel: label,
                        difficulty: diff
                    )
                    bestByZone[zone] = (score, v)
                }
            }

            dfs(0)
        }

        return bestByZone.values.map(\.voicing)
    }

    // MARK: - Validation, Finger Assignment & Barre Detection

    private static func validateFrets(_ frets: [Int?], for chord: ChordDefinition, preset: TuningPreset) -> Bool {
        let validPCs = chord.pitchClasses
        var presentIntervals: Set<Int> = []
        var soundingCount = 0

        for (idx, fOpt) in frets.enumerated() {
            guard let f = fOpt else { continue }
            soundingCount += 1
            let pc = PitchClass.from(midi: preset.strings[idx].midiNote + f)
            guard validPCs.contains(pc) else { return false }
            presentIntervals.insert(pc.intervalFrom(chord.root))
        }

        guard soundingCount >= (chord.quality == .power5 ? 2 : 3) else { return false }
        return chord.quality.requiredIntervals.isSubset(of: presentIntervals)
    }

    /// Assigns biomechanical fingers `1..4` (detecting valid index-finger barres). Returns `nil` if unplayable.
    private static func assignErgonomicFingers(frets: [Int?]) -> (fingers: [Int?], barre: BarreSpan?)? {
        let frettedPairs = frets.enumerated().compactMap { idx, f -> (Int, Int)? in
            guard let f, f > 0 else { return nil }
            return (idx, f)
        }
        guard !frettedPairs.isEmpty else {
            return ([Int?](repeating: nil, count: frets.count), nil)
        }

        let minFret = frettedPairs.map(\.1).min()!
        let atMinFret = frettedPairs.filter { $0.1 == minFret }
        let aboveMinFret = frettedPairs.filter { $0.1 > minFret }

        var fingers = [Int?](repeating: nil, count: frets.count)
        var barre: BarreSpan?

        // Check if a valid index-finger barre is needed / clean at `minFret`
        let hasOpenStringBetween: Bool = {
            guard let lo = atMinFret.map(\.0).min(), let hi = atMinFret.map(\.0).max(), hi > lo else { return false }
            return (lo...hi).contains { frets[$0] == 0 }
        }()

        if atMinFret.count >= 2 && !hasOpenStringBetween && (atMinFret.count + aboveMinFret.count > 4 || atMinFret.count >= 3) {
            // Use finger 1 as barre across [lo..hi] at minFret
            let lo = atMinFret.map(\.0).min()!
            let hi = atMinFret.map(\.0).max()!
            barre = BarreSpan(fret: minFret, fromStringIndex: lo, toStringIndex: hi, finger: 1)
            for (idx, _) in atMinFret { fingers[idx] = 1 }

            // Assign remaining fingers 2, 3, 4 sorted by fret then string
            guard aboveMinFret.count <= 3 else { return nil }
            let sortedRest = aboveMinFret.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }
            for (i, pair) in sortedRest.enumerated() {
                fingers[pair.0] = i + 2
            }
            return (fingers, barre)
        }

        // Non-barre assignment: must have <= 4 fretted notes
        guard frettedPairs.count <= 4 else { return nil }
        let sortedAll = frettedPairs.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }
        for (i, pair) in sortedAll.enumerated() {
            fingers[pair.0] = i + 1
        }
        return (fingers, nil)
    }

    private static func normalizeFingers(frets: [Int?], suggested: [Int?]) -> [Int?] {
        var out = [Int?](repeating: nil, count: frets.count)
        for i in 0..<frets.count {
            if let f = frets[i], f > 0 {
                out[i] = i < suggested.count ? suggested[i] : 1
            } else {
                out[i] = nil
            }
        }
        return out
    }

    private static func detectBarre(frets: [Int?], fingers: [Int?]) -> BarreSpan? {
        // Group fretted notes by (finger, fret); a barre exists when the same finger holds >= 2 strings at the same fret
        // and no open string sits strictly between those strings.
        var groups: [String: (fret: Int, finger: Int, indices: [Int])] = [:]
        for i in 0..<frets.count {
            guard let f = frets[i], f > 0, let fin = fingers[i] else { continue }
            let key = "\(fin)-\(f)"
            if var g = groups[key] {
                g.indices.append(i)
                groups[key] = g
            } else {
                groups[key] = (f, fin, [i])
            }
        }
        let candidates = groups.values
            .filter { g in
                guard g.indices.count >= 2, let lo = g.indices.min(), let hi = g.indices.max() else { return false }
                let blockedByOpen = (lo...hi).contains { frets[$0] == 0 }
                let blockedByLower = (lo...hi).contains { idx in
                    if let f = frets[idx], f > 0 && f < g.fret { return true }
                    return false
                }
                return !blockedByOpen && !blockedByLower
            }
            .sorted { $0.finger < $1.finger }

        guard let best = candidates.first, let lo = best.indices.min(), let hi = best.indices.max() else {
            return nil
        }
        return BarreSpan(fret: best.fret, fromStringIndex: lo, toStringIndex: hi, finger: best.finger)
    }

    private static func classifyDifficulty(frets: [Int?], barre: BarreSpan?) -> VoicingDifficulty {
        let hasOpen = frets.contains { $0 == 0 }
        let fretted = frets.compactMap { $0 }.filter { $0 > 0 }
        let span = (fretted.max() ?? 0) - (fretted.min() ?? 0)
        if hasOpen && barre == nil { return .open }
        if barre != nil { return .barre }
        if span >= 3 { return .pro }
        return .easy
    }

    private static func buildVoicing(
        chord: ChordDefinition,
        preset: TuningPreset,
        frets: [Int?],
        fingers: [Int?],
        barre: BarreSpan?,
        shapeLabel: String,
        difficulty: VoicingDifficulty
    ) -> ChordVoicing {
        var positions: [StringFretPosition] = []
        var firstSoundingPC: PitchClass?

        for (idx, str) in preset.strings.enumerated() {
            let f = idx < frets.count ? frets[idx] : nil
            let fin = idx < fingers.count ? fingers[idx] : nil
            if let fret = f {
                let midi = str.midiNote + fret
                let pc = PitchClass.from(midi: midi)
                if firstSoundingPC == nil { firstSoundingPC = pc }
                let interval = pc.intervalFrom(chord.root)
                positions.append(StringFretPosition(
                    stringIndex: idx,
                    stringNumber: str.stringNumber,
                    fret: fret,
                    finger: fret > 0 ? fin : nil,
                    midiNote: midi,
                    pitchClass: pc,
                    intervalLabel: chord.quality.intervalLabel(for: interval),
                    isRoot: pc == chord.root
                ))
            } else {
                positions.append(StringFretPosition(
                    stringIndex: idx,
                    stringNumber: str.stringNumber,
                    fret: nil,
                    finger: nil,
                    midiNote: nil,
                    pitchClass: nil,
                    intervalLabel: "",
                    isRoot: false
                ))
            }
        }

        let fretted = frets.compactMap { $0 }.filter { $0 > 0 }
        let minF = fretted.min() ?? 0
        let maxF = fretted.max() ?? 0
        let hasOpen = frets.contains { $0 == 0 }
        let focusStart = hasOpen ? 0 : minF

        let sig = positions.map { $0.fret.map { "\($0)" } ?? "x" }.joined(separator: "-")
        return ChordVoicing(
            id: "\(chord.symbol)-\(sig)",
            chord: chord,
            positions: positions,
            barre: barre,
            minFrettedFret: minF,
            maxFret: maxF,
            focusStartFret: focusStart,
            shapeLabel: shapeLabel,
            difficulty: difficulty,
            bassIsRoot: firstSoundingPC == chord.root
        )
    }

    /// Selects well-spaced, distinct CAGED positions along the neck so left/right swiping feels clean & progressive.
    private static func selectDistinctNeckPositions(from sorted: [ChordVoicing], maxCount: Int) -> [ChordVoicing] {
        guard !sorted.isEmpty else { return [] }
        var picked: [ChordVoicing] = []
        for candidate in sorted {
            if let last = picked.last {
                // Keep at most one primary voicing per fret start unless very distinct (e.g. Open vs Fret 1)
                if candidate.focusStartFret == last.focusStartFret {
                    // Prefer root-in-bass or more sounding strings
                    let candidateBetter = (candidate.bassIsRoot && !last.bassIsRoot)
                        || (candidate.bassIsRoot == last.bassIsRoot && candidate.soundingMidiNotes.count > last.soundingMidiNotes.count)
                    if candidateBetter {
                        picked[picked.count - 1] = candidate
                    }
                    continue
                }
                // Avoid cluttering adjacent frets like Fret 7 and Fret 8 if we already have plenty
                if picked.count >= 2 && (candidate.focusStartFret - last.focusStartFret) <= 1 && last.focusStartFret > 0 {
                    continue
                }
            }
            picked.append(candidate)
            if picked.count >= maxCount { break }
        }
        return picked
    }
}
