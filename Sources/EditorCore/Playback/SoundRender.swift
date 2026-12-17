import AVFoundation

/// One of the recording's sound tracks, read into memory once (at 48 kHz, mono or stereo).
public struct DecodedTrack: Sendable {
    public let index: Int
    /// When the first sample sits in the file, in seconds (the sound can start a little after the video).
    public let start: Double
    public var channels: [[Float]]
    public var count: Int { channels.first?.count ?? 0 }
    public var end: Double { start + Double(count) / Double(Settings.soundSampleRate) }
}

/// Renders the edited sound: kept parts back to back, sped-up / slowed parts stretched with `SpeechStretch`, volumes,
/// muted tracks left out, fades at jumps, and the soft limiter. In the finished video's time, 48 kHz stereo.
/// The export encodes the result and the preview plays it.
public enum SoundRender {
    static let rate = Double(Settings.soundSampleRate)

    /// Reads every sound track of the file. Memory: about 190 KB per second per mono track (so ~11 MB a minute).
    public static func decode(asset: AVAsset) async throws -> [DecodedTrack] {
        var result: [DecodedTrack] = []
        for (index, track) in try await asset.loadTracks(withMediaType: .audio).enumerated() {
            let formats = try await track.load(.formatDescriptions)
            let sourceChannels = formats.first.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mChannelsPerFrame } ?? 1
            let channels = sourceChannels >= 2 ? 2 : 1
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            reader.add(output)
            guard reader.startReading() else { continue }
            var data = [[Float]](repeating: [], count: channels)
            var start: Double?
            while let buffer = output.copyNextSampleBuffer() {
                if start == nil { start = buffer.presentationTimeStamp.seconds }
                guard let block = buffer.dataBuffer else { continue }
                let bytes = CMBlockBufferGetDataLength(block)
                var chunk = [Float](repeating: 0, count: bytes / 4)
                chunk.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!) }
                let frames = chunk.count / channels
                for c in 0..<channels {
                    data[c].append(contentsOf: (0..<frames).map { chunk[$0 * channels + c] })
                }
            }
            if let start, !(data.first?.isEmpty ?? true) { result.append(DecodedTrack(index: index, start: start, channels: data)) }
        }
        return result
    }

    /// The finished video's sound as two channels of 48 kHz samples, exactly `map.outputDuration` long;
    /// nil when there's nothing to hear (no tracks, or every track muted).
    /// `offset` = when the source's video starts in the file (added to source seconds, as the video export does).
    public static func render(tracks: [DecodedTrack], timeline: Timeline, map: TimeMap, offset: Double = 0) -> [[Float]]? {
        let audible = tracks.filter { !timeline.isMuted($0.index) }
        guard !audible.isEmpty, !map.pieces.isEmpty else { return nil }
        let total = Int((map.outputDuration * rate).rounded())
        guard total > 0 else { return nil }
        var out = [[Float]](repeating: [Float](repeating: 0, count: total), count: 2)
        let joins = SoundMix.junctions(map)
        for track in audible {
            let g = Float(timeline.gain(track.index))
            for (piece, join) in zip(map.pieces, joins) {
                let pStart = piece.source.start + offset, pEnd = piece.source.end + offset
                // Only the part of this piece the sound covers (it can be a little shorter than the video).
                let s0 = max(pStart, track.start), s1 = min(pEnd, track.end)
                guard s1 - s0 > 0.0005 else { continue }
                let i0 = max(0, Int(((s0 - track.start) * rate).rounded()))
                let i1 = min(track.count, Int(((s1 - track.start) * rate).rounded()))
                guard i1 > i0 else { continue }
                let stretched = SpeechStretch.stretch(track.channels.map { Array($0[i0..<i1]) }, rate: piece.rate)
                let pieceStart = Int((piece.outputStart * rate).rounded())
                let pieceEnd = min(total, Int((piece.outputEnd * rate).rounded()))
                let at = Int(((piece.outputStart + (s0 - pStart) / piece.rate) * rate).rounded())
                let fade = max(1, Int((min(Settings.soundCutFadeSeconds, piece.outputDuration / 2) * rate).rounded()))
                for c in 0..<2 {
                    let src = stretched[min(c, stretched.count - 1)]
                    out[c].withUnsafeMutableBufferPointer { dst in
                        for j in 0..<src.count {
                            let o = at + j
                            if o < 0 || o >= pieceEnd { continue }
                            var v = src[j] * g
                            if join.fadeIn && o < pieceStart + fade { v *= Float(o - pieceStart) / Float(fade) }
                            if join.fadeOut && o >= pieceEnd - fade { v *= Float(pieceEnd - o) / Float(fade) }
                            dst[o] += v
                        }
                    }
                }
            }
        }
        for c in 0..<2 { for i in 0..<total { out[c][i] = SoundMix.limit(out[c][i]) } }
        return out
    }

    // MARK: Handing the result on

    /// A piece of the rendered sound as a sample buffer (32-bit float, interleaved stereo) for the MP4 writer.
    static func sampleBuffer(_ sound: [[Float]], from: Int, count: Int) -> CMSampleBuffer? {
        var inter = [Float](repeating: 0, count: count * 2)
        for i in 0..<count { inter[2 * i] = sound[0][from + i]; inter[2 * i + 1] = sound[1][from + i] }
        var asbd = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
                                               mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
                                               mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                             magicCookie: nil, extensions: nil, formatDescriptionOut: &format) == noErr, let format else { return nil }
        let bytes = inter.count * 4
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: bytes,
                                                 flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block else { return nil }
        guard inter.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }) == noErr else { return nil }
        var sample: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: count,
            presentationTimeStamp: CMTime(value: CMTimeValue(from), timescale: CMTimeScale(rate)),
            packetDescriptions: nil, sampleBufferOut: &sample) == noErr else { return nil }
        return sample
    }

    /// Writes the rendered sound as a float WAV-like file (CAF) the preview's sound player opens.
    public static func writeFile(_ sound: [[Float]], to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 2, interleaved: false),
              sound.count == 2, let total = sound.first?.count else { return }
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let step = Int(rate)
        var at = 0
        while at < total {
            let n = min(step, total - at)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return }
            buffer.frameLength = AVAudioFrameCount(n)
            for c in 0..<2 { sound[c].withUnsafeBufferPointer { buffer.floatChannelData![c].update(from: $0.baseAddress! + at, count: n) } }
            try file.write(from: buffer)
            at += n
        }
    }
}
