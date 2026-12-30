import XCTest
@testable import TunerCore

final class ChordVoicingTests: XCTestCase {

    func testAll228StandardGuitarChordsProduceValidOrderedVoicings() {
        let std = InstrumentPresets.guitarStandard
        for root in PitchClass.allCases {
            for quality in ChordQuality.allCases {
                let chord = ChordDefinition(root: root, quality: quality)
                let voicings = ChordVoicingEngine.voicings(for: chord, preset: std)
                XCTAssertGreaterThanOrEqual(voicings.count, 2, "\(chord.symbol) must have multiple fretboard positions")

                // Verify strictly non-decreasing fret position order (left-swipe = higher frets!)
                for i in 1..<voicings.count {
                    XCTAssertGreaterThanOrEqual(
                        voicings[i].focusStartFret,
                        voicings[i - 1].focusStartFret,
                        "\(chord.symbol) voicings must be sorted low -> high fret"
                    )
                }

                // Verify every single note in every voicing belongs to the chord and fits within human stretch
                let validPCs = chord.pitchClasses
                for v in voicings {
                    var foundIntervals: Set<Int> = []
                    for pos in v.positions where !pos.isMuted {
                        guard let pc = pos.pitchClass else {
                            XCTFail("Sounding position missing pitch class in \(chord.symbol)")
                            continue
                        }
                        XCTAssertTrue(validPCs.contains(pc), "\(chord.symbol) voicing \(v.tabSignature) contains invalid note \(pc.displayName)")
                        foundIntervals.insert(pc.intervalFrom(root))
                    }
                    XCTAssertTrue(
                        quality.requiredIntervals.isSubset(of: foundIntervals),
                        "\(chord.symbol) voicing \(v.tabSignature) missing required chord tones"
                    )
                    XCTAssertLessThanOrEqual(v.maxFret, ChordVoicingEngine.maxNeckFret)
                }
            }
        }
    }

    func testIconicOpenChordsAppearFirstOnLowFrets() {
        let std = InstrumentPresets.guitarStandard

        let cMaj = ChordVoicingEngine.voicings(for: ChordDefinition(root: .c, quality: .major), preset: std)
        XCTAssertEqual(cMaj.first?.tabSignature, "x32010", "C Major Pos 1 must be iconic Open C (x32010)")
        XCTAssertEqual(cMaj.first?.focusStartFret, 0)

        let gMaj = ChordVoicingEngine.voicings(for: ChordDefinition(root: .g, quality: .major), preset: std)
        XCTAssertEqual(gMaj.first?.tabSignature, "320003", "G Major Pos 1 must be iconic Open G (320003)")

        let dMaj = ChordVoicingEngine.voicings(for: ChordDefinition(root: .d, quality: .major), preset: std)
        XCTAssertEqual(dMaj.first?.tabSignature, "xx0232", "D Major Pos 1 must be iconic Open D (xx0232)")

        let aMin = ChordVoicingEngine.voicings(for: ChordDefinition(root: .a, quality: .minor), preset: std)
        XCTAssertEqual(aMin.first?.tabSignature, "x02210", "Am Pos 1 must be iconic Open Am (x02210)")

        let fMaj = ChordVoicingEngine.voicings(for: ChordDefinition(root: .f, quality: .major), preset: std)
        XCTAssertEqual(fMaj.first?.tabSignature, "133211", "F Major Pos 1 must be classic 1st-fret E-shape barre (133211)")
        XCTAssertNotNil(fMaj.first?.barre, "F Major 133211 must detect index-finger barre at fret 1")
    }

    func testAlternateTuningsSolveValidVoicings() {
        let presets = [
            InstrumentPresets.guitarDropD,
            InstrumentPresets.guitarDADGAD,
            InstrumentPresets.guitarOpenG,
            InstrumentPresets.ukuleleStandard
        ]
        for preset in presets {
            for root in [PitchClass.c, .d, .g, .a, .e] {
                let chord = ChordDefinition(root: root, quality: .major)
                let voicings = ChordVoicingEngine.voicings(for: chord, preset: preset)
                XCTAssertFalse(voicings.isEmpty, "\(chord.symbol) on \(preset.name) must solve valid voicings")
            }
        }
    }
}
