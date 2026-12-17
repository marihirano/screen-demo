import AVFoundation

/// Renders the project frame by frame through the shared FrameRenderer and writes an MP4
/// (Apple-silicon hardware encoder, with the edited sound as AAC, C1) or a GIF (always silent).
public final class Exporter: @unchecked Sendable {

    public enum ExportError: LocalizedError {
        case noGPU, cannotRead(String), cannotWrite(String)
        public var errorDescription: String? {
            switch self {
            case .noGPU: return "This Mac's graphics chip couldn't be used."
            case .cannotRead(let why): return "The video couldn't be read. \(why)"
            case .cannotWrite(let why): return "The file couldn't be written. \(why)"
            }
        }
    }

    private let lock = NSLock()
    private var cancelled = false
    /// True when the last MP4 export used the hardware encoder.
    public private(set) var usedHardwareEncoder = false

    public init() {}

    public func cancel() { lock.withLock { cancelled = true } }
    var isCancelled: Bool { lock.withLock { cancelled } }

    /// The project with the chosen format's size and frame rate filled into `output`.
    static func effective(_ project: Project) -> Project {
        var p = project
        if p.output.format == .gif {
            p.output.width = p.output.gifSize.width; p.output.height = p.output.gifSize.height; p.output.fps = p.output.gifFPS
        }
        return p
    }

    func makeJob(project: Project, sourceURL: URL, cameraURL: URL? = nil) async throws -> RenderJob {
        let info = try await VideoInfo.load(sourceURL)
        let asset = AVURLAsset(url: sourceURL)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw VideoInfo.LoadError.noVideoTrack }
        let job = try RenderJob(project: Self.effective(project), info: info, asset: asset, track: track)
        // The camera bubble (C3): only when it's shown and its file is there.
        if let cameraURL, project.camera != nil, project.cameraLook.show {
            let cam = AVURLAsset(url: cameraURL)
            if let t = try? await cam.loadTracks(withMediaType: .video).first { job.camera = (cam, t) }
        }
        if job.project.output.format == .mp4 {
            job.sound = try await SoundMix.exportComposition(asset: asset, timeline: project.timeline, map: job.timeMap, offset: info.start)
        }
        return job
    }

    /// Exports (MP4 or GIF, as the project's output says) and reports progress (0–1) on the main
    /// thread. Throws CancellationError if cancelled. `cameraURL`: the camera's video inside the project
    /// (C3), drawn as the bubble; nil = no bubble.
    public func export(project: Project, sourceURL: URL, cameraURL: URL? = nil, to outputURL: URL,
                       progress: @escaping @Sendable (Double) -> Void) async throws {
        let job = try await makeJob(project: project, sourceURL: sourceURL, cameraURL: cameraURL)
        try await Task.detached(priority: .userInitiated) {
            if job.project.output.format == .gif { try self.runGIF(job, outputURL: outputURL, progress: progress) }
            else { try self.runMP4(job, outputURL: outputURL, progress: progress) }
        }.value
        if isCancelled { throw CancellationError() }
    }

    // MARK: MP4

    private func runMP4(_ job: RenderJob, outputURL: URL, progress: @escaping @Sendable (Double) -> Void) throws {
        let output = job.project.output
        let (reader, feeder) = try job.makeReader()
        let cameraReader = try job.makeCameraReader()

        try? FileManager.default.removeItem(at: outputURL)
        let writer: AVAssetWriter
        do { writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4) } catch { throw ExportError.cannotWrite(error.localizedDescription) }
        var settings = EncoderSettings.video(for: output, requireHardware: Settings.exportRequireHardwareEncoder)
        usedHardwareEncoder = Settings.exportRequireHardwareEncoder
        if !writer.canApply(outputSettings: settings, forMediaType: .video) {
            settings = EncoderSettings.video(for: output, requireHardware: false)
            usedHardwareEncoder = false
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
                                                           sourcePixelBufferAttributes: EncoderSettings.pixelBuffers(for: output))
        guard writer.canAdd(input) else { throw ExportError.cannotWrite("The encoder refused the settings.") }
        writer.add(input)
        let sound = try job.sound.map { try SoundFeeder(composition: $0.0, mix: $0.1, length: job.timeMap.outputDuration, pitch: SoundMix.pitchAlgorithm(for: job.timeMap), writer: writer) }
        guard writer.startWriting() else { throw ExportError.cannotWrite(writer.error?.localizedDescription ?? "") }
        writer.startSession(atSourceTime: .zero)

        sound?.start(isCancelled: { [weak self] in self?.isCancelled ?? true })
        func fail(_ error: Error) -> Error {
            sound?.cancel()
            reader.cancelReading(); cameraReader?.0.cancelReading(); writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            return error
        }
        guard feeder.hasFrames else { throw fail(ExportError.cannotRead("No frames were found.")) }

        let fps = job.fps, frameCount = job.frameCount
        let timescale = CMTimeScale(output.fps)
        // The GPU draws a few frames ahead while the encoder works on earlier ones.
        var inFlight: [(n: Int, buffer: CVPixelBuffer, cb: MTLCommandBuffer)] = []

        func appendOldest() throws {
            let item = inFlight.removeFirst()
            item.cb.waitUntilCompleted()
            while !input.isReadyForMoreMediaData {
                if isCancelled { throw CancellationError() }
                Thread.sleep(forTimeInterval: 0.001)
            }
            if !adaptor.append(item.buffer, withPresentationTime: CMTime(value: CMTimeValue(item.n), timescale: timescale)) {
                throw ExportError.cannotWrite(writer.error?.localizedDescription ?? "")
            }
        }

        do {
            for n in 0..<frameCount {
                if isCancelled { throw CancellationError() }
                let t = Double(n) / fps
                guard let frame = feeder.frame(atSource: job.sourceTime(forOutput: t), tolerance: 0.5 / fps) else { continue }
                guard let pool = adaptor.pixelBufferPool else { throw ExportError.cannotWrite(writer.error?.localizedDescription ?? "No buffer pool.") }
                var out: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
                guard let out else { throw ExportError.cannotWrite("Couldn't prepare a frame.") }
                let cam = job.cameraFrame(cameraReader?.1, outputTime: t)
                inFlight.append((n, out, try job.render(frame: frame, camera: cam, outputTime: t, into: out)))
                if inFlight.count >= Settings.exportFramesInFlight { try appendOldest() }
                if n % 10 == 0 {
                    let p = Double(n) / Double(frameCount)
                    DispatchQueue.main.async { progress(p) }
                }
            }
            while !inFlight.isEmpty { try appendOldest() }
        } catch { throw fail(error) }

        input.markAsFinished()
        sound?.waitUntilDone()
        if isCancelled { throw fail(CancellationError()) }
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frameCount), timescale: timescale))
        reader.cancelReading(); cameraReader?.0.cancelReading()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        if writer.status != .completed { throw ExportError.cannotWrite(writer.error?.localizedDescription ?? "") }
        DispatchQueue.main.async { progress(1) }
    }
}

/// Feeds the edited sound to the MP4 writer on its own queue while the video frames are drawn.
final class SoundFeeder: @unchecked Sendable {
    private let reader: AVAssetReader
    private let output: AVAssetReaderAudioMixOutput
    let input: AVAssetWriterInput
    private let queue = DispatchQueue(label: "video-editor.export-sound")
    private let done = DispatchGroup()

    init(composition: AVComposition, mix: AVAudioMix, length: Double, pitch: AVAudioTimePitchAlgorithm = SoundMix.pitchAlgorithm, writer: AVAssetWriter) throws {
        do { reader = try AVAssetReader(asset: composition) } catch { throw Exporter.ExportError.cannotRead(error.localizedDescription) }
        output = AVAssetReaderAudioMixOutput(audioTracks: composition.tracks(withMediaType: .audio), audioSettings: SoundMix.pcmSettings)
        output.audioMix = mix
        output.audioTimePitchAlgorithm = pitch
        output.alwaysCopiesSampleData = true   // the limiter below changes the samples in place
        reader.add(output)
        // Exactly as long as the video (the sound track can run a little longer or shorter).
        reader.timeRange = CMTimeRange(start: .zero, duration: SoundMix.time(length))
        input = AVAssetWriterInput(mediaType: .audio, outputSettings: SoundMix.aacSettings)
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else { throw Exporter.ExportError.cannotWrite("The sound encoder refused the settings.") }
        writer.add(input)
    }

    /// Call after the writer has started.
    func start(isCancelled: @escaping @Sendable () -> Bool) {
        guard reader.startReading() else { input.markAsFinished(); return }
        done.enter()
        var finished = false
        input.requestMediaDataWhenReady(on: queue) { [self] in
            guard !finished else { return }
            while input.isReadyForMoreMediaData {
                if isCancelled() { finish(); return }
                guard let buffer = output.copyNextSampleBuffer() else { finish(); return }
                SoundMix.softLimit(buffer)
                if !input.append(buffer) { finish(); return }
            }
            func finish() { finished = true; input.markAsFinished(); done.leave() }
        }
    }

    func waitUntilDone() { done.wait() }

    func cancel() { reader.cancelReading() }
}
