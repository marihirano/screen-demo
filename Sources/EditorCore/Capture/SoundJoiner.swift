import AVFoundation

/// Places pieces of recorded sound (microphone or Mac sound) back to back in the movie, so the voice is never chopped.
///
/// Why: each piece of sound arrives with a time stamp from its device's own clock (converted to the Mac's clock).
/// A USB microphone's clock (the Logitech webcam's, for example) runs a tiny bit faster or slower than the Mac's,
/// and the stamps wobble by a fraction of a millisecond, so a piece often seems to start a hair before the last one
/// ended. The recorder used to throw such pieces away, which lost about a third of the voice in 10–20 ms slices
/// (robotic, blurry) and, because the movie writer closes up any gap in the sound, pulled the rest earlier
/// (out of sync by seconds at the end). Mari's take on 2026-12-18 had 12.8 s of sound in 19.4 s of video.
///
/// Now: pieces are joined end to end, ignoring wobble and drift up to `Settings.soundJoinToleranceSeconds`.
/// Beyond that the sound is put back in step: a real gap (a piece that never came) is filled with silence, since
/// the writer would otherwise close it up, and a real overlap (after a resume) is trimmed off the new piece.
/// So the sound is always within the tolerance of where its time stamps say it belongs, and nothing is dropped.
public struct SoundJoiner: Sendable {
    public enum Placement: Equatable, Sendable {
        /// Nothing of this piece is new (it lies entirely over sound already written).
        case drop
        /// Write `silence` samples of silence ending at `at`, then the piece without its first `skip` samples, from `at`.
        case write(at: Int64, silence: Int, skip: Int)
    }

    /// How far (in samples) the sound may sit from its time stamps before it's put back in step.
    public let tolerance: Int64
    /// Where the next sample goes (in samples on the movie's clock); nil before the first piece.
    public private(set) var next: Int64?

    public init(tolerance: Int64) { self.tolerance = tolerance }

    /// A piece of `count` samples whose time stamp says it starts at sample `start`.
    public mutating func place(start: Int64, count: Int) -> Placement {
        guard count > 0 else { return .drop }
        guard let next else {
            self.next = start + Int64(count)
            return .write(at: start, silence: 0, skip: 0)
        }
        let drift = start - next
        if abs(drift) <= tolerance {                      // wobble or slow drift: straight on
            self.next = next + Int64(count)
            return .write(at: next, silence: 0, skip: 0)
        }
        if drift > 0 {                                    // a real gap: fill it, then the piece where it belongs
            self.next = start + Int64(count)
            return .write(at: start, silence: Int(drift), skip: 0)
        }
        let skip = Int(-drift)                            // a real overlap: only the part after what's written
        guard skip < count else { return .drop }
        self.next = start + Int64(count)
        return .write(at: next, silence: 0, skip: skip)
    }
}

/// One sound track of a movie being recorded: takes plain-PCM pieces with their time on the movie's clock and
/// writes them joined by a `SoundJoiner` (silence made and pieces trimmed as it says).
public final class SoundTrackFeeder {
    public let input: AVAssetWriterInput
    private var joiner: SoundJoiner?
    /// How often the sound had to be put back in step (for checks and the log).
    public private(set) var silencesAdded = 0
    public private(set) var trims = 0
    public private(set) var piecesSkipped = 0

    public init(input: AVAssetWriterInput) { self.input = input }

    /// `buffer`: linear PCM; `start`: where its first sample belongs on the movie's clock. Returns false if nothing was written.
    @discardableResult
    public func append(_ buffer: CMSampleBuffer, start: CMTime) -> Bool {
        guard let format = buffer.formatDescription,
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              asbd.mFormatID == kAudioFormatLinearPCM, asbd.mSampleRate > 0 else { return false }
        let count = buffer.numSamples
        guard count > 0 else { return false }
        // The writer can't take it right now: lose this piece; the joiner fills or closes the hole with the next one.
        guard input.isReadyForMoreMediaData else { piecesSkipped += 1; return false }
        let rate = asbd.mSampleRate
        if joiner == nil {
            joiner = SoundJoiner(tolerance: Int64((Settings.soundJoinToleranceSeconds * rate).rounded()))
        }
        let startSample = Int64((start.seconds * rate).rounded())
        let placement = joiner!.place(start: startSample, count: count)
        guard case let .write(at, silence, skip) = placement else { trims += 1; return false }
        let timescale = CMTimeScale(rate.rounded())
        if silence > 0 {
            silencesAdded += 1
            var left = silence, from = at - Int64(silence)
            while left > 0 {   // in pieces of at most a second
                let n = min(left, Int(rate))
                if let quiet = Self.silence(format: format, asbd: asbd, frames: n, at: CMTime(value: from, timescale: timescale)) {
                    input.append(quiet)
                }
                left -= n; from += Int64(n)
            }
        }
        var piece = buffer
        if skip > 0 {
            trims += 1
            var trimmed: CMSampleBuffer?
            guard CMSampleBufferCopySampleBufferForRange(allocator: nil, sampleBuffer: buffer,
                                                          sampleRange: CFRange(location: skip, length: count - skip),
                                                          sampleBufferOut: &trimmed) == noErr, let trimmed else { return false }
            piece = trimmed
        }
        let timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: timescale),
                                        presentationTimeStamp: CMTime(value: at, timescale: timescale),
                                        decodeTimeStamp: .invalid)
        guard let moved = try? CMSampleBuffer(copying: piece, withNewTiming: [timing]) else { return false }
        return input.append(moved)
    }

    /// `frames` samples of silence in the same format as the microphone's pieces.
    static func silence(format: CMAudioFormatDescription, asbd: AudioStreamBasicDescription, frames: Int, at: CMTime) -> CMSampleBuffer? {
        let planar = asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let bytes = frames * Int(asbd.mBytesPerFrame) * (planar ? Int(asbd.mChannelsPerFrame) : 1)
        guard bytes > 0 else { return nil }
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: bytes,
                                                 flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr,
              let block, CMBlockBufferFillDataBytes(with: 0, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) == noErr
        else { return nil }
        var sample: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: frames,
            presentationTimeStamp: at, packetDescriptions: nil, sampleBufferOut: &sample) == noErr else { return nil }
        return sample
    }
}
