import AVFoundation

/// How loud the recording is over time, per sound track, for the wave drawn in the clip bars (C1).
/// `tracks[i][n]` = the loudest moment of the file's audio track `i` in its n-th slice of
/// 1 / `peaksPerSecond` seconds of recording, from 0 (silent) to 1 (full scale).
public struct SoundWave: Equatable, Sendable {
    public let peaksPerSecond: Int
    public let tracks: [[Float]]

    public init(peaksPerSecond: Int, tracks: [[Float]]) { self.peaksPerSecond = peaksPerSecond; self.tracks = tracks }

    /// Number of sound tracks in the file (0 = silent video).
    public var trackCount: Int { tracks.count }

    /// Reads every sound track of the video. Returns an empty wave for a video without sound.
    public static func load(_ url: URL, peaksPerSecond: Int = Settings.soundWavePeaksPerSecond) async throws -> SoundWave {
        let asset = AVURLAsset(url: url)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        var tracks: [[Float]] = []
        for track in audio { tracks.append(try await peaks(of: track, asset: asset, peaksPerSecond: peaksPerSecond)) }
        return SoundWave(peaksPerSecond: peaksPerSecond, tracks: tracks)
    }

    /// One track, read as mono at a low rate (enough for a picture), then the loudest sample per slice.
    static func peaks(of track: AVAssetTrack, asset: AVAsset, peaksPerSecond: Int) async throws -> [Float] {
        let rate = 8_000
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(out)
        guard reader.startReading() else { return [] }
        let start = try await track.load(.timeRange).start.seconds
        let perSlice = max(1, rate / peaksPerSecond)
        // The track can start a little after 0; leave its first slices empty.
        var peaks = [Float](repeating: 0, count: Int(start * Double(peaksPerSecond)))
        var current: Float = 0, count = 0
        while let buffer = out.copyNextSampleBuffer() {
            guard let block = buffer.dataBuffer else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var data = [Float](repeating: 0, count: length / 4)
            data.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!) }
            for v in data {
                current = max(current, abs(v)); count += 1
                if count == perSlice { peaks.append(min(current, 1)); current = 0; count = 0 }
            }
        }
        if count > 0 { peaks.append(min(current, 1)) }
        return peaks
    }

    /// Loudness of the unmuted tracks (the loudest of them) for the source moments `from`–`to`, split into
    /// `count` columns, each 0–1 on a decibel scale, so quiet speech still shows. Empty if nothing is heard.
    public func columns(from: Double, to: Double, count: Int, muted: (Int) -> Bool) -> [Float] {
        let heard = tracks.indices.filter { !muted($0) }
        guard !heard.isEmpty, count > 0, to > from else { return [] }
        let step = (to - from) / Double(count)
        return (0..<count).map { c in
            let a = Int(((from + Double(c) * step) * Double(peaksPerSecond)).rounded(.down))
            let b = max(a + 1, Int(((from + Double(c + 1) * step) * Double(peaksPerSecond)).rounded(.up)))
            var peak: Float = 0
            for t in heard {
                let p = tracks[t]
                guard a < p.count else { continue }
                for i in max(a, 0)..<min(b, p.count) { peak = max(peak, p[i]) }
            }
            return Self.level(peak)
        }
    }

    /// 0–1 from a peak, on a decibel scale with `floorDecibels` as silence.
    public static func level(_ peak: Float, floorDecibels: Float = -48) -> Float {
        guard peak > 0 else { return 0 }
        return max(0, min(1, 1 - 20 * log10(peak) / floorDecibels))
    }
}
