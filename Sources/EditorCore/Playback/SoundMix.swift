import AVFoundation

/// How the recording's sound follows the edits (C1). Preview and export both come here, so a cut,
/// a sped-up clip or a muted track sounds the same in both.
///
/// - Deleted parts are skipped, with a short fade out and in at each jump so it doesn't click
///   (`Settings.soundCutFadeSeconds`, in finished-video seconds).
/// - Sped-up clips keep the voice's pitch (the "spectral" time-stretch, which works from 1/32× to 32×).
/// - Muted tracks are left out.
public enum SoundMix {
    /// Keeps the pitch when a clip plays faster or slower.
    public static let pitchAlgorithm = AVAudioTimePitchAlgorithm.spectral

    /// Spectral is best up to 2× but turns robotic on speech above it; then the time-domain method is used.
    public static func pitchAlgorithm(for map: TimeMap) -> AVAudioTimePitchAlgorithm {
        map.pieces.contains { $0.rate > Settings.soundSpectralMaxRate + 1e-6 } ? .timeDomain : .spectral
    }

    /// Where the sound has to fade: at a piece's start (`fadeIn`) or end (`fadeOut`), because the video
    /// jumps there. Splitting a clip without deleting anything (e.g. only to change its speed) doesn't fade.
    public struct Junction: Equatable, Sendable {
        public let fadeIn: Bool, fadeOut: Bool
    }

    public static func junctions(_ map: TimeMap) -> [Junction] {
        let p = map.pieces
        return p.indices.map { i in
            let jumpBefore = i == 0 ? p[i].source.start > 0.001 : abs(p[i - 1].source.end - p[i].source.start) > 0.001
            let jumpAfter = i == p.count - 1 ? p[i].source.end < map.sourceDuration - 0.001 : abs(p[i + 1].source.start - p[i].source.end) > 0.001
            return Junction(fadeIn: jumpBefore, fadeOut: jumpAfter)
        }
    }

    // MARK: Preview

    /// Volumes for the player, which plays the recording itself (source clock) and jumps over deleted parts:
    /// silent outside the kept parts, fading at each jump, muted tracks silent.
    public static func playbackMix(tracks: [AVAssetTrack], timeline: Timeline, map: TimeMap) -> AVAudioMix {
        let mix = AVMutableAudioMix()
        let joins = junctions(map)
        mix.inputParameters = tracks.enumerated().map { index, track in
            let params = AVMutableAudioMixInputParameters(track: track)
            params.audioTimePitchAlgorithm = pitchAlgorithm(for: map)
            let g = Float(timeline.gain(index))
            if timeline.isMuted(index) { params.setVolume(0, at: .zero); return params }
            let startsAtZero = (map.pieces.first?.source.start ?? 0) <= 0.001
            params.setVolume(startsAtZero ? g : 0, at: .zero)
            for (piece, join) in zip(map.pieces, joins) {
                // The fade is a fixed length of finished video, so in source time it's longer in sped-up clips.
                let len = min(Settings.soundCutFadeSeconds * piece.rate, (piece.source.end - piece.source.start) / 2)
                if join.fadeIn {
                    params.setVolumeRamp(fromStartVolume: 0, toEndVolume: g, timeRange: range(piece.source.start, len))
                }
                if join.fadeOut {
                    params.setVolumeRamp(fromStartVolume: g, toEndVolume: 0, timeRange: range(piece.source.end - len, len))
                }
            }
            return params
        }
        return mix
    }

    // MARK: Export

    /// The finished video's sound as an edited composition: the kept parts back to back, sped-up parts
    /// time-stretched, muted tracks left out, plus the fades. `nil` when there's nothing to hear.
    /// `offset` = when the source's video starts in the file (added to source seconds, as the video export does).
    public static func exportComposition(asset: AVAsset, timeline: Timeline, map: TimeMap,
                                         offset: Double = 0) async throws -> (AVComposition, AVAudioMix)? {
        let sourceTracks = try await asset.loadTracks(withMediaType: .audio)
        let composition = AVMutableComposition()
        let joins = junctions(map)
        var params: [AVMutableAudioMixInputParameters] = []
        for (index, source) in sourceTracks.enumerated() where !timeline.isMuted(index) {
            let have = try await source.load(.timeRange)
            guard have.duration.seconds > 0,
                  let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            for piece in map.pieces {
                // Only the part of this piece the sound track covers (it can be a little shorter than the video).
                let s0 = max(piece.source.start + offset, have.start.seconds)
                let s1 = min(piece.source.end + offset, have.end.seconds)
                guard s1 - s0 > 0.0005 else { continue }
                let at = piece.outputStart + (s0 - offset - piece.source.start) / piece.rate
                let end = track.timeRange.end
                let atTime = time(at)
                if CMTimeCompare(atTime, end) > 0 {
                    track.insertEmptyTimeRange(CMTimeRange(start: end, end: atTime))
                }
                let insertAt = track.timeRange.end
                let src = CMTimeRange(start: time(s0), end: time(s1))
                try track.insertTimeRange(src, of: source, at: insertAt)
                if abs(piece.rate - 1) > 1e-6 {
                    track.scaleTimeRange(CMTimeRange(start: insertAt, duration: src.duration), toDuration: time((s1 - s0) / piece.rate))
                }
            }
            guard track.timeRange.duration.seconds > 0 else { composition.removeTrack(track); continue }
            let p = AVMutableAudioMixInputParameters(track: track)
            p.audioTimePitchAlgorithm = pitchAlgorithm(for: map)
            let g = Float(timeline.gain(index))
            p.setVolume(g, at: .zero)
            for (piece, join) in zip(map.pieces, joins) {
                let len = min(Settings.soundCutFadeSeconds, piece.outputDuration / 2)
                if join.fadeIn { p.setVolumeRamp(fromStartVolume: 0, toEndVolume: g, timeRange: range(piece.outputStart, len)) }
                if join.fadeOut { p.setVolumeRamp(fromStartVolume: g, toEndVolume: 0, timeRange: range(piece.outputEnd - len, len)) }
            }
            params.append(p)
        }
        guard !params.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = params
        return (composition, mix)
    }

    /// Rounds off samples above `Settings.soundLimiterKnee` instead of letting them clip (the voice boost can push
    /// a loud peak past full scale). Works on the 32-bit float PCM the export reads, in place.
    public static func softLimit(_ buffer: CMSampleBuffer) {
        guard let block = CMSampleBufferGetDataBuffer(buffer) else { return }
        var length = 0
        var base: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &base) == kCMBlockBufferNoErr,
              let base else { return }
        base.withMemoryRebound(to: Float.self, capacity: length / 4) { p in
            for i in 0..<(length / 4) { p[i] = limit(p[i]) }
        }
    }

    public static func limit(_ x: Float) -> Float {
        let knee = Float(Settings.soundLimiterKnee)
        let a = abs(x)
        guard a > knee else { return x }
        let room = Float(Settings.soundLimiterCeiling) - knee
        let y = knee + room * tanh((a - knee) / room)
        return x < 0 ? -y : y
    }

    /// Plain 32-bit float stereo, what the export reads the mixed sound as before encoding it.
    public static let pcmSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: Settings.soundSampleRate,
        AVNumberOfChannelsKey: 2,
        AVLinearPCMBitDepthKey: 32,
        AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
    ]

    /// The MP4's sound: AAC stereo.
    public static let aacSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: Settings.soundSampleRate,
        AVNumberOfChannelsKey: 2,
        AVEncoderBitRateKey: Settings.exportAudioBitRate,
    ]

    static func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: CMTimeScale(Settings.soundSampleRate)) }
    /// Both ends rounded to the same ticks, so back-to-back fades never overlap by a tick.
    static func range(_ start: Double, _ length: Double) -> CMTimeRange { CMTimeRange(start: time(start), end: time(start + length)) }
}
