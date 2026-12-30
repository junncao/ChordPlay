import Foundation
import TunerCore

var failures: [String] = []
let std = InstrumentPresets.guitarStandard

print("==========================================================================")
print("  ChordPlay Commercial Chord & CAGED Fretboard Voicing Verification")
print("==========================================================================\n")

// 1. Exhaustive 12 Roots x 19 Qualities = 228 Chords on Standard Guitar
var totalChords = 0
var totalVoicings = 0
var minVoicingsPerChord = Int.max

for root in PitchClass.allCases {
    for quality in ChordQuality.allCases {
        totalChords += 1
        let chord = ChordDefinition(root: root, quality: quality)
        let voicings = ChordVoicingEngine.voicings(for: chord, preset: std)
        totalVoicings += voicings.count
        minVoicingsPerChord = min(minVoicingsPerChord, voicings.count)

        if voicings.count < 2 {
            failures.append("\(chord.symbol) only produced \(voicings.count) voicing(s)")
        }

        // Strict ascending fret order (swipe left -> higher frets)
        for i in 1..<voicings.count {
            if voicings[i].focusStartFret < voicings[i - 1].focusStartFret {
                failures.append("\(chord.symbol) out-of-order frets: \(voicings[i - 1].focusStartFret) -> \(voicings[i].focusStartFret)")
            }
        }

        let validPCs = chord.pitchClasses
        for v in voicings {
            var foundIntervals: Set<Int> = []
            for pos in v.positions where !pos.isMuted {
                guard let pc = pos.pitchClass else {
                    failures.append("\(chord.symbol) \(v.tabSignature) missing PC")
                    continue
                }
                if !validPCs.contains(pc) {
                    failures.append("\(chord.symbol) \(v.tabSignature) invalid note \(pc.displayName)")
                }
                foundIntervals.insert(pc.intervalFrom(root))
            }
            if !quality.requiredIntervals.isSubset(of: foundIntervals) {
                failures.append("\(chord.symbol) \(v.tabSignature) missing required interval(s)")
            }
            if v.maxFret > ChordVoicingEngine.maxNeckFret {
                failures.append("\(chord.symbol) \(v.tabSignature) exceeds max fret \(v.maxFret)")
            }
        }
    }
}

print("[1] Standard Guitar Exhaustive Audit: \(totalChords) chords, \(totalVoicings) voicings (avg \(String(format: "%.1f", Double(totalVoicings)/Double(totalChords))) positions/chord, min=\(minVoicingsPerChord))")

// 2. Iconic Open & Barre Check (Print C Major & Am7 CAGED progression!)
for (root, q, expectedFirst) in [
    (PitchClass.c, ChordQuality.major, "x32010"),
    (.g, .major, "320003"),
    (.d, .major, "xx0232"),
    (.a, .minor, "x02210"),
    (.e, .minor, "022000"),
    (.f, .major, "133211"),
    (.c, .add9, "x32033"),
    (.f, .major7, "xx3210")
] {
    let chord = ChordDefinition(root: root, quality: q)
    let vs = ChordVoicingEngine.voicings(for: chord, preset: std)
    let firstSig = vs.first?.tabSignature ?? "NONE"
    if firstSig != expectedFirst {
        failures.append("Iconic \(chord.symbol) expected \(expectedFirst), got \(firstSig)")
    }
    let summary = vs.map { "\($0.shapeLabel)(\($0.tabSignature))" }.joined(separator: " -> ")
    print("  [Iconic] \(chord.symbol.padding(toLength: 6, withPad: " ", startingAt: 0)): \(summary)")
}

// 3. Alternate Tunings Solver Audit (Drop D, DADGAD, Open G, Eb Standard, Ukulele)
for preset in [
    InstrumentPresets.guitarDropD,
    InstrumentPresets.guitarDADGAD,
    InstrumentPresets.guitarOpenG,
    InstrumentPresets.guitarHalfStepDown,
    InstrumentPresets.ukuleleStandard
] {
    var okCount = 0
    let roots: [PitchClass] = [.c, .d, .e, .g, .a]
    let qs: [ChordQuality] = [.major, .minor, .dominant7, .major7]
    for r in roots {
        for q in qs {
            let chord = ChordDefinition(root: r, quality: q)
            let vs = ChordVoicingEngine.voicings(for: chord, preset: preset)
            if !vs.isEmpty { okCount += 1 }
            else { failures.append("Alt tuning \(preset.name) failed \(chord.symbol)") }
        }
    }
    print("[3] Alternate Tuning '\(preset.name)': \(okCount)/\(roots.count * qs.count) chords solved cleanly")
}

// 4. Polyphonic 6-String Karplus-Strong Synth Smoke Test
do {
    let synth = ReferenceToneSynth(sampleRate: 48_000)
    let cMaj = ChordVoicingEngine.voicings(for: ChordDefinition(root: .c, quality: .major), preset: std)[0]
    let freqs = cMaj.soundingMidiNotes.map { NoteMath.frequencyForMidi($0) }
    synth.playStrum(frequenciesHz: freqs, staggerSeconds: 0.026)
    var buf = [Float](repeating: 0, count: 4800)
    buf.withUnsafeMutableBufferPointer { synth.render(into: $0.baseAddress!, frameCount: 4800) }
    let peak = buf.map { abs($0) }.max() ?? 0
    let hasNaN = buf.contains { $0.isNaN || $0.isInfinite }
    print(String(format: "[4] 6-Voice Polyphonic Strum Render: peak=%.3f, NaN=%@", peak, hasNaN ? "YES" : "NO"))
    if peak < 0.05 || peak > 1.0 || hasNaN {
        failures.append("Polyphonic synth output abnormal (peak=\(peak), hasNaN=\(hasNaN))")
    }
}

print("\n==========================================================================")
if failures.isEmpty {
    print("  ALL 228 CHORDS + ALT TUNINGS + POLYPHONIC STRUM PASSED (0 failures)!")
    print("==========================================================================")
    exit(0)
} else {
    print("  FAILURES (\(failures.count)):")
    for f in failures.prefix(20) { print("   - \(f)") }
    print("==========================================================================")
    exit(1)
}
