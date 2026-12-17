import AVFoundation

/// How the recording's sound follows the edits (C1). Preview and export both come here, so a cut,
/// a sped-up clip or a muted track sounds the same in both.
///
/// - Deleted parts are skipped, with a short fade out and in at each jump so it doesn't click
///   (`Settings.soundCutFadeSeconds`, in finished-video seconds).
/// - Sped-up and slowed clips keep the voice's pitch, stretched by our own `SpeechStretch`.
/// - Muted tracks are left out.
///
/// The edited sound is rendered once, in the finished video's time (`SoundRender.render`); the export encodes it and the
/// preview plays it, so they can't differ. (Until 2026-12-17 each leaned on Apple's stretch, which sounded robotic.)
public enum SoundMix {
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

    /// Rounds off samples above `Settings.soundLimiterKnee` instead of letting them clip (the voice boost can push
    /// a loud peak past full scale).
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
