import AVFoundation
import EditorCore

/// Temporary: VET_DEBUG_SOUND=<video file> VET_DEBUG_OUT=<dir> writes the audio at several speeds through the
/// export path (composition + reader) with each of Apple's stretch methods, as WAV files for measuring.
enum DebugSound {
    static func writeWAV(_ s: [Float], rate: Int, to url: URL) throws {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + s.count * 2)); d.append("WAVEfmt ".data(using: .ascii)!)
        u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(UInt32(s.count * 2))
        for v in s { var i = Int16(max(-1, min(1, v)) * 32767).littleEndian; d.append(Data(bytes: &i, count: 2)) }
        try d.write(to: url)
    }
    static func run() async throws -> Bool {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["VET_DEBUG_SOUND"], let dir = env["VET_DEBUG_OUT"] else { return false }
        let url = URL(fileURLWithPath: path)
        let info = try await VideoInfo.load(url)
        let decoded = try await SoundRender.decode(asset: AVURLAsset(url: url))
        for rate in [1.0, 1.25, 1.5, 2.0, 4.0] {
            var tl = Timeline()
            tl.clips = [Clip(start: 0, end: info.duration, rate: rate)]
            tl.audioTracks = [AudioTrack(index: 0, kind: .microphone, gainDB: 0)]
            let map = TimeMap(timeline: tl, sourceDuration: info.duration)
            guard let sound = SoundRender.render(tracks: decoded, timeline: tl, map: map, offset: info.start) else { continue }
            try writeWAV(sound[0], rate: 48000, to: URL(fileURLWithPath: dir).appendingPathComponent("ours-\(rate).wav"))
            print("ours", rate, "secs", Double(sound[0].count) / 48000)
        }
        return true
    }
}

enum DebugStretch {
    static func run() async throws -> Bool {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["VET_DEBUG_STRETCH"], let dir = env["VET_DEBUG_OUT"] else { return false }
        let s = try await SoundChecks.samples(URL(fileURLWithPath: path))
        for rate in [1.25, 1.5, 2.0, 4.0, 0.75] {
            let t0 = Date()
            let o = SpeechStretch.stretch([s], rate: rate)[0]
            print("rate", rate, "in", s.count, "out", o.count, "ms", Int(Date().timeIntervalSince(t0) * 1000))
            try DebugSound.writeWAV(o, rate: 48000, to: URL(fileURLWithPath: dir).appendingPathComponent("wsola-\(rate).wav"))
        }
        return true
    }
}
