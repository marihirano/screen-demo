import EditorCore
import Foundation

/// The speech stretch, measured on a made-up vowel (a 140 Hz voice with a little vibrato, through three resonances like
/// an "ah"): at every speed the pitch, the vowel's colour (its resonances) and the loudness should stay put, the length
/// should be right, and the wave should stay as regular as the original (a rough, buzzy or echoey stretch is not).
enum StretchChecks {
    static let sr = 48_000.0

    static func vowel(seconds: Double) -> [Float] {
        let n = Int(seconds * sr)
        var phase = 0.0, out = [Double](repeating: 0, count: n)
        var last = -1.0
        for i in 0..<n {
            let t = Double(i) / sr
            let f0 = 140 * (1 + 0.03 * sin(2 * .pi * 5 * t))
            phase += f0 / sr
            // Glottal-ish pulse: a short smooth bump once per period.
            let ph = phase - floor(phase)
            let p = ph < 0.4 ? sin(.pi * ph / 0.4) : 0
            out[i] = p - (last < 0 ? 0 : last) * 0   // (pulse shape only)
            last = p
        }
        // Three resonances cascaded (formants 700, 1220, 2600 Hz).
        for (f, bw) in [(700.0, 90.0), (1220.0, 110.0), (2600.0, 160.0)] {
            let r = exp(-.pi * bw / sr), a1 = 2 * r * cos(2 * .pi * f / sr), a2 = -r * r, b = 1 - r
            var y1 = 0.0, y2 = 0.0
            for i in 0..<n { let y = b * out[i] + a1 * y1 + a2 * y2; out[i] = y; y2 = y1; y1 = y }
        }
        let peak = out.map { abs($0) }.max() ?? 1
        return out.enumerated().map { i, v in
            let t = Double(i) / sr
            let env = min(1, t / 0.05) * min(1, (seconds - t) / 0.05)   // soft start and end
            return Float(0.4 * v / peak * env)
        }
    }

    /// Average power in a band, measured the same way whatever the length: Hann-windowed 2048-sample frames, averaged.
    static func power(_ x: [Float], band: ClosedRange<Double>) -> Double {
        let n = 2048
        let hann = (0..<n).map { 0.5 - 0.5 * cos(2 * .pi * Double($0) / Double(n)) }
        var total = 0.0, count = 0
        var at = 0
        while at + n <= x.count {
            var f = band.lowerBound
            while f <= band.upperBound {
                let w = 2 * .pi * f / sr, c = 2 * cos(w)
                var s1 = 0.0, s2 = 0.0
                for k in 0..<n { let s = Double(x[at + k]) * hann[k] + c * s1 - s2; s2 = s1; s1 = s }
                total += s1 * s1 + s2 * s2 - c * s1 * s2
                count += 1; f += 20
            }
            at += n
        }
        return total / Double(max(count, 1))
    }

    /// Median pitch and mean regularity (how well each 40 ms matches itself one period later; 1 = perfectly regular).
    static func voice(_ x: [Float]) -> (f0: Double, regularity: Double) {
        let win = Int(0.04 * sr), hop = Int(0.01 * sr), lo = Int(sr / 300), hi = Int(sr / 80)
        var f0s: [Double] = [], regs: [Double] = []
        var i = Int(0.1 * sr)
        while i + win + hi < x.count - Int(0.1 * sr) {
            var e0 = 0.0
            for k in 0..<win { e0 += Double(x[i + k] * x[i + k]) }
            var best = 0.0, bl = lo
            for l in stride(from: lo, through: hi, by: 2) {
                var c = 0.0, e1 = 0.0
                for k in 0..<win { c += Double(x[i + k] * x[i + k + l]); e1 += Double(x[i + k + l] * x[i + k + l]) }
                let r = c / (e0 * e1).squareRoot()
                if r > best { best = r; bl = l }
            }
            f0s.append(sr / Double(bl)); regs.append(best)
            i += hop * 3
        }
        f0s.sort()
        return (f0s[f0s.count / 2], regs.reduce(0, +) / Double(regs.count))
    }

    static func rms(_ x: [Float]) -> Double { (x.reduce(0) { $0 + Double($1 * $1) } / Double(x.count)).squareRoot() }

    static func run() {
        print("Speech stretch (our own, used by preview and export)")
        let x = vowel(seconds: 4)
        let ref = voice(x)
        let m0 = Int(0.2 * sr)
        let xm = Array(x[m0..<(x.count - m0)])
        let refBands = [power(xm, band: 450...950), power(xm, band: 1000...1500), power(xm, band: 2200...3200)]
        for rate in [0.75, 1.25, 1.5, 2.0, 4.0] {
            let y = SpeechStretch.stretch([x], rate: rate)[0]
            let want = Int((Double(x.count) / rate).rounded())
            check(abs(y.count - want) <= 1, "\(rate)×: length \(Double(y.count) / sr) s (wanted \(Double(want) / sr))")
            // Skip the soft start and end, which the length change moves around.
            let m = Int(0.2 * sr)
            let mid = Array(y[m..<(y.count - m)])
            let v = voice(mid)
            check(abs(v.f0 - ref.f0) / ref.f0 < 0.03, String(format: "%.2f×: pitch stays (%.1f Hz, was %.1f)", rate, v.f0, ref.f0))
            let bands = [power(mid, band: 450...950), power(mid, band: 1000...1500), power(mid, band: 2200...3200)]
            let drift = (0..<3).map { abs(10 * log10(bands[$0] / bands[0]) - 10 * log10(refBands[$0] / refBands[0])) }.max()!
            check(drift < 2.5, String(format: "%.2f×: the vowel's colour stays (resonances move by at most %.1f dB)", rate, drift))
            check(abs(20 * log10(rms(mid) / rms(Array(x[m..<(x.count - m)])))) < 1.0, String(format: "%.2f×: loudness stays", rate))
            check(v.regularity > 0.95 * ref.regularity - 0.02, String(format: "%.2f×: the wave stays regular, not rough or buzzy (%.3f, original %.3f)", rate, v.regularity, ref.regularity))
        }
        // Edge cases: speed 1 returns the sound untouched; stereo keeps both channels in step; a very short sound survives.
        check(SpeechStretch.stretch([x], rate: 1)[0] == x, "1× leaves the sound alone")
        let st = SpeechStretch.stretch([x, x.map { -$0 }], rate: 1.5)
        check(st.count == 2 && st[0].count == st[1].count && zip(st[0], st[1]).allSatisfy { abs($0 + $1) < 1e-6 }, "stereo: both channels are stretched in step")
        check(SpeechStretch.stretch([[0.1, 0.2, 0.3]], rate: 2)[0].count == 2 && SpeechStretch.stretch([[]], rate: 2)[0].isEmpty, "very short and empty sounds don't crash")
        let silence = SpeechStretch.stretch([[Float](repeating: 0, count: 48_000)], rate: 3)[0]
        check(silence.count == 16_000 && silence.allSatisfy { $0 == 0 }, "silence stays silent")
    }
}
