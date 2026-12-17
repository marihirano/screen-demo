import Accelerate
import Foundation

/// Our own speech-friendly time stretch (WSOLA: waveform-similarity overlap-add), used by both the preview and the
/// export so a sped-up or slowed clip sounds the same in both. Apple's stretch (`AVAudioTimePitchAlgorithm`) sounded
/// robotic on Mari's voice, and what the player and the export do with it can't be controlled.
///
/// How it works, in plain words: the sound is cut into short overlapping pieces (~25 ms). To go faster, the next piece
/// is taken from further ahead; to go slower, from not so far ahead. Instead of taking it exactly there, it slides a
/// little (up to ±`tolerance`) to the place where the wave lines up best with where the last piece ended, so the voice's
/// vibrations continue without a jump. That keeps the pitch and the voice's character; nothing is re-synthesised.
public enum SpeechStretch {
    /// `channels`: one array per channel, all the same length. Returns the same number of channels, each
    /// about `count / rate` long. `rate` > 1 is faster (shorter), < 1 slower.
    public static func stretch(_ channels: [[Float]], rate: Double, sampleRate: Double = Double(Settings.soundSampleRate)) -> [[Float]] {
        guard let first = channels.first, !first.isEmpty else { return channels }
        guard abs(rate - 1) > 1e-6 else { return channels }
        let count = first.count
        let outCount = Int((Double(count) / rate).rounded())
        guard outCount > 0 else { return channels.map { _ in [] } }

        // Piece length N (even), the output moves by N/2 each time (Hann pieces at 50% overlap add up to exactly 1).
        var n = Int(Settings.stretchPieceSeconds * sampleRate) & ~1
        n = max(64, n)
        let hs = n / 2
        let ha = Double(hs) * rate                       // how far ahead the input moves per output piece
        let tol = Int(Settings.stretchSearchSeconds * sampleRate)

        // Padding so pieces near both ends and the search can read past the edges (silence).
        let pad = n + tol + Int(ha) + 8
        let padded: [[Float]] = channels.map { ch in [Float](repeating: 0, count: pad) + ch + [Float](repeating: 0, count: pad + Int(ha) + n) }

        // A mono, 4× thinner copy to search on (cheap), then a fine search at full rate around the best spot.
        let dec = 4
        let mono: [Float] = {
            var m = [Float](repeating: 0, count: padded[0].count)
            for ch in padded { vDSP.add(m, ch, result: &m) }
            return m
        }()
        let thin: [Float] = (0..<(mono.count / dec)).map { i in
            var s: Float = 0
            for k in 0..<dec { s += mono[i * dec + k] }
            return s
        }

        let window: [Float] = (0..<n).map { 0.5 - 0.5 * cos(2 * .pi * Float($0) / Float(n)) }
        var out = [[Float]](repeating: [Float](repeating: 0, count: outCount + 3 * n), count: channels.count)

        func dot(_ a: UnsafePointer<Float>, _ b: UnsafePointer<Float>, _ len: Int) -> Float {
            var r: Float = 0; vDSP_dotpr(a, 1, b, 1, &r, vDSP_Length(len)); return r
        }
        /// Best start (in `signal`, step `step` samples) within `lo...hi` for a piece of `len` samples that continues `target`.
        func best(_ signal: [Float], _ target: UnsafePointer<Float>, len: Int, lo: Int, hi: Int, energyTarget: Float) -> Int {
            var bestPos = (lo + hi) / 2, bestScore = -Float.infinity
            signal.withUnsafeBufferPointer { sp in
                guard lo >= 0, hi + len <= sp.count else { return }
                var energy = dot(sp.baseAddress! + lo, sp.baseAddress! + lo, len)
                for pos in lo...hi {
                    if pos > lo {   // slide the energy window by one sample
                        let out = sp[pos - 1], inn = sp[pos + len - 1]
                        energy += inn * inn - out * out
                    }
                    let c = dot(sp.baseAddress! + pos, target, len)
                    // Normalised similarity; a small floor keeps silence from dividing by ~0.
                    let score = c / sqrt(max(energy, 1e-9) * max(energyTarget, 1e-9) + 1e-9)
                    if score > bestScore { bestScore = score; bestPos = pos }
                }
            }
            return bestPos
        }

        var prev: Int? = nil                              // where the last piece was taken from (in `padded`)
        // Pieces start one before the beginning (k = -1, reading silence) so the first samples get a full overlap.
        var k = -1
        while true {
            let outStart = k * hs
            if outStart >= outCount { break }
            let nominal = pad + Int((Double(k) * ha).rounded())
            var pos = nominal
            if let prev {
                // The wave that follows the last piece naturally is what this piece should line up with.
                let want = prev + hs
                let lo = max(0, nominal - tol), hi = min(padded[0].count - n - 1, nominal + tol)
                if hi > lo, want + n <= padded[0].count {
                    // Coarse (thin) search, then fine search ±dec around it.
                    let tn = n / dec
                    let tl = lo / dec, th = hi / dec
                    let tTarget = Array(thin[(want / dec)..<(want / dec + tn)])
                    var tEnergy: Float = 0; vDSP_dotpr(tTarget, 1, tTarget, 1, &tEnergy, vDSP_Length(tn))
                    let coarse = tTarget.withUnsafeBufferPointer { best(thin, $0.baseAddress!, len: tn, lo: tl, hi: min(th, thin.count - tn - 1), energyTarget: tEnergy) }
                    let target = Array(mono[want..<(want + n)])
                    var e: Float = 0; vDSP_dotpr(target, 1, target, 1, &e, vDSP_Length(n))
                    let flo = max(lo, coarse * dec - dec), fhi = min(hi, coarse * dec + dec)
                    pos = target.withUnsafeBufferPointer { best(mono, $0.baseAddress!, len: n, lo: flo, hi: max(flo, fhi), energyTarget: e) }
                }
            }
            for c in 0..<channels.count {
                padded[c].withUnsafeBufferPointer { src in
                    out[c].withUnsafeMutableBufferPointer { dst in
                        for i in 0..<n where outStart + hs + i < dst.count && pos + i < src.count {
                            dst[outStart + hs + i] += src[pos + i] * window[i]
                        }
                    }
                }
            }
            prev = pos
            k += 1
        }
        return out.map { Array($0[hs..<(hs + outCount)]) }
    }
}
