import AVFoundation

/// Makes a small moving-colour test video, so checks don't need a real recording.
enum TestVideo {
    /// `sound`, if given, gives the sound's value (-1 to 1) at each moment (seconds); the video then gets a
    /// mono 48 kHz sound track (plain PCM, so no encoder delay). Picture and sound are written separately, then joined.
    static func make(at url: URL, width: Int, height: Int, seconds: Int, fps: Int,
                     sound: ((Double) -> Double)? = nil) async throws {
        guard let sound else { return try await makePicture(at: url, width: width, height: height, seconds: seconds, fps: fps) }
        let dir = url.deletingLastPathComponent()
        let picture = dir.appendingPathComponent("picture-\(UUID().uuidString).mov")
        let wav = dir.appendingPathComponent("sound-\(UUID().uuidString).caf")
        try await makePicture(at: picture, width: width, height: height, seconds: seconds, fps: fps)
        let rate = 48_000.0
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!
        let file = try AVAudioFile(forWriting: wav, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        let count = AVAudioFrameCount(Double(seconds) * rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        buffer.frameLength = count
        for i in 0..<Int(count) { buffer.floatChannelData![0][i] = Float(sound(Double(i) / rate)) }
        try file.write(from: buffer)

        let comp = AVMutableComposition()
        let p = AVURLAsset(url: picture), a = AVURLAsset(url: wav)
        let pv = try await p.loadTracks(withMediaType: .video)[0], at = try await a.loadTracks(withMediaType: .audio)[0]
        let full = CMTimeRange(start: .zero, duration: CMTime(value: CMTimeValue(seconds), timescale: 1))
        try comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!.insertTimeRange(full, of: pv, at: .zero)
        try comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!.insertTimeRange(full, of: at, at: .zero)
        let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough)!
        try? FileManager.default.removeItem(at: url)
        try await export.export(to: url, as: .mov)
    }

    static func makePicture(at url: URL, width: Int, height: Int, seconds: Int, fps: Int) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for n in 0..<(seconds * fps) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
            guard let pb else { continue }
            CVPixelBufferLockBaseAddress(pb, [])
            let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pb)
            for y in 0..<height {
                let row = base + y * stride
                for x in 0..<width {
                    row[x * 4] = UInt8((x + n * 8) & 255); row[x * 4 + 1] = UInt8(y & 255)
                    row[x * 4 + 2] = UInt8((n * 4) & 255); row[x * 4 + 3] = 255
                }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
    }
}

extension TestVideo {
    /// A made-up camera video for the bubble checks (C3). Top half: green on the left, blue on the right, so mirroring
    /// shows. Bottom half: grey at brightness n×4 in frame n, so the brightness tells which moment is shown.
    static func makeCamera(at url: URL, width: Int, height: Int, seconds: Int, fps: Int) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for n in 0..<(seconds * fps) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
            guard let pb else { continue }
            CVPixelBufferLockBaseAddress(pb, [])
            let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pb)
            for y in 0..<height {
                let row = base + y * stride
                for x in 0..<width {
                    if y < height / 2 {
                        let left = x < width / 2
                        row[x * 4] = left ? 0 : 200; row[x * 4 + 1] = left ? 200 : 0; row[x * 4 + 2] = 40
                    } else {
                        let v = UInt8(min(n * 4, 255))
                        row[x * 4] = v; row[x * 4 + 1] = v; row[x * 4 + 2] = v
                    }
                    row[x * 4 + 3] = 255
                }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
    }
}
