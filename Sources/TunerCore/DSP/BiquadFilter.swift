import Foundation

/// High-precision 2nd-order Direct Form II Transposed IIR Biquad filter.
/// Zero allocations during real-time processing.
public struct BiquadFilter: Sendable {
    private var b0: Double = 1
    private var b1: Double = 0
    private var b2: Double = 0
    private var a1: Double = 0
    private var a2: Double = 0

    private var z1: Double = 0
    private var z2: Double = 0

    public init() {}

    /// Configure as a 2nd-order Butterworth High-Pass Filter.
    public static func highPass(cutoffHz: Double, sampleRate: Double, q: Double = 0.7071067811865476) -> BiquadFilter {
        var f = BiquadFilter()
        let clampedCutoff = min(max(cutoffHz, 5.0), sampleRate * 0.45)
        let w0 = 2.0 * Double.pi * clampedCutoff / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * q)
        let a0 = 1.0 + alpha

        f.b0 = ((1.0 + cosW0) / 2.0) / a0
        f.b1 = (-(1.0 + cosW0)) / a0
        f.b2 = ((1.0 + cosW0) / 2.0) / a0
        f.a1 = (-2.0 * cosW0) / a0
        f.a2 = (1.0 - alpha) / a0
        return f
    }

    /// Configure as a 2nd-order Butterworth Low-Pass Filter.
    public static func lowPass(cutoffHz: Double, sampleRate: Double, q: Double = 0.7071067811865476) -> BiquadFilter {
        var f = BiquadFilter()
        let clampedCutoff = min(max(cutoffHz, 50.0), sampleRate * 0.45)
        let w0 = 2.0 * Double.pi * clampedCutoff / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * q)
        let a0 = 1.0 + alpha

        f.b0 = ((1.0 - cosW0) / 2.0) / a0
        f.b1 = (1.0 - cosW0) / a0
        f.b2 = ((1.0 - cosW0) / 2.0) / a0
        f.a1 = (-2.0 * cosW0) / a0
        f.a2 = (1.0 - alpha) / a0
        return f
    }

    /// Configure as a Notch filter (e.g., 50Hz / 60Hz mains hum suppression).
    public static func notch(centerHz: Double, sampleRate: Double, q: Double = 10.0) -> BiquadFilter {
        var f = BiquadFilter()
        let w0 = 2.0 * Double.pi * centerHz / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * q)
        let a0 = 1.0 + alpha

        f.b0 = 1.0 / a0
        f.b1 = (-2.0 * cosW0) / a0
        f.b2 = 1.0 / a0
        f.a1 = (-2.0 * cosW0) / a0
        f.a2 = (1.0 - alpha) / a0
        return f
    }

    public mutating func reset() {
        z1 = 0
        z2 = 0
    }

    @inline(__always)
    public mutating func process(_ input: Float) -> Float {
        let x = Double(input)
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return Float(y)
    }

    public mutating func processBuffer(input: UnsafePointer<Float>, output: UnsafeMutablePointer<Float>, count: Int) {
        for i in 0..<count {
            let x = Double(input[i])
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            output[i] = Float(y)
        }
    }
}
