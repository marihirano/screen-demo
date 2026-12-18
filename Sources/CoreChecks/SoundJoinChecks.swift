import AVFoundation
import EditorCore
import Foundation

/// Recording: the microphone's pieces of sound are joined back to back (`SoundJoiner`), so a USB microphone whose
/// clock runs a little off the Mac's no longer loses slices of the voice (Mari's 2026-12-18 take lost a third).
enum SoundJoinChecks {
    static let rate = 48_000.0
    static let piece = 1024

    /// Beeps (1 kHz, 0.1 s) at every whole second from 1 to 9; a quiet 440 Hz tone the rest of the time.
    static func signal(_ i: Int) -> Float {
        let t = Double(i) / rate
        let f = t - t.rounded(.down)
        if t >= 1, t < 10, f < 0.1 { return Float(0.5 * sin(2 * .pi * 1000 * t)) }
        return Float(0.2 * sin(2 * .pi * 440 * t))
    }

    /// Host-clock start of each piece: the device's clock runs `ppm` fast (+) or slow (−), plus a little wobble.
    static func stamps(count: Int, ppm: Double, wobble: Double) -> [Double] {
        var g = SystemRandomNumberGenerator()
        return (0..<count).map { k in
            Double(k * piece) / rate / (1 + ppm / 1_000_000) + Double.random(in: -wobble...wobble, using: &g)
        }
    }

    static func run(tmp: URL) async throws {
        print("Preview: the picture follows the sound")
        do {
            typealias P = PlaybackController
            let up = 1 + Settings.pictureCatchUp, down = 1 - Settings.pictureCatchUp
            check(await P.nudge(forDrift: 0.02, current: 1) == 1, "a little off: the picture keeps its speed")
            check(await P.nudge(forDrift: 0.1, current: 1) == up, "picture behind the sound (it froze at a speed change): it speeds up")
            check(await P.nudge(forDrift: -0.1, current: 1) == down, "picture ahead: it slows down")
            check(await P.nudge(forDrift: 0.25, current: 1) == 1 + Settings.pictureCatchUpFast, "far behind (after a deleted part): it catches up faster")
            check(await P.nudge(forDrift: 0.03, current: up) == up, "it keeps catching up until it's in step (not changing speed back and forth)")
            check(await P.nudge(forDrift: 0, current: up) == up, "…a hair past the sound (switching back costs a moment)")
            check(await P.nudge(forDrift: -0.03, current: up) == 1, "past the sound: normal speed")
            check(await P.nudge(forDrift: 0.3, current: up) == 1 + Settings.pictureCatchUpFast, "fell further behind while catching up: faster")
            check(await P.nudge(forDrift: 0.03, current: down) == 1, "was ahead, now past: normal speed")
            check(await P.nudge(forDrift: nil, current: up) == 1, "no sound playing: normal speed")
        }
        print("Recording: sound pieces joined back to back")
        let pieces = Int(10.5 * rate) / piece

        // The old rule (drop any piece that starts before the last one ended) on a typical USB microphone.
        do {
            let s = stamps(count: pieces, ppm: 60, wobble: 0.0003)
            var lastEnd = -Double.infinity, dropped = 0
            for t in s { if t < lastEnd { dropped += 1 } else { lastEnd = t + Double(piece) / rate } }
            check(Double(dropped) / Double(pieces) > 0.2, "the old rule drops many pieces of a slightly fast mic (\(dropped) of \(pieces)): the robotic sound")
            var j = SoundJoiner(tolerance: Int64(Settings.soundJoinToleranceSeconds * rate))
            var written = 0
            for t in s {
                if case let .write(_, silence, skip) = j.place(start: Int64((t * rate).rounded()), count: piece) {
                    written += piece - skip + silence
                }
            }
            check(written == pieces * piece, "the joiner keeps every sample of it (\(written) of \(pieces * piece))")
        }
        // The joiner's three cases.
        do {
            var j = SoundJoiner(tolerance: 960)
            check(j.place(start: 4800, count: 1024) == .write(at: 4800, silence: 0, skip: 0), "first piece goes where its stamp says")
            check(j.place(start: 4800 + 1024 - 30, count: 1024) == .write(at: 5824, silence: 0, skip: 0), "a small overlap is joined, not dropped")
            check(j.place(start: 6848 + 2048, count: 1024) == .write(at: 8896, silence: 2048, skip: 0), "a real gap (missing pieces) is filled with silence")
            var k = SoundJoiner(tolerance: 960)
            _ = k.place(start: 0, count: 1024)
            check(k.place(start: 1024 - 1500, count: 1024) == .drop, "a piece entirely over written sound is dropped")
            var m = SoundJoiner(tolerance: 960)
            _ = m.place(start: 0, count: 4000)
            check(m.place(start: 4000 - 1500, count: 4000) == .write(at: 4000, silence: 0, skip: 1500), "a large overlap is trimmed off the new piece")
        }

        // Through the real movie writer: mono (like the microphone) and planar stereo (like the Mac's sound),
        // a fast, a slow and a very drifting clock, and a missing piece at 5 s.
        for (name, channels, planar) in [("mono mic", 1, false), ("stereo Mac sound", 2, true)] {
            for (ppm, label) in [(60.0, "slightly fast clock"), (-60.0, "slightly slow clock"), (4000.0, "very fast clock")] {
                let url = tmp.appendingPathComponent("join-\(channels)-\(Int(ppm)).mov")
                try await write(url: url, channels: channels, planar: planar, stamps: stamps(count: pieces, ppm: ppm, wobble: 0.0003),
                                missing: Int(5.3 * rate) / piece)
                let s = try await SoundChecks.samples(url)
                let expected = Double(pieces * piece) / rate / (1 + ppm / 1_000_000)
                let length = Double(s.count) / rate
                check(abs(length - expected) < 0.05, "\(name), \(label): sound is as long as recorded (\(String(format: "%.3f", length)) s, expected \(String(format: "%.3f", expected)))")
                var worst = 0.0
                for sec in 1...9 {
                    let truth = Double(sec) / (1 + ppm / 1_000_000)
                    guard let at = onset(s, after: truth - 0.08) else { worst = 9; break }
                    worst = max(worst, abs(at - truth))
                }
                check(worst < Settings.soundJoinToleranceSeconds + 0.006, "\(name), \(label): every beep within \(Int(Settings.soundJoinToleranceSeconds * 1000)) ms of its moment (worst \(String(format: "%.1f", worst * 1000)) ms)")
                // The tone between beeps never drops out, except the one missing piece (silence of ~21 ms).
                var holes = 0, i = Int(0.2 * rate)
                let w = Int(0.005 * rate)
                while i + w < s.count - Int(0.2 * rate) {
                    if SoundChecks.rms(s, Double(i) / rate, Double(i + w) / rate) < 0.05 { holes += 1 }
                    i += w
                }
                check(holes <= 6, "\(name), \(label): no dropouts in the voice besides the missing piece (\(holes) quiet 5 ms spots)")
            }
        }
    }

    static func onset(_ s: [Float], after from: Double) -> Double? {
        let i = max(0, Int(from * rate))
        guard i < s.count, let k = s[i...].firstIndex(where: { abs($0) > 0.3 }) else { return nil }
        return Double(k) / rate
    }

    /// Writes the signal in pieces stamped with `stamps` (one piece left out) through `SoundTrackFeeder`.
    static func write(url: URL, channels: Int, planar: Bool, stamps: [Double], missing: Int) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: Settings.recordingAudioBitRatePerChannel * channels,
        ])
        input.expectsMediaDataInRealTime = true
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let feeder = SoundTrackFeeder(input: input)
        var flags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
        if planar { flags |= kAudioFormatFlagIsNonInterleaved }
        let bpf = UInt32(4 * (planar ? 1 : channels))
        var asbd = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: flags,
                                               mBytesPerPacket: bpf, mFramesPerPacket: 1, mBytesPerFrame: bpf,
                                               mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                       magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        for (k, t) in stamps.enumerated() where k != missing {
            var data = [Float](repeating: 0, count: piece * channels)
            for i in 0..<piece {
                let v = signal(k * piece + i)
                for c in 0..<channels { data[planar ? c * piece + i : i * channels + c] = v }
            }
            let bytes = data.count * 4
            var block: CMBlockBuffer?
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                               customBlockSource: nil, offsetToData: 0, dataLength: bytes,
                                               flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
            data.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: bytes) }
            var sample: CMSampleBuffer?
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: format!,
                                                                 sampleCount: piece, presentationTimeStamp: CMTime(seconds: t, preferredTimescale: 1_000_000_000),
                                                                 packetDescriptions: nil, sampleBufferOut: &sample)
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            feeder.append(sample!, start: CMTime(seconds: max(0, t), preferredTimescale: 1_000_000_000))
        }
        input.markAsFinished()
        await writer.finishWriting()
    }
}
